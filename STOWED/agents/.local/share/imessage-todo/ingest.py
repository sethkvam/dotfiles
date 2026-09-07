#!/usr/bin/env python3
"""Locally review selected Messages conversations and create todo issues.

Message text and URLs live only in memory while this program is running.  The
configuration stores selected internal chat row IDs; the SQLite state stores
only hashes, decisions, generic failure details, and durable issue receipts.
"""

from __future__ import annotations

import argparse
import contextlib
import dataclasses
import datetime as dt
import enum
import fcntl
import hashlib
import html.parser
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, Callable, Iterable, Iterator, Mapping, Protocol, Sequence


UTC = dt.timezone.utc
APPLE_EPOCH = dt.datetime(2001, 1, 1, tzinfo=UTC)
CONFIG_VERSION = 1
STATE_SCHEMA_VERSION = 2
DEFAULT_REPOSITORY = "sethkvam/todo"
LINEAR_API_ENDPOINT = "https://api.linear.app/graphql"
LINEAR_API_KEY_ENV = "LINEAR_API_KEY"
X_OEMBED_ENDPOINT = "https://publish.x.com/oembed"
X_POST_HOSTS = frozenset(
    {"x.com", "www.x.com", "twitter.com", "www.twitter.com"}
)
X_POST_PATH_RE = re.compile(
    r"^/([A-Za-z0-9_]{1,15})/status/([0-9]{1,19})"
    r"(?:/(?:photo|video)/[1-4])?/?$"
)
PREVIEW_RESPONSE_LIMIT = 64 * 1024
WORKFLOW_LABELS = ("inbox", "explore", "implement")
SUPPLEMENTAL_LABELS = ("work-related", "shopping-action", "non-tech")
ALLOWED_LABELS = WORKFLOW_LABELS + SUPPLEMENTAL_LABELS
SOURCE_MARKER_PREFIX = "sha256:"
SOURCE_MARKER_RE = re.compile(
    r"iMessage-Todo-Source:\s*`?(sha256:[0-9a-f]{64})`?", re.IGNORECASE
)
GITHUB_ISSUE_RECEIPT_RE = re.compile(r"https://github\.com/[^\s]+/issues/[0-9]+")
PREFIX_RE = re.compile(
    r"^\s*(?:add\s+)?(todo|explore|implement)\s*:\s*", re.IGNORECASE
)
URL_RE = re.compile(r"https?://[^\s<>\"'\x00-\x1f\x7f]+", re.IGNORECASE)
TRAILING_URL_PUNCTUATION = ".,;:!?)]}"
CONTROL_RE = re.compile(r"[\x00-\x1f\x7f]+")
ANSI_RESET = "\x1b[0m"
STATE_STYLES = {
    "pending": "\x1b[1;36m",
    "create": "\x1b[1;32m",
    "dismiss": "\x1b[1;31m",
}


class IngestionError(RuntimeError):
    """An expected configuration, local-data, or external-tool error."""


class MessagesAccessError(IngestionError):
    """The Messages database could not be opened read-only."""


class MessagesSchemaError(IngestionError):
    """The Messages schema is not one this version can safely read."""


class CaptureError(IngestionError):
    """The configured destination did not return a durable issue receipt."""

    def __init__(self, detail: str, *, safe_detail: str) -> None:
        super().__init__(detail)
        self.detail = detail
        self.safe_detail = safe_detail


@dataclasses.dataclass(frozen=True)
class Paths:
    config: Path
    state: Path
    lock: Path
    messages_db: Path

    @classmethod
    def from_environment(cls) -> "Paths":
        home = Path.home()
        config_home = Path(os.environ.get("XDG_CONFIG_HOME", home / ".config"))
        default_state = home / "Library/Application Support/imessage-todo/state.sqlite3"
        return cls(
            config=Path(
                os.environ.get(
                    "IMESSAGE_TODO_CONFIG",
                    config_home / "imessage-todo/config.json",
                )
            ).expanduser(),
            state=Path(os.environ.get("IMESSAGE_TODO_STATE", default_state)).expanduser(),
            lock=Path(
                os.environ.get(
                    "IMESSAGE_TODO_LOCK",
                    default_state.with_name("review.lock"),
                )
            ).expanduser(),
            messages_db=Path(
                os.environ.get(
                    "IMESSAGE_TODO_DB", home / "Library/Messages/chat.db"
                )
            ).expanduser(),
        )


@dataclasses.dataclass(frozen=True)
class IssueDestination:
    kind: str
    target: str

    def __post_init__(self) -> None:
        if self.kind not in {"github", "linear"}:
            raise IngestionError(f"unsupported issue destination: {self.kind}")
        if not self.target.strip():
            raise IngestionError("issue destination target must not be empty")

    @property
    def description(self) -> str:
        if self.kind == "github":
            return f"GitHub repository {self.target}"
        return f"Linear team {self.target}"


@dataclasses.dataclass(frozen=True)
class Config:
    chat_ids: tuple[int, ...]
    initial_review_start: dt.datetime
    destination: IssueDestination
    configured_at: dt.datetime | None = None


@dataclasses.dataclass(frozen=True)
class SourceConversation:
    chat_id: int
    display_name: str
    service: str
    message_count: int
    latest_at: dt.datetime | None


@dataclasses.dataclass(frozen=True)
class SourceMessage:
    row_id: int
    chat_id: int
    source_hash: str
    text: str
    sent_at: dt.datetime


@dataclasses.dataclass
class DiscoveryStats:
    rows_seen: int = 0
    readable_messages: int = 0
    before_window: int = 0
    encoded_payloads: int = 0
    attachments_omitted: int = 0
    attachment_only: int = 0
    unsupported_records: int = 0
    unsupported_timestamps: int = 0

    @property
    def omitted(self) -> int:
        return (
            self.encoded_payloads
            + self.attachment_only
            + self.unsupported_records
            + self.unsupported_timestamps
        )


class CandidateKind(str, enum.Enum):
    MESSAGE = "message"
    LINK = "link"


class Decision(str, enum.Enum):
    APPROVED = "approved"
    DISMISSED = "dismissed"
    CAPTURED = "captured"


@dataclasses.dataclass(frozen=True)
class Candidate:
    candidate_id: str
    candidate_hash: str
    kind: CandidateKind
    text: str
    url: str | None
    sent_at: dt.datetime
    source_marker: str
    source_markers: tuple[str, ...]
    source_hashes: tuple[str, ...]
    occurrence_hashes: tuple[str, ...]
    suggested_label: str
    occurrence_count: int = 1
    saved_label: str | None = None
    saved_supplemental_labels: tuple[str, ...] = ()
    saved_approved: bool = False
    existing_source_issue: str | None = None
    existing_url_issue: str | None = None

    @property
    def label(self) -> str:
        return self.saved_label or self.suggested_label

    @property
    def labels(self) -> tuple[str, ...]:
        return (self.label, *self.saved_supplemental_labels)

    @property
    def creatable(self) -> bool:
        return self.existing_source_issue is None


@dataclasses.dataclass(frozen=True)
class IssueDraft:
    title: str
    body: str
    label: str
    supplemental_labels: tuple[str, ...] = ()

    @property
    def labels(self) -> tuple[str, ...]:
        return (self.label, *self.supplemental_labels)


@dataclasses.dataclass(frozen=True)
class DecisionRecord:
    occurrence_hash: str
    candidate_hash: str
    source_hash: str
    decision: Decision
    label: str | None
    supplemental_labels: tuple[str, ...]
    issue_url: str | None
    failure_detail: str | None


@dataclasses.dataclass(frozen=True)
class StateSnapshot:
    decisions: Mapping[str, DecisionRecord]

    @classmethod
    def empty(cls) -> "StateSnapshot":
        return cls(decisions={})


@dataclasses.dataclass(frozen=True)
class ExistingIssues:
    source_markers: Mapping[str, str]
    urls: Mapping[str, str]

    @classmethod
    def empty(cls) -> "ExistingIssues":
        return cls(source_markers={}, urls={})


class IssueClient(Protocol):
    def preflight(self) -> None: ...

    def existing_issues(self) -> ExistingIssues: ...

    def create_issue(self, draft: IssueDraft) -> str: ...


@dataclasses.dataclass
class ReviewSelection:
    creates: list[Candidate]
    dismissals: list[Candidate]
    labels: dict[str, str]
    url_overrides: set[str]
    pending_count: int = 0
    supplemental_labels: dict[str, tuple[str, ...]] = dataclasses.field(
        default_factory=dict
    )


def iso_z(value: dt.datetime | None = None) -> str:
    current = value or dt.datetime.now(UTC)
    if current.tzinfo is None:
        current = current.replace(tzinfo=dt.datetime.now().astimezone().tzinfo)
    return current.astimezone(UTC).isoformat(timespec="seconds").replace(
        "+00:00", "Z"
    )


def parse_datetime(value: Any, *, field: str) -> dt.datetime:
    if not isinstance(value, str) or not value.strip():
        raise IngestionError(f"configuration field {field!r} must be an ISO timestamp")
    try:
        parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as exc:
        raise IngestionError(
            f"configuration field {field!r} is not a valid ISO timestamp"
        ) from exc
    if parsed.tzinfo is None:
        raise IngestionError(f"configuration field {field!r} must include a timezone")
    return parsed


def two_calendar_months_before(value: dt.datetime) -> dt.datetime:
    """Return the same local wall-clock time two calendar months earlier."""

    if value.tzinfo is None:
        raise ValueError("calendar boundary requires a timezone-aware datetime")
    month_index = value.year * 12 + value.month - 1 - 2
    year, zero_month = divmod(month_index, 12)
    month = zero_month + 1
    if month == 12:
        following = dt.date(year + 1, 1, 1)
    else:
        following = dt.date(year, month + 1, 1)
    last_day = (following - dt.timedelta(days=1)).day
    return value.replace(year=year, month=month, day=min(value.day, last_day))


def apple_timestamp_to_datetime(value: Any) -> dt.datetime:
    """Convert Apple's 2001-epoch seconds/nanoseconds into UTC.

    Messages currently uses nanoseconds, while older fixtures and databases may
    use seconds. Milliseconds and microseconds are accepted defensively.
    """

    if isinstance(value, bool) or value is None:
        raise ValueError("missing Apple timestamp")
    try:
        numeric = float(value)
    except (TypeError, ValueError, OverflowError) as exc:
        raise ValueError("non-numeric Apple timestamp") from exc
    if not (numeric == numeric) or numeric in {float("inf"), float("-inf")}:
        raise ValueError("non-finite Apple timestamp")
    magnitude = abs(numeric)
    if magnitude >= 100_000_000_000_000_000:
        seconds = numeric / 1_000_000_000
    elif magnitude >= 100_000_000_000_000:
        seconds = numeric / 1_000_000
    elif magnitude >= 100_000_000_000:
        seconds = numeric / 1_000
    else:
        seconds = numeric
    try:
        result = APPLE_EPOCH + dt.timedelta(seconds=seconds)
    except (OverflowError, ValueError) as exc:
        raise ValueError("Apple timestamp is out of range") from exc
    if result.year < 2001 or result.year > 2200:
        raise ValueError("Apple timestamp resolves outside the supported range")
    return result


def _hash(namespace: str, value: str) -> str:
    material = f"imessage-todo:v1:{namespace}\0{value}".encode(
        "utf-8", errors="surrogatepass"
    )
    return hashlib.sha256(material).hexdigest()


def _source_marker(namespace: str, value: str) -> str:
    return SOURCE_MARKER_PREFIX + _hash(namespace, value)


def _safe_permissions(path: Path) -> bool:
    try:
        return stat.S_IMODE(path.stat().st_mode) == 0o600
    except OSError:
        return False


def read_json_object(path: Path) -> dict[str, Any]:
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as exc:
        raise IngestionError(
            f"configuration is missing at {path}; run imessage-todo setup"
        ) from exc
    except (OSError, json.JSONDecodeError) as exc:
        raise IngestionError(f"cannot read configuration {path}: {exc}") from exc
    if not isinstance(payload, dict):
        raise IngestionError(f"configuration {path} must contain a JSON object")
    return payload


def write_json_atomic(path: Path, value: Mapping[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary: str | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=path.parent,
            prefix=f".{path.name}.",
            delete=False,
        ) as handle:
            temporary = handle.name
            os.fchmod(handle.fileno(), 0o600)
            json.dump(value, handle, indent=2, sort_keys=True)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, path)
        temporary = None
        os.chmod(path, 0o600)
    except OSError as exc:
        raise IngestionError(f"cannot write configuration {path}: {exc}") from exc
    finally:
        if temporary:
            with contextlib.suppress(OSError):
                Path(temporary).unlink()


def load_config(path: Path) -> Config:
    if path.exists() and not _safe_permissions(path):
        raise IngestionError(f"configuration {path} must have mode 0600")
    raw = read_json_object(path)
    if raw.get("version") != CONFIG_VERSION:
        raise IngestionError(f"unsupported configuration version in {path}")
    chat_ids = raw.get("chat_ids")
    if (
        not isinstance(chat_ids, list)
        or not chat_ids
        or any(isinstance(item, bool) or not isinstance(item, int) for item in chat_ids)
    ):
        raise IngestionError("configuration must select at least one internal chat ID")
    kind = raw.get("destination", "github")
    if kind == "github":
        target = raw.get("repository")
        missing_detail = "configuration repository is missing"
    elif kind == "linear":
        target = raw.get("linear_team_id")
        missing_detail = "configuration Linear team ID is missing"
    else:
        raise IngestionError(f"unsupported issue destination in {path}")
    if not isinstance(target, str) or not target.strip():
        raise IngestionError(missing_detail)
    configured_at = raw.get("configured_at")
    return Config(
        chat_ids=tuple(dict.fromkeys(chat_ids)),
        initial_review_start=parse_datetime(
            raw.get("initial_review_start"), field="initial_review_start"
        ),
        destination=IssueDestination(kind, target.strip()),
        configured_at=(
            parse_datetime(configured_at, field="configured_at")
            if configured_at is not None
            else None
        ),
    )


def destination_from_args(
    args: argparse.Namespace, fallback: IssueDestination | None = None
) -> IssueDestination:
    linear_team = getattr(args, "linear_team", None)
    repository = getattr(args, "repo", None)
    if linear_team:
        return IssueDestination("linear", linear_team.strip())
    if repository:
        return IssueDestination("github", repository.strip())
    return fallback or IssueDestination("github", DEFAULT_REPOSITORY)


def destination_config(destination: IssueDestination) -> dict[str, str]:
    if destination.kind == "github":
        return {"destination": "github", "repository": destination.target}
    return {"destination": "linear", "linear_team_id": destination.target}


@contextlib.contextmanager
def advisory_lock(path: Path) -> Iterator[None]:
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        descriptor = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
        os.chmod(path, 0o600)
    except OSError as exc:
        raise IngestionError(f"cannot open review lock {path}: {exc}") from exc
    try:
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise IngestionError("another imessage-todo command is already running") from exc
        try:
            yield
        finally:
            fcntl.flock(descriptor, fcntl.LOCK_UN)
    finally:
        os.close(descriptor)


def _readonly_sqlite(path: Path) -> sqlite3.Connection:
    try:
        path.stat()
    except FileNotFoundError:
        raise MessagesAccessError(
            f"Messages database was not found at {path}; run this on the personal Mac"
        )
    except OSError as exc:
        raise MessagesAccessError(
            f"cannot inspect Messages database at {path}: {exc}. Grant Full Disk "
            "Access only to the terminal running imessage-todo, reopen it, and retry"
        ) from exc
    uri = path.resolve().as_uri() + "?mode=ro"
    connection: sqlite3.Connection | None = None
    try:
        connection = sqlite3.connect(uri, uri=True)
        connection.row_factory = sqlite3.Row
        connection.execute("PRAGMA query_only = ON")
        connection.execute("SELECT 1").fetchone()
        return connection
    except (OSError, sqlite3.Error) as exc:
        if connection is not None:
            connection.close()
        raise MessagesAccessError(
            f"cannot read Messages database at {path}: {exc}. Grant Full Disk Access "
            "only to the terminal running imessage-todo, reopen it, and retry"
        ) from exc


def _table_columns(connection: sqlite3.Connection, table: str) -> set[str]:
    escaped = table.replace('"', '""')
    try:
        return {
            str(row["name"])
            for row in connection.execute(f'PRAGMA table_info("{escaped}")')
        }
    except sqlite3.Error as exc:
        raise MessagesSchemaError(f"cannot inspect Messages table {table}: {exc}") from exc


def validate_messages_schema(connection: sqlite3.Connection) -> dict[str, set[str]]:
    required = {
        "chat": {"guid"},
        "message": {"guid", "text", "attributedBody", "date"},
        "chat_message_join": {"chat_id", "message_id"},
    }
    available_tables = {
        str(row[0])
        for row in connection.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table'"
        )
    }
    missing_tables = sorted(set(required) - available_tables)
    if missing_tables:
        raise MessagesSchemaError(
            "Messages schema is unsupported; missing table(s): "
            + ", ".join(missing_tables)
        )
    columns = {table: _table_columns(connection, table) for table in required}
    missing_columns = [
        f"{table}.{column}"
        for table, expected in required.items()
        for column in sorted(expected - columns[table])
    ]
    if missing_columns:
        raise MessagesSchemaError(
            "Messages schema is unsupported; missing column(s): "
            + ", ".join(missing_columns)
        )
    for optional in ("message_attachment_join", "attachment"):
        if optional in available_tables:
            columns[optional] = _table_columns(connection, optional)
    return columns


class MessagesDatabase:
    def __init__(
        self,
        path: Path,
        *,
        opener: Callable[[Path], sqlite3.Connection] = _readonly_sqlite,
    ) -> None:
        self.path = path
        self.opener = opener

    @contextlib.contextmanager
    def connect(self) -> Iterator[tuple[sqlite3.Connection, dict[str, set[str]]]]:
        connection = self.opener(self.path)
        try:
            yield connection, validate_messages_schema(connection)
        finally:
            connection.close()

    def probe(self) -> None:
        with self.connect():
            return

    def conversations(self) -> list[SourceConversation]:
        with self.connect() as (connection, columns):
            chat_columns = columns["chat"]
            display_parts = []
            for name in ("display_name", "chat_identifier", "guid"):
                if name in chat_columns:
                    display_parts.append(f"NULLIF(c.{name}, '')")
            display_sql = "COALESCE(" + ", ".join(display_parts + ["'Conversation'"]) + ")"
            service_sql = (
                "COALESCE(c.service_name, '')"
                if "service_name" in chat_columns
                else "''"
            )
            query = f"""
                SELECT c.ROWID AS chat_id,
                       {display_sql} AS display_name,
                       {service_sql} AS service,
                       COUNT(cmj.message_id) AS message_count,
                       MAX(m.date) AS latest_date
                  FROM chat AS c
             LEFT JOIN chat_message_join AS cmj ON cmj.chat_id = c.ROWID
             LEFT JOIN message AS m ON m.ROWID = cmj.message_id
              GROUP BY c.ROWID
              ORDER BY latest_date DESC, c.ROWID DESC
            """
            try:
                rows = connection.execute(query).fetchall()
            except sqlite3.Error as exc:
                raise MessagesSchemaError(
                    f"cannot list Messages conversations with the validated schema: {exc}"
                ) from exc
        conversations: list[SourceConversation] = []
        for row in rows:
            latest = None
            if row["latest_date"] is not None:
                with contextlib.suppress(ValueError):
                    latest = apple_timestamp_to_datetime(row["latest_date"])
            conversations.append(
                SourceConversation(
                    chat_id=int(row["chat_id"]),
                    display_name=str(row["display_name"]),
                    service=str(row["service"]),
                    message_count=int(row["message_count"]),
                    latest_at=latest,
                )
            )
        return conversations

    def messages(
        self, chat_ids: Sequence[int], start_at: dt.datetime
    ) -> tuple[list[SourceMessage], DiscoveryStats]:
        if not chat_ids:
            raise IngestionError("no source conversations are configured")
        placeholders = ",".join("?" for _ in chat_ids)
        with self.connect() as (connection, columns):
            present_chat_ids = {
                int(row[0])
                for row in connection.execute(
                    f"SELECT ROWID FROM chat WHERE ROWID IN ({placeholders})",
                    tuple(chat_ids),
                )
            }
            missing_chat_ids = sorted(set(chat_ids) - present_chat_ids)
            if missing_chat_ids:
                raise IngestionError(
                    "configured source conversation(s) no longer exist; run "
                    "imessage-todo setup again"
                )
            message_columns = columns["message"]
            associated_sql = (
                "COALESCE(m.associated_message_type, 0)"
                if "associated_message_type" in message_columns
                else "0"
            )
            if {
                "message_id",
                "attachment_id",
            }.issubset(columns.get("message_attachment_join", set())):
                attachment_sql = (
                    "EXISTS(SELECT 1 FROM message_attachment_join AS maj "
                    "WHERE maj.message_id = m.ROWID)"
                )
            elif "cache_has_attachments" in message_columns:
                attachment_sql = "COALESCE(m.cache_has_attachments, 0) != 0"
            else:
                attachment_sql = "0"
            query = f"""
                SELECT m.ROWID AS message_id,
                       cmj.chat_id AS chat_id,
                       m.guid AS guid,
                       m.text AS text,
                       m.attributedBody IS NOT NULL AS has_encoded_payload,
                       m.date AS apple_date,
                       {associated_sql} AS associated_type,
                       {attachment_sql} AS has_attachment
                  FROM chat_message_join AS cmj
                  JOIN message AS m ON m.ROWID = cmj.message_id
                 WHERE cmj.chat_id IN ({placeholders})
              ORDER BY m.date ASC, m.ROWID ASC
            """
            try:
                rows = connection.execute(query, tuple(chat_ids)).fetchall()
            except sqlite3.Error as exc:
                raise MessagesSchemaError(
                    f"cannot read selected Messages conversations: {exc}"
                ) from exc
        stats = DiscoveryStats()
        messages: list[SourceMessage] = []
        seen_rows: set[tuple[int, int]] = set()
        boundary = start_at.astimezone(UTC)
        for row in rows:
            key = (int(row["message_id"]), int(row["chat_id"]))
            if key in seen_rows:
                continue
            seen_rows.add(key)
            stats.rows_seen += 1
            try:
                sent_at = apple_timestamp_to_datetime(row["apple_date"])
            except ValueError:
                stats.unsupported_timestamps += 1
                continue
            if sent_at < boundary:
                stats.before_window += 1
                continue
            if bool(row["has_attachment"]):
                # Attachment data is never imported, including when readable
                # message text remains eligible as a candidate.
                stats.attachments_omitted += 1
            text = row["text"]
            if int(row["associated_type"] or 0) != 0:
                stats.unsupported_records += 1
                continue
            if not isinstance(text, str) or not text.strip():
                if bool(row["has_encoded_payload"]):
                    stats.encoded_payloads += 1
                elif bool(row["has_attachment"]):
                    stats.attachment_only += 1
                else:
                    stats.unsupported_records += 1
                continue
            raw_source = str(row["guid"] or f"row:{key[0]}:chat:{key[1]}")
            messages.append(
                SourceMessage(
                    row_id=key[0],
                    chat_id=key[1],
                    source_hash=_hash("message-source", raw_source),
                    text=text,
                    sent_at=sent_at,
                )
            )
            stats.readable_messages += 1
        return messages, stats


def extract_urls(text: str) -> list[tuple[str, int, int]]:
    found: list[tuple[str, int, int]] = []
    for match in URL_RE.finditer(text):
        raw = match.group(0)
        url = raw.rstrip(TRAILING_URL_PUNCTUATION)
        if not url:
            continue
        end = match.start() + len(url)
        found.append((url, match.start(), end))
    return found


def non_url_note(text: str) -> str:
    pieces: list[str] = []
    offset = 0
    for _, start, end in extract_urls(text):
        pieces.append(text[offset:start])
        offset = end
    pieces.append(text[offset:])
    return re.sub(r"\s+", " ", "".join(pieces)).strip(" \t\r\n-:;,.")


def occurrence_candidates(messages: Sequence[SourceMessage]) -> list[Candidate]:
    results: list[Candidate] = []
    for message in messages:
        prefix = PREFIX_RE.match(message.text)
        if prefix:
            prefix_name = prefix.group(1).lower()
            text = message.text[prefix.end() :].strip()
            marker = _source_marker("whole-message", message.source_hash)
            occurrence = _hash("whole-occurrence", marker)
            label = "inbox" if prefix_name == "todo" else prefix_name
            results.append(
                Candidate(
                    candidate_id=_hash("picker", occurrence),
                    candidate_hash=_hash("whole-candidate", marker),
                    kind=CandidateKind.MESSAGE,
                    text=text,
                    url=None,
                    sent_at=message.sent_at,
                    source_marker=marker,
                    source_markers=(marker,),
                    source_hashes=(message.source_hash,),
                    occurrence_hashes=(occurrence,),
                    suggested_label=label,
                )
            )
            continue
        urls = extract_urls(message.text)
        if not urls:
            text = message.text.strip()
            marker = _source_marker("whole-message", message.source_hash)
            occurrence = _hash("whole-occurrence", marker)
            results.append(
                Candidate(
                    candidate_id=_hash("picker", occurrence),
                    candidate_hash=_hash("whole-candidate", marker),
                    kind=CandidateKind.MESSAGE,
                    text=text,
                    url=None,
                    sent_at=message.sent_at,
                    source_marker=marker,
                    source_markers=(marker,),
                    source_hashes=(message.source_hash,),
                    occurrence_hashes=(occurrence,),
                    suggested_label="inbox",
                )
            )
            continue
        note = non_url_note(message.text)
        seen_in_message: dict[str, int] = {}
        for url, _, _ in urls:
            index = seen_in_message.get(url, 0)
            seen_in_message[url] = index + 1
            marker_material = f"{message.source_hash}\0{url}\0{index}"
            marker = _source_marker("link-source", marker_material)
            occurrence = _hash("link-occurrence", marker_material)
            results.append(
                Candidate(
                    candidate_id=_hash("picker", occurrence),
                    candidate_hash=_hash("exact-url", url),
                    kind=CandidateKind.LINK,
                    text=note,
                    url=url,
                    sent_at=message.sent_at,
                    source_marker=marker,
                    source_markers=(marker,),
                    source_hashes=(message.source_hash,),
                    occurrence_hashes=(occurrence,),
                    suggested_label="explore",
                )
            )
    return results


def prepare_candidates(
    occurrences: Sequence[Candidate],
    snapshot: StateSnapshot,
    existing: ExistingIssues,
) -> tuple[list[Candidate], int]:
    """Apply occurrence decisions, consolidate exact URLs, and mark duplicates."""

    active: list[Candidate] = []
    encountered_occurrences = {
        occurrence
        for candidate in occurrences
        for occurrence in candidate.occurrence_hashes
    }
    unavailable = sum(
        1
        for occurrence, record in snapshot.decisions.items()
        if record.decision is Decision.APPROVED
        and occurrence not in encountered_occurrences
    )
    for candidate in occurrences:
        records = [snapshot.decisions.get(item) for item in candidate.occurrence_hashes]
        if any(record and record.decision is Decision.CAPTURED for record in records):
            continue
        if all(record and record.decision is Decision.DISMISSED for record in records):
            continue
        saved = next(
            (
                record
                for record in records
                if record is not None and record.decision is Decision.APPROVED
            ),
            None,
        )
        active.append(
            dataclasses.replace(
                candidate,
                saved_label=saved.label if saved else None,
                saved_supplemental_labels=(
                    saved.supplemental_labels if saved else ()
                ),
                saved_approved=saved is not None,
            )
        )

    grouped: dict[str, Candidate] = {}
    ordered_nonlinks: list[Candidate] = []
    for candidate in active:
        if candidate.kind is CandidateKind.MESSAGE:
            ordered_nonlinks.append(candidate)
            continue
        current = grouped.get(candidate.candidate_hash)
        if current is None:
            grouped[candidate.candidate_hash] = candidate
            continue
        newest = candidate if candidate.sent_at >= current.sent_at else current
        if candidate.text and current.text:
            newest_note = (
                candidate.text if candidate.sent_at >= current.sent_at else current.text
            )
        else:
            newest_note = candidate.text or current.text
        saved_label = newest.saved_label or current.saved_label or candidate.saved_label
        saved_supplemental_labels = (
            newest.saved_supplemental_labels
            or current.saved_supplemental_labels
            or candidate.saved_supplemental_labels
        )
        grouped[candidate.candidate_hash] = dataclasses.replace(
            newest,
            candidate_id=_hash("picker", candidate.candidate_hash),
            text=newest_note,
            source_markers=current.source_markers + candidate.source_markers,
            source_hashes=current.source_hashes + candidate.source_hashes,
            occurrence_hashes=current.occurrence_hashes + candidate.occurrence_hashes,
            occurrence_count=current.occurrence_count + candidate.occurrence_count,
            saved_label=saved_label,
            saved_supplemental_labels=saved_supplemental_labels,
            saved_approved=current.saved_approved or candidate.saved_approved,
        )
    combined = ordered_nonlinks + list(grouped.values())
    marked: list[Candidate] = []
    for candidate in combined:
        source_issue = next(
            (
                existing.source_markers[marker]
                for marker in candidate.source_markers
                if marker in existing.source_markers
            ),
            None,
        )
        url_issue = existing.urls.get(candidate.url) if candidate.url else None
        marked.append(
            dataclasses.replace(
                candidate,
                existing_source_issue=source_issue,
                existing_url_issue=url_issue,
            )
        )
    marked.sort(key=lambda item: (item.sent_at, item.candidate_id), reverse=True)
    return marked, unavailable


def sanitize_preview(value: str, limit: int = 140) -> str:
    cleaned = CONTROL_RE.sub(" ", value)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    if not cleaned:
        return "(no note)"
    if len(cleaned) <= limit:
        return cleaned
    shortened = cleaned[: limit - 1].rsplit(" ", 1)[0] or cleaned[: limit - 1]
    return shortened.rstrip() + "…"


def candidate_display(
    candidate: Candidate,
    staged_action: str | None = None,
    *,
    use_color: bool = False,
) -> str:
    timestamp = candidate.sent_at.astimezone().strftime("%Y-%m-%d %H:%M")
    status = staged_action or "pending"
    status_text = f"{status.upper():<7}"
    if use_color:
        status_text = f"{STATE_STYLES[status]}{status_text}{ANSI_RESET}"
    flag = "retry" if candidate.saved_approved else ""
    if candidate.existing_source_issue:
        flag = "source"
    elif candidate.existing_url_issue:
        flag = "exists"
    if candidate.kind is CandidateKind.LINK:
        content = " — ".join(part for part in (candidate.url, candidate.text) if part)
    else:
        content = candidate.text
    content = content or "(empty item)"
    labels = ",".join(candidate.labels)
    kind = "link" if candidate.kind is CandidateKind.LINK else "note"
    if candidate.occurrence_count > 1:
        kind = f"{kind} x{candidate.occurrence_count}"
    return (
        f"{status_text} {flag:<6} {labels:<9} {timestamp}  {kind:<7} "
        f"{sanitize_preview(content)}"
    )


def canonical_x_post_url(value: str) -> str | None:
    try:
        parsed = urllib.parse.urlsplit(value)
    except ValueError:
        return None
    host = (parsed.hostname or "").lower()
    if parsed.scheme != "https" or host not in X_POST_HOSTS:
        return None
    try:
        has_authority_extras = bool(
            parsed.username or parsed.password or parsed.port is not None
        )
    except ValueError:
        return None
    if has_authority_extras:
        return None
    match = X_POST_PATH_RE.fullmatch(parsed.path)
    if match is None:
        return None
    username, post_id = match.groups()
    return f"https://x.com/{username}/status/{post_id}"


def sanitize_link_preview(value: str, limit: int = 2000) -> str:
    cleaned = "".join(
        character
        for character in value
        if unicodedata.category(character) not in {"Cc", "Cf", "Cs"}
    )
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    if len(cleaned) <= limit:
        return cleaned
    shortened = cleaned[: limit - 1].rsplit(" ", 1)[0] or cleaned[: limit - 1]
    return shortened.rstrip() + "…"


class _BlockquoteTextParser(html.parser.HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self._depth = 0
        self.parts: list[str] = []

    def handle_starttag(
        self, tag: str, attrs: list[tuple[str, str | None]]
    ) -> None:
        del attrs
        if tag.lower() == "blockquote" and self._depth == 0:
            self._depth = 1
        elif self._depth:
            self._depth += 1

    def handle_endtag(self, tag: str) -> None:
        del tag
        if self._depth:
            self._depth -= 1

    def handle_data(self, data: str) -> None:
        if self._depth:
            self.parts.append(data)

    @property
    def text(self) -> str:
        return re.sub(r"\s+", " ", "".join(self.parts)).strip()


class _RejectPreviewRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(
        self,
        request: urllib.request.Request,
        file_pointer: Any,
        code: int,
        message: str,
        headers: Any,
        new_url: str,
    ) -> None:
        del request, file_pointer, code, message, headers, new_url
        return None


class LinkPreviewClient:
    def __init__(self, opener: Any | None = None) -> None:
        self._opener = opener or urllib.request.build_opener(
            urllib.request.ProxyHandler({}), _RejectPreviewRedirects()
        )

    def fetch_public(self, value: str) -> tuple[str, str] | None:
        post_url = canonical_x_post_url(value)
        if post_url is None:
            return None
        query = urllib.parse.urlencode(
            {
                "url": post_url,
                "omit_script": "true",
                "hide_thread": "true",
                "hide_media": "true",
                "dnt": "true",
            }
        )
        request = urllib.request.Request(
            f"{X_OEMBED_ENDPOINT}?{query}",
            headers={
                "Accept": "application/json",
                "User-Agent": "imessage-todo/1 link-preview",
            },
            method="GET",
        )
        try:
            with self._opener.open(request, timeout=5) as response:
                if getattr(response, "status", 200) != 200:
                    raise ValueError("unexpected preview response status")
                content_type = response.headers.get_content_type()
                if content_type != "application/json":
                    raise ValueError("unexpected preview response type")
                raw = response.read(PREVIEW_RESPONSE_LIMIT + 1)
                if len(raw) > PREVIEW_RESPONSE_LIMIT:
                    raise ValueError("preview response is too large")
            payload = json.loads(raw.decode("utf-8"))
            returned_url = (
                canonical_x_post_url(str(payload.get("url", "")))
                if isinstance(payload, dict)
                else None
            )
            if (
                not isinstance(payload, dict)
                or not isinstance(payload.get("html"), str)
                or returned_url is None
                or returned_url.rsplit("/", 1)[-1] != post_url.rsplit("/", 1)[-1]
            ):
                raise ValueError("preview response is missing embed markup")
            parser = _BlockquoteTextParser()
            parser.feed(payload["html"])
            body = parser.text
            if not body:
                raise ValueError("preview response has no visible post text")
        except (
            urllib.error.HTTPError,
            urllib.error.URLError,
            TimeoutError,
            OSError,
            UnicodeError,
            json.JSONDecodeError,
            ValueError,
        ):
            return None
        return post_url, sanitize_link_preview(body)

    def render(self, value: str) -> str:
        if canonical_x_post_url(value) is None:
            return (
                "Link preview not fetched\n\n"
                "Only public x.com and twitter.com post URLs are previewed."
            )
        post = self.fetch_public(value)
        if post is None:
            return (
                "X post preview unavailable\n\n"
                "The post may be private, deleted, or temporarily unavailable.\n\n"
                f"{canonical_x_post_url(value)}"
            )
        return f"X post\n\n{post[1]}\n\n{post[0]}"


def _require_executable(name: str) -> str:
    executable = shutil.which(name)
    if executable is None:
        raise IngestionError(f"required executable is unavailable on PATH: {name}")
    return executable


def _child_environment() -> dict[str, str]:
    environment = os.environ.copy()
    environment.pop(LINEAR_API_KEY_ENV, None)
    return environment


class FzfClient:
    def __init__(self, executable: str | None = None) -> None:
        self.executable = executable or _require_executable("fzf")
        self._restore_candidate_id: str | None = None

    def _run(self, arguments: Sequence[str], lines: Sequence[str]) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [self.executable, *arguments],
            input="\n".join(lines) + ("\n" if lines else ""),
            check=False,
            capture_output=True,
            text=True,
            env=_child_environment(),
        )

    @staticmethod
    def _surface_options() -> list[str]:
        options = [
            "--height=80%",
            "--layout=reverse",
            "--border=rounded",
            "--info=inline-right",
            "--no-hscroll",
            "--cycle",
            "--pointer=>",
            "--marker=+",
            "--gutter= ",
        ]
        if "NO_COLOR" in os.environ:
            options.append("--no-color")
        else:
            options.extend(("--ansi", "--color=fg+:-1"))
        return options

    @contextlib.contextmanager
    def _preview_options(
        self, candidates: Sequence[Candidate]
    ) -> Iterator[list[str]]:
        link_candidates = [
            item
            for item in candidates
            if item.kind is CandidateKind.LINK and item.url is not None
        ]
        if not link_candidates:
            yield []
            return
        candidate_urls = {
            item.candidate_id: canonical
            for item in link_candidates
            if (canonical := canonical_x_post_url(item.url or "")) is not None
        }
        external_ids = [
            item.candidate_id
            for item in link_candidates
            if canonical_x_post_url(item.url or "") is None
        ]
        with tempfile.TemporaryDirectory(prefix="imessage-todo-preview-") as directory:
            manifest = Path(directory) / "links.json"
            write_json_atomic(
                manifest,
                {
                    "version": 1,
                    "candidate_urls": candidate_urls,
                    "external_ids": external_ids,
                },
            )
            command = shlex.join(
                [
                    sys.executable,
                    str(Path(__file__).resolve()),
                    "__preview",
                    str(manifest),
                    "{1}",
                ]
            )
            yield [
                f"--preview={command}",
                "--preview-window=down,40%,wrap",
                "--preview-label=Link preview",
            ]

    def select_conversations(
        self, conversations: Sequence[SourceConversation]
    ) -> tuple[int, ...] | None:
        rows: dict[str, SourceConversation] = {}
        lines: list[str] = []
        for conversation in conversations:
            opaque = _hash("setup-chat", str(conversation.chat_id))
            rows[opaque] = conversation
            latest = (
                conversation.latest_at.astimezone().strftime("%Y-%m-%d")
                if conversation.latest_at
                else "unknown"
            )
            display = sanitize_preview(conversation.display_name, 32)
            service = sanitize_preview(conversation.service, 10)
            lines.append(
                f"{opaque}\t{display:<32} {service:<10} "
                f"{conversation.message_count:>8}  {latest}"
            )
        result = self._run(
            [
                *self._surface_options(),
                "--multi",
                "--delimiter=\t",
                "--with-nth=2..",
                "--prompt=Filter sources > ",
                "--header=Tab toggle  Enter confirm  Esc cancel\n"
                "NAME                             SERVICE    MESSAGES  LATEST",
            ],
            lines,
        )
        if result.returncode in {1, 130}:
            return None
        if result.returncode != 0:
            raise IngestionError(
                f"fzf conversation selection failed (exit {result.returncode})"
            )
        selected: list[int] = []
        for line in result.stdout.splitlines():
            opaque = line.split("\t", 1)[0]
            conversation = rows.get(opaque)
            if conversation is not None:
                selected.append(conversation.chat_id)
        return tuple(dict.fromkeys(selected)) or None

    def choose_action(
        self,
        candidates: Sequence[Candidate],
        staged_actions: Mapping[str, str],
    ) -> tuple[str, list[str]] | None:
        use_color = "NO_COLOR" not in os.environ
        lines = [
            f"{item.candidate_id}\t"
            f"{candidate_display(item, staged_actions.get(item.candidate_id), use_color=use_color)}"
            for item in candidates
        ]
        restore_position = next(
            (
                index
                for index, item in enumerate(candidates, start=1)
                if item.candidate_id == self._restore_candidate_id
            ),
            None,
        )
        restore_options = (
            ["--sync", f"--bind=start:pos({restore_position})"]
            if restore_position is not None
            else []
        )
        pending_count = len(candidates) - len(staged_actions)
        with self._preview_options(candidates) as preview_options:
            result = self._run(
                [
                    *self._surface_options(),
                    *restore_options,
                    *preview_options,
                    "--multi",
                    "--delimiter=\t",
                    "--with-nth=2..",
                    "--expect=enter,ctrl-x,ctrl-p",
                    f"--prompt=Filter {pending_count} pending > ",
                    "--header=Tab toggle  Enter create  Ctrl-X dismiss  "
                    "Ctrl-P pending  Esc summary\n"
                    "STATE   FLAG   LABEL     DATE              TYPE    ITEM",
                ],
                lines,
            )
        if result.returncode in {1, 130}:
            return None
        if result.returncode != 0:
            raise IngestionError(f"fzf review failed (exit {result.returncode})")
        output = result.stdout.splitlines()
        if not output:
            return None
        if output[0] in {"enter", "ctrl-x", "ctrl-p"}:
            action = output.pop(0)
        else:
            action = "enter"
        selected = [line.split("\t", 1)[0] for line in output if line]
        if not selected:
            return None
        self._restore_candidate_id = selected[-1]
        return action, selected


def review_picker(
    candidates: Sequence[Candidate], fzf: FzfClient, *, create_all: bool = False
) -> ReviewSelection:
    retry_by_id = {
        item.candidate_id: item
        for item in candidates
        if item.creatable and item.saved_approved
    }
    candidate_by_id = {
        item.candidate_id: item
        for item in candidates
        if item.creatable and not item.saved_approved
    }
    staged_actions: dict[str, str] = {
        identifier: "create"
        for identifier, item in candidate_by_id.items()
        if create_all and not item.existing_url_issue
    }
    # Exact URL matches remain visible so selecting Create can request the
    # explicit override in the final summary. Source matches are never present.
    while candidate_by_id:
        result = fzf.choose_action(list(candidate_by_id.values()), staged_actions)
        if result is None:
            break
        action, selected_ids = result
        for identifier in selected_ids:
            if identifier not in candidate_by_id:
                continue
            if action == "ctrl-p":
                staged_actions.pop(identifier, None)
            elif action == "ctrl-x":
                staged_actions[identifier] = "dismiss"
            else:
                staged_actions[identifier] = "create"
    creates = sorted(
        list(retry_by_id.values())
        + [
            candidate_by_id[identifier]
            for identifier, action in staged_actions.items()
            if action == "create"
        ],
        key=lambda item: item.sent_at,
        reverse=True,
    )
    dismissals = sorted(
        (
            candidate_by_id[identifier]
            for identifier, action in staged_actions.items()
            if action == "dismiss"
        ),
        key=lambda item: item.sent_at,
        reverse=True,
    )
    return ReviewSelection(
        creates=creates,
        dismissals=dismissals,
        labels={item.candidate_id: item.label for item in creates},
        url_overrides=set(),
        pending_count=len(candidate_by_id) - len(staged_actions),
        supplemental_labels={
            item.candidate_id: item.saved_supplemental_labels for item in creates
        },
    )


def _first_meaningful_line(text: str) -> str:
    for line in text.splitlines():
        cleaned = re.sub(r"\s+", " ", line).strip()
        if cleaned:
            return cleaned
    return "Messages item"


def _bounded_title(value: str, limit: int = 240) -> str:
    cleaned = CONTROL_RE.sub(" ", value)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    if len(cleaned) <= limit:
        return cleaned
    shortened = cleaned[: limit - 1].rsplit(" ", 1)[0] or cleaned[: limit - 1]
    return shortened.rstrip() + "…"


def sanitize_issue_text(value: str) -> str:
    """Remove invisible controls while retaining intentional tabs/newlines."""

    normalized = value.replace("\r\n", "\n").replace("\r", "\n")
    return re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", " ", normalized)


def _validate_labels(label: str, supplemental_labels: Sequence[str]) -> tuple[str, ...]:
    if label not in WORKFLOW_LABELS:
        raise IngestionError(f"unsupported workflow label: {label}")
    invalid = [item for item in supplemental_labels if item not in SUPPLEMENTAL_LABELS]
    if invalid:
        raise IngestionError(f"unsupported supplemental issue label: {invalid[0]}")
    return tuple(dict.fromkeys(supplemental_labels))


def issue_for(
    candidate: Candidate,
    label: str,
    supplemental_labels: Sequence[str] = (),
) -> IssueDraft:
    validated_supplemental = _validate_labels(label, supplemental_labels)
    if candidate.kind is CandidateKind.LINK:
        if candidate.url is None:
            raise IngestionError("link candidate has no URL")
        approved_note = sanitize_issue_text(candidate.text)
        approved_url = sanitize_issue_text(candidate.url)
        if approved_note:
            title = _first_meaningful_line(approved_note)
        else:
            parsed = urllib.parse.urlsplit(approved_url)
            local_name = (parsed.netloc + (parsed.path if parsed.path != "/" else "")).strip()
            title = "Read: " + (local_name or "link")
        note_section = (
            f"## Note\n\n{approved_note}\n\n" if approved_note else ""
        )
        body = (
            note_section
            + "## Source\n\n"
            + f"- URL: {approved_url}\n"
            + f"- Message timestamp: {iso_z(candidate.sent_at)}\n"
            + f"- iMessage-Todo-Source: `{candidate.source_marker}`\n"
        )
    else:
        approved_text = sanitize_issue_text(candidate.text)
        title = _first_meaningful_line(approved_text)
        item = approved_text or "(No text remained after the recognized prefix.)"
        body = (
            f"## Item\n\n{item}\n\n"
            + "## Source\n\n"
            + f"- Message timestamp: {iso_z(candidate.sent_at)}\n"
            + f"- iMessage-Todo-Source: `{candidate.source_marker}`\n"
        )
    return IssueDraft(
        title=_bounded_title(title),
        body=body,
        label=label,
        supplemental_labels=validated_supplemental,
    )


def extract_existing_issues(
    payload: Any, *, body_field: str = "body", source: str = "GitHub CLI"
) -> ExistingIssues:
    source_markers: dict[str, str] = {}
    urls: dict[str, str] = {}
    if not isinstance(payload, list):
        raise IngestionError(f"{source} returned an unexpected issue list")
    for issue in payload:
        if not isinstance(issue, Mapping):
            continue
        body = issue.get(body_field)
        issue_url = issue.get("url")
        if not isinstance(body, str) or not isinstance(issue_url, str):
            continue
        for match in SOURCE_MARKER_RE.finditer(body):
            source_markers[match.group(1).lower()] = issue_url
        for url, _, _ in extract_urls(body):
            urls[url] = issue_url
    return ExistingIssues(source_markers=source_markers, urls=urls)


class GitHubClient:
    def __init__(self, repository: str, executable: str | None = None) -> None:
        if not repository.strip():
            raise IngestionError("GitHub repository must not be empty")
        self.repository = repository.strip()
        self.executable = executable or _require_executable("gh")

    def _run(self, arguments: Sequence[str]) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [self.executable, *arguments],
            check=False,
            capture_output=True,
            text=True,
            env=_child_environment(),
        )

    def preflight(self) -> None:
        result = self._run(
            ["repo", "view", self.repository, "--json", "nameWithOwner"]
        )
        if result.returncode != 0:
            raise IngestionError(
                f"cannot access GitHub repository {self.repository} "
                f"(gh exit {result.returncode}); run gh auth status and gh repo view"
            )

    def existing_issues(self) -> ExistingIssues:
        # Request only reconciliation fields. gh owns cursor pagination; this
        # query includes both open and closed issues, without a total-count cap.
        owner, separator, name = self.repository.partition("/")
        if not separator or not owner or not name:
            raise IngestionError("GitHub destination must be owner/repository")
        query = """
            query($owner: String!, $name: String!, $endCursor: String) {
              repository(owner: $owner, name: $name) {
                issues(first: 100, after: $endCursor,
                       orderBy: {field: CREATED_AT, direction: ASC}) {
                  nodes { url body }
                  pageInfo { hasNextPage endCursor }
                }
              }
            }
        """
        result = self._run(
            [
                "api", "graphql", "--paginate", "--slurp",
                "-F", f"owner={owner}", "-F", f"name={name}", "-f", f"query={query}",
            ]
        )
        if result.returncode != 0:
            raise IngestionError(
                f"cannot read existing issues in {self.repository} "
                f"(gh exit {result.returncode})"
            )
        try:
            pages = json.loads(result.stdout)
            if not isinstance(pages, list) or not pages:
                raise ValueError
            issues: list[dict[str, Any]] = []
            for index, page in enumerate(pages):
                if page.get("errors"):
                    raise ValueError
                connection = page["data"]["repository"]["issues"]
                nodes = connection["nodes"]
                if not isinstance(nodes, list):
                    raise ValueError
                info = connection["pageInfo"]
                if info["hasNextPage"] is not (index < len(pages) - 1):
                    raise ValueError
                if info["hasNextPage"] and not info.get("endCursor"):
                    raise ValueError
                for node in nodes:
                    if not isinstance(node, dict) or not isinstance(node.get("url"), str):
                        raise ValueError
                    if "body" not in node or (
                        node["body"] is not None and not isinstance(node["body"], str)
                    ):
                        raise ValueError
                    issues.append(node)
        except (ValueError, KeyError, TypeError, AttributeError) as exc:
            # Never echo API output: it can contain private issue bodies.
            raise IngestionError(
                "GitHub CLI returned an incomplete or invalid issue scan"
            ) from exc
        return extract_existing_issues(issues)

    def create_issue(self, draft: IssueDraft) -> str:
        temporary: str | None = None
        try:
            with tempfile.NamedTemporaryFile(
                mode="w", encoding="utf-8", prefix="imessage-todo.", delete=False
            ) as handle:
                temporary = handle.name
                os.fchmod(handle.fileno(), 0o600)
                handle.write(draft.body)
                handle.flush()
                os.fsync(handle.fileno())
            arguments = [
                "issue",
                "create",
                "--repo",
                self.repository,
                "--title",
                draft.title,
                "--body-file",
                temporary,
            ]
            for label in draft.labels:
                arguments.extend(("--label", label))
            result = self._run(arguments)
        except OSError as exc:
            raise CaptureError(
                f"cannot prepare private GitHub issue body: {exc}",
                safe_detail="could not prepare mode-0600 issue body file",
            ) from exc
        finally:
            if temporary:
                with contextlib.suppress(OSError):
                    Path(temporary).unlink()
        if result.returncode != 0:
            # gh may echo command arguments or request content on failure. Do
            # not copy that output into logs or durable state.
            detail = f"GitHub issue creation failed (exit {result.returncode})"
            raise CaptureError(
                detail,
                safe_detail=detail,
            )
        match = GITHUB_ISSUE_RECEIPT_RE.search(result.stdout)
        if not match:
            raise CaptureError(
                "GitHub CLI did not return an issue URL",
                safe_detail="GitHub CLI returned no durable issue receipt",
            )
        return match.group(0)


class _RejectLinearRedirects(urllib.request.HTTPRedirectHandler):
    """Never forward the Linear authorization header to a redirected host."""

    def redirect_request(
        self,
        req: urllib.request.Request,
        fp: Any,
        code: int,
        msg: str,
        headers: Any,
        newurl: str,
    ) -> None:
        return None


class LinearClient:
    _TEAM_QUERY = """
        query IMessageTodoDestination($teamId: String!, $labelNames: [String!]!) {
          team(id: $teamId) {
            id
            name
            labels(
              first: 50
              includeArchived: false
              filter: {name: {in: $labelNames}, isGroup: {eq: false}}
            ) {
              nodes { id name }
            }
          }
        }
    """
    _ISSUES_QUERY = """
        query IMessageTodoIssues($teamId: String!, $after: String) {
          team(id: $teamId) {
            issues(first: 100, after: $after, includeArchived: true) {
              nodes { url description }
              pageInfo { hasNextPage endCursor }
            }
          }
        }
    """
    _CREATE_MUTATION = """
        mutation IMessageTodoIssueCreate($input: IssueCreateInput!) {
          issueCreate(input: $input) {
            success
            issue { id identifier url }
          }
        }
    """

    def __init__(self, team_id: str, api_key: str) -> None:
        if not team_id.strip():
            raise IngestionError("Linear team ID must not be empty")
        if not api_key.strip():
            raise IngestionError(
                f"{LINEAR_API_KEY_ENV} is missing; inject a team-scoped Linear "
                "personal API key with Read and Create issues permissions"
            )
        self.team_id = team_id.strip()
        self._api_key = api_key.strip()
        self._label_ids: dict[str, str] | None = None
        self.team_name: str | None = None
        self._opener = urllib.request.build_opener(_RejectLinearRedirects())

    @classmethod
    def from_environment(cls, team_id: str) -> "LinearClient":
        # Remove the credential before fzf or any other child process is launched.
        # The key remains only in this client instance for HTTPS requests to Linear.
        api_key = os.environ.pop(LINEAR_API_KEY_ENV, "")
        return cls(team_id, api_key)

    def _graphql(self, query: str, variables: Mapping[str, Any]) -> Mapping[str, Any]:
        request = urllib.request.Request(
            LINEAR_API_ENDPOINT,
            data=json.dumps(
                {"query": query, "variables": dict(variables)},
                separators=(",", ":"),
            ).encode("utf-8"),
            headers={
                "Authorization": self._api_key,
                "Content-Type": "application/json",
                "User-Agent": "imessage-todo/1",
            },
            method="POST",
        )
        try:
            with self._opener.open(request, timeout=20) as response:
                status = getattr(response, "status", 200)
                response_body = response.read()
        except urllib.error.HTTPError as exc:
            raise IngestionError(
                f"Linear API request failed (HTTP {exc.code})"
            ) from None
        except (urllib.error.URLError, TimeoutError, OSError):
            raise IngestionError("Linear API request failed (network error)") from None
        if status != 200:
            raise IngestionError(f"Linear API request failed (HTTP {status})")
        try:
            payload = json.loads(response_body.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            raise IngestionError("Linear API returned invalid JSON") from None
        if not isinstance(payload, Mapping):
            raise IngestionError("Linear API returned an unexpected response")
        if payload.get("errors"):
            # GraphQL errors can echo input. Never copy their messages into logs or
            # durable state because issue creation includes approved private text.
            raise IngestionError("Linear API returned GraphQL errors")
        data = payload.get("data")
        if not isinstance(data, Mapping):
            raise IngestionError("Linear API returned no data")
        return data

    def preflight(self) -> None:
        if self._label_ids is not None:
            return
        data = self._graphql(
            self._TEAM_QUERY,
            {"teamId": self.team_id, "labelNames": list(ALLOWED_LABELS)},
        )
        team = data.get("team")
        if not isinstance(team, Mapping):
            raise IngestionError(
                f"cannot access Linear team {self.team_id}; verify the team ID "
                "and API-key scope"
            )
        labels = team.get("labels")
        nodes = labels.get("nodes") if isinstance(labels, Mapping) else None
        if not isinstance(nodes, list):
            raise IngestionError("Linear API returned an unexpected label list")
        resolved: dict[str, str] = {}
        ambiguous: set[str] = set()
        for node in nodes:
            if not isinstance(node, Mapping):
                continue
            name = node.get("name")
            label_id = node.get("id")
            if name not in ALLOWED_LABELS or not isinstance(label_id, str):
                continue
            if name in resolved and resolved[name] != label_id:
                ambiguous.add(name)
            else:
                resolved[name] = label_id
        if ambiguous:
            names = ", ".join(sorted(ambiguous))
            raise IngestionError(
                f"Linear team has ambiguous required label names: {names}; "
                "merge or rename duplicates before continuing"
            )
        missing = [name for name in ALLOWED_LABELS if name not in resolved]
        if missing:
            raise IngestionError(
                "Linear team is missing required labels: " + ", ".join(missing)
            )
        team_name = team.get("name")
        self.team_name = team_name if isinstance(team_name, str) else self.team_id
        self._label_ids = resolved

    def existing_issues(self) -> ExistingIssues:
        self.preflight()
        records: list[Mapping[str, Any]] = []
        after: str | None = None
        seen_cursors: set[str] = set()
        while True:
            data = self._graphql(
                self._ISSUES_QUERY, {"teamId": self.team_id, "after": after}
            )
            team = data.get("team")
            issues = team.get("issues") if isinstance(team, Mapping) else None
            nodes = issues.get("nodes") if isinstance(issues, Mapping) else None
            page_info = issues.get("pageInfo") if isinstance(issues, Mapping) else None
            if not isinstance(nodes, list) or not isinstance(page_info, Mapping):
                raise IngestionError("Linear API returned an unexpected issue list")
            records.extend(node for node in nodes if isinstance(node, Mapping))
            if page_info.get("hasNextPage") is not True:
                break
            cursor = page_info.get("endCursor")
            if not isinstance(cursor, str) or not cursor or cursor in seen_cursors:
                raise IngestionError("Linear API returned invalid issue pagination")
            seen_cursors.add(cursor)
            after = cursor
        return extract_existing_issues(
            records, body_field="description", source="Linear API"
        )

    def create_issue(self, draft: IssueDraft) -> str:
        try:
            self.preflight()
            assert self._label_ids is not None
            data = self._graphql(
                self._CREATE_MUTATION,
                {
                    "input": {
                        "teamId": self.team_id,
                        "title": draft.title,
                        "description": draft.body,
                        "labelIds": [self._label_ids[name] for name in draft.labels],
                    }
                },
            )
            payload = data.get("issueCreate")
            issue = payload.get("issue") if isinstance(payload, Mapping) else None
            issue_url = issue.get("url") if isinstance(issue, Mapping) else None
            parsed = urllib.parse.urlsplit(issue_url) if isinstance(issue_url, str) else None
            if (
                not isinstance(payload, Mapping)
                or payload.get("success") is not True
                or parsed is None
                or parsed.scheme != "https"
                or parsed.netloc != "linear.app"
                or not parsed.path.strip("/")
            ):
                raise IngestionError("Linear API returned no durable issue receipt")
            return issue_url
        except IngestionError:
            detail = "Linear issue creation failed"
            raise CaptureError(detail, safe_detail=detail) from None


class StateStore:
    SCHEMA = (
        "CREATE TABLE IF NOT EXISTS metadata ("
        "key TEXT PRIMARY KEY, value TEXT NOT NULL)",
        "CREATE TABLE IF NOT EXISTS occurrence_decisions ("
        "occurrence_hash TEXT PRIMARY KEY, "
        "candidate_hash TEXT NOT NULL, "
        "source_hash TEXT NOT NULL, "
        "decision TEXT NOT NULL CHECK(decision IN ('approved','dismissed','captured')), "
        "label TEXT CHECK(label IS NULL OR label IN ('inbox','explore','implement')), "
        "supplemental_labels TEXT NOT NULL DEFAULT '', "
        "decided_at TEXT NOT NULL, "
        "issue_url TEXT, "
        "failure_detail TEXT)",
        "CREATE INDEX IF NOT EXISTS occurrence_candidate_idx "
        "ON occurrence_decisions(candidate_hash)",
    )

    def __init__(self, path: Path) -> None:
        self.path = path

    @staticmethod
    def _validate_version(connection: sqlite3.Connection, path: Path) -> int:
        tables = {
            str(row[0])
            for row in connection.execute(
                "SELECT name FROM sqlite_master WHERE type = 'table'"
            )
        }
        if "metadata" not in tables or "occurrence_decisions" not in tables:
            raise IngestionError(f"state database {path} has an unsupported schema")
        row = connection.execute(
            "SELECT value FROM metadata WHERE key = 'schema_version'"
        ).fetchone()
        if row is None or str(row[0]) not in {"1", str(STATE_SCHEMA_VERSION)}:
            raise IngestionError(f"state database {path} has an unsupported version")
        return int(row[0])

    def initialize(self) -> sqlite3.Connection:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        connection: sqlite3.Connection | None = None
        try:
            try:
                self.path.stat()
                existed = True
            except FileNotFoundError:
                existed = False
            except OSError as exc:
                raise IngestionError(
                    f"cannot inspect state database {self.path}: {exc}"
                ) from exc
            if existed and not _safe_permissions(self.path):
                raise IngestionError(f"state database {self.path} must have mode 0600")
            descriptor = os.open(self.path, os.O_RDWR | os.O_CREAT, 0o600)
            os.close(descriptor)
            os.chmod(self.path, 0o600)
            connection = sqlite3.connect(self.path)
            connection.row_factory = sqlite3.Row
            existing_tables = {
                str(row[0])
                for row in connection.execute(
                    "SELECT name FROM sqlite_master WHERE type = 'table'"
                )
            }
            existing_version: int | None = None
            if existed and existing_tables:
                existing_version = self._validate_version(connection, self.path)
            with connection:
                if existing_version == 1:
                    connection.execute(
                        "ALTER TABLE occurrence_decisions "
                        "ADD COLUMN supplemental_labels TEXT NOT NULL DEFAULT ''"
                    )
                    connection.execute(
                        "UPDATE metadata SET value = ? WHERE key = 'schema_version'",
                        (str(STATE_SCHEMA_VERSION),),
                    )
                for statement in self.SCHEMA:
                    connection.execute(statement)
                existing = connection.execute(
                    "SELECT value FROM metadata WHERE key = 'schema_version'"
                ).fetchone()
                if existing is None:
                    connection.execute(
                        "INSERT INTO metadata(key, value) VALUES('schema_version', ?)",
                        (str(STATE_SCHEMA_VERSION),),
                    )
                elif str(existing[0]) != str(STATE_SCHEMA_VERSION):
                    raise IngestionError(
                        f"state database {self.path} has an unsupported version"
                    )
            return connection
        except IngestionError:
            if connection is not None:
                connection.close()
            raise
        except (OSError, sqlite3.Error) as exc:
            if connection is not None:
                connection.close()
            raise IngestionError(f"cannot initialize state {self.path}: {exc}") from exc

    def snapshot(self) -> StateSnapshot:
        try:
            self.path.stat()
        except FileNotFoundError:
            return StateSnapshot.empty()
        except OSError as exc:
            raise IngestionError(
                f"cannot inspect state database {self.path}: {exc}"
            ) from exc
        if not _safe_permissions(self.path):
            raise IngestionError(f"state database {self.path} must have mode 0600")
        uri = self.path.resolve().as_uri() + "?mode=ro"
        try:
            connection = sqlite3.connect(uri, uri=True)
            connection.row_factory = sqlite3.Row
            version = self._validate_version(connection, self.path)
            supplemental_projection = (
                "supplemental_labels" if version >= 2 else "'' AS supplemental_labels"
            )
            rows = connection.execute(
                "SELECT occurrence_hash, candidate_hash, source_hash, decision, "
                f"label, {supplemental_projection}, issue_url, failure_detail "
                "FROM occurrence_decisions"
            ).fetchall()
        except (sqlite3.Error, ValueError) as exc:
            raise IngestionError(f"cannot read state {self.path}: {exc}") from exc
        finally:
            if "connection" in locals():
                connection.close()
        decisions = {
            str(row["occurrence_hash"]): DecisionRecord(
                occurrence_hash=str(row["occurrence_hash"]),
                candidate_hash=str(row["candidate_hash"]),
                source_hash=str(row["source_hash"]),
                decision=Decision(str(row["decision"])),
                label=str(row["label"]) if row["label"] is not None else None,
                supplemental_labels=tuple(
                    item
                    for item in str(row["supplemental_labels"]).split(",")
                    if item
                ),
                issue_url=(
                    str(row["issue_url"]) if row["issue_url"] is not None else None
                ),
                failure_detail=(
                    str(row["failure_detail"])
                    if row["failure_detail"] is not None
                    else None
                ),
            )
            for row in rows
        }
        return StateSnapshot(decisions=decisions)

    @staticmethod
    def _rows(candidate: Candidate) -> Iterable[tuple[str, str, str]]:
        for occurrence, source_hash in zip(
            candidate.occurrence_hashes, candidate.source_hashes, strict=True
        ):
            yield occurrence, candidate.candidate_hash, source_hash

    def _set_decision(
        self,
        candidate: Candidate,
        decision: Decision,
        *,
        label: str | None,
        supplemental_labels: Sequence[str] = (),
        issue_url: str | None,
        failure_detail: str | None,
    ) -> None:
        validated_supplemental = (
            _validate_labels(label, supplemental_labels) if label is not None else ()
        )
        connection = self.initialize()
        try:
            now = iso_z()
            with connection:
                for occurrence, candidate_hash, source_hash in self._rows(candidate):
                    connection.execute(
                        """
                        INSERT INTO occurrence_decisions(
                            occurrence_hash, candidate_hash, source_hash, decision,
                            label, supplemental_labels, decided_at, issue_url,
                            failure_detail
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                        ON CONFLICT(occurrence_hash) DO UPDATE SET
                            candidate_hash=excluded.candidate_hash,
                            source_hash=excluded.source_hash,
                            decision=excluded.decision,
                            label=excluded.label,
                            supplemental_labels=excluded.supplemental_labels,
                            decided_at=excluded.decided_at,
                            issue_url=excluded.issue_url,
                            failure_detail=excluded.failure_detail
                        """,
                        (
                            occurrence,
                            candidate_hash,
                            source_hash,
                            decision.value,
                            label,
                            ",".join(validated_supplemental),
                            now,
                            issue_url,
                            failure_detail,
                        ),
                    )
        except sqlite3.Error as exc:
            raise IngestionError(f"cannot update state {self.path}: {exc}") from exc
        finally:
            connection.close()

    def approve(
        self,
        candidate: Candidate,
        label: str,
        supplemental_labels: Sequence[str] = (),
    ) -> None:
        self._set_decision(
            candidate,
            Decision.APPROVED,
            label=label,
            supplemental_labels=supplemental_labels,
            issue_url=None,
            failure_detail=None,
        )

    def dismiss(self, candidate: Candidate) -> None:
        self._set_decision(
            candidate,
            Decision.DISMISSED,
            label=None,
            issue_url=None,
            failure_detail=None,
        )

    def failure(
        self,
        candidate: Candidate,
        label: str,
        safe_detail: str,
        supplemental_labels: Sequence[str] = (),
    ) -> None:
        self._set_decision(
            candidate,
            Decision.APPROVED,
            label=label,
            supplemental_labels=supplemental_labels,
            issue_url=None,
            failure_detail=sanitize_preview(safe_detail, 240),
        )

    def capture(
        self,
        candidate: Candidate,
        label: str,
        issue_url: str,
        supplemental_labels: Sequence[str] = (),
    ) -> None:
        # Every occurrence receipt for a consolidated candidate is committed in
        # one transaction, so a returned URL cannot be only partly recorded.
        self._set_decision(
            candidate,
            Decision.CAPTURED,
            label=label,
            supplemental_labels=supplemental_labels,
            issue_url=issue_url,
            failure_detail=None,
        )


def print_discovery(stats: DiscoveryStats, candidate_count: int) -> None:
    print("Review inventory")
    print(f"  Candidates: {candidate_count}")
    print(f"  Readable messages: {stats.readable_messages}")
    print(
        "  Coverage gaps: "
        f"encoded text-null={stats.encoded_payloads}, "
        f"attachment-bearing (attachments omitted)={stats.attachments_omitted}, "
        f"attachment-only={stats.attachment_only}, "
        f"unsupported records={stats.unsupported_records}, "
        f"unsupported timestamps={stats.unsupported_timestamps}."
    )
    if stats.omitted or stats.attachments_omitted:
        print(
            "Coverage warning: attachments and unsupported payload portions were "
            "not imported; these counts are not treated as successful decodes."
        )


def finalize_selection(
    selection: ReviewSelection,
    *,
    input_fn: Callable[[str], str] = input,
    dry_run: bool = False,
    local: bool = False,
) -> bool:
    if local:
        print("LOCAL INBOX: Create saves approved content on this Mac. GitHub publication requires separate confirmation.")
    heading = "Dry-run summary" if dry_run else "Review summary"
    print(f"\n{heading}")
    print(
        f"  {len(selection.creates)} create  "
        f"{len(selection.dismissals)} dismiss  "
        f"{selection.pending_count} pending"
    )
    print(f"\nCreate ({len(selection.creates)})")
    for index, candidate in enumerate(selection.creates, 1):
        label = selection.labels[candidate.candidate_id]
        supplemental_labels = selection.supplemental_labels.get(
            candidate.candidate_id, ()
        )
        label_summary = ", ".join((label, *supplemental_labels))
        if candidate.kind is CandidateKind.LINK:
            selected_url = candidate.url or "(missing URL)"
            print(
                f"  {index}. [{label_summary}] "
                f"{sanitize_preview(selected_url, max(140, len(selected_url) + 1))}"
            )
            if candidate.text:
                print(f"    Note: {sanitize_preview(candidate.text, 100)}")
        else:
            print(
                f"  {index}. [{label_summary}] "
                f"{sanitize_preview(candidate.text or '(empty item)', 100)}"
            )
        while True:
            current = ",".join((label, *supplemental_labels))
            replacement = input_fn(
                f"    Labels [{current}] (workflow: {'/'.join(WORKFLOW_LABELS)}; "
                f"optional: {'/'.join(SUPPLEMENTAL_LABELS)}; Enter keeps): "
            ).strip().lower()
            if not replacement:
                break
            if replacement in {"none", "-"}:
                supplemental_labels = ()
                selection.supplemental_labels[candidate.candidate_id] = ()
                break
            requested = tuple(
                dict.fromkeys(
                    item.strip() for item in replacement.split(",") if item.strip()
                )
            )
            if requested and all(item in ALLOWED_LABELS for item in requested):
                requested_workflows = [
                    item for item in requested if item in WORKFLOW_LABELS
                ]
                if len(requested_workflows) <= 1:
                    label = requested_workflows[0] if requested_workflows else label
                    supplemental_labels = tuple(
                        item for item in requested if item in SUPPLEMENTAL_LABELS
                    )
                    selection.labels[candidate.candidate_id] = label
                    selection.supplemental_labels[
                        candidate.candidate_id
                    ] = supplemental_labels
                    break
            print(
                "    Choose at most one workflow label and any optional labels, "
                "separated by commas."
            )
        if candidate.existing_url_issue:
            answer = input_fn(
                "    Exact URL already exists. Type OVERRIDE to create another item: "
            ).strip()
            if answer != "OVERRIDE":
                print("    Not staged: URL override was not confirmed.")
            else:
                selection.url_overrides.add(candidate.candidate_id)
    print(f"\nDismiss ({len(selection.dismissals)})")
    for index, candidate in enumerate(selection.dismissals, 1):
        if candidate.kind is CandidateKind.LINK:
            selected_url = candidate.url or "(missing URL)"
            print(
                f"  {index}. "
                f"{sanitize_preview(selected_url, max(140, len(selected_url) + 1))}"
            )
            if candidate.text:
                print(f"    Note: {sanitize_preview(candidate.text, 100)}")
        else:
            print(
                f"  {index}. "
                f"{sanitize_preview(candidate.text or '(empty item)', 100)}"
            )
    print(f"\nPending ({selection.pending_count})")
    if selection.pending_count:
        print("  Left unchanged for the next review.")
    actionable_creates = [
        item
        for item in selection.creates
        if not item.existing_url_issue or item.candidate_id in selection.url_overrides
    ]
    if not actionable_creates and not selection.dismissals:
        print("No confirmed changes are staged.")
        return False
    if dry_run:
        prompt = (
            "Type CONFIRM to finish this dry run; no state or GitHub changes "
            "will be made. Enter keeps waiting; any other input cancels: "
        )
    else:
        prompt = (
            f"Type CONFIRM to apply {len(actionable_creates)} create(s) and "
            f"{len(selection.dismissals)} dismissal(s). Enter keeps waiting; "
            "any other input cancels: "
        )
    while True:
        answer = input_fn(prompt).strip()
        if answer == "CONFIRM":
            return True
        if answer:
            return False


def run_setup(
    args: argparse.Namespace,
    paths: Paths,
    *,
    now: dt.datetime | None = None,
    fzf: FzfClient | None = None,
    require_tty: bool = True,
) -> int:
    if require_tty and not sys.stdin.isatty():
        raise IngestionError("setup requires an interactive terminal")
    with advisory_lock(paths.lock):
        conversations = MessagesDatabase(paths.messages_db).conversations()
        if not conversations:
            raise IngestionError("Messages contains no conversations to select")
        selected = (fzf or FzfClient()).select_conversations(conversations)
        if not selected:
            print("Setup canceled; configuration was not changed.")
            return 0
        local_now = now or dt.datetime.now().astimezone()
        if local_now.tzinfo is None:
            local_now = local_now.astimezone()
        start = two_calendar_months_before(local_now)
        destination = destination_from_args(args)
        payload: dict[str, Any] = {
            "version": CONFIG_VERSION,
            "chat_ids": list(selected),
            "initial_review_start": start.isoformat(timespec="seconds"),
            "configured_at": local_now.isoformat(timespec="seconds"),
        }
        payload.update(destination_config(destination))
        write_json_atomic(
            paths.config,
            payload,
        )
        print(
            f"Configured {len(selected)} source conversation(s); initial review starts "
            f"{start.isoformat(timespec='seconds')}; destination is "
            f"{destination.description}."
        )
        return 0


@contextlib.contextmanager
def review_stage(name: str, enabled: bool) -> Iterator[None]:
    """Emit aggregate timing only; keep private candidate data out of metrics."""
    if not enabled:
        yield
        return
    started = time.perf_counter()
    try:
        yield
    finally:
        print(f"Timing {name}: {time.perf_counter() - started:.3f}s", file=sys.stderr)


def run_review(
    args: argparse.Namespace,
    paths: Paths,
    *,
    fzf: FzfClient | None = None,
    github_factory: Callable[[str], GitHubClient] = GitHubClient,
    linear_factory: Callable[[str], LinearClient] = LinearClient.from_environment,
    input_fn: Callable[[str], str] = input,
    require_tty: bool = True,
) -> int:
    if require_tty and (not sys.stdin.isatty() or not sys.stdout.isatty()):
        raise IngestionError("review requires an interactive terminal")
    since = getattr(args, "since", None)
    until = getattr(args, "until", None)
    if since and until and since > until:
        raise IngestionError("--since must be on or before --until")
    with advisory_lock(paths.lock):
        config = load_config(paths.config)
        if getattr(args, "local", False):
            return run_local_review(args, paths, config, fzf=fzf, input_fn=input_fn)
        destination = destination_from_args(args, config.destination)
        state = StateStore(paths.state)
        snapshot = state.snapshot()
        client: IssueClient
        if destination.kind == "github":
            client = github_factory(destination.target)
        else:
            client = linear_factory(destination.target)
        # A complete duplicate scan is mandatory before any private content is
        # displayed for staging. Failure stops before fzf.
        timings = getattr(args, "timings", False)
        with review_stage("remote-reconciliation", timings):
            existing = client.existing_issues()
        with review_stage("message-discovery", timings):
            messages, stats = MessagesDatabase(paths.messages_db).messages(
                config.chat_ids, config.initial_review_start
            )
        with review_stage("candidate-preparation", timings):
            occurrences = occurrence_candidates(messages)
            # Filter occurrences before URL consolidation so out-of-range notes
            # and source markers never enter the selected batch.
            occurrences = [
                item for item in occurrences
                if (since is None or item.sent_at.astimezone().date() >= since)
                and (until is None or item.sent_at.astimezone().date() <= until)
            ]
            candidates, unavailable = prepare_candidates(occurrences, snapshot, existing)
        print_discovery(stats, len(candidates))
        if since or until:
            print(
                f"Date range (local, inclusive): {since or 'configured start'} "
                f"through {until or 'latest'}; configured discovery start still applies."
            )
        if unavailable:
            qualifier = " or outside the date range" if since or until else ""
            print(f"Unavailable{qualifier} approved occurrences: {unavailable}.")
        source_matches = [item for item in candidates if item.existing_source_issue]
        if source_matches:
            print(
                f"Already captured by exact source marker: {len(source_matches)} "
                "candidate(s); recreation is disabled."
            )
        reviewable = [item for item in candidates if item.creatable]
        if not reviewable:
            print("No reviewable candidates remain.")
            return 0
        selection = review_picker(
            reviewable, fzf or FzfClient(),
            create_all=getattr(args, "create_all", False),
        )
        had_staged_actions = bool(selection.creates or selection.dismissals)
        if not had_staged_actions:
            print(
                f"No changes staged; {selection.pending_count} candidate(s) "
                "remain Pending."
            )
            return 0
        confirmed = finalize_selection(
            selection,
            input_fn=input_fn,
            dry_run=args.dry_run,
        )
        if not confirmed:
            print("Review canceled; no state or destination changes were made.")
            return 0
        if args.dry_run:
            print(
                "Dry run complete; confirmation was simulated and no state or "
                "destination changes were made."
            )
            return 0
        for candidate in selection.dismissals:
            state.dismiss(candidate)
        actionable = [
            item
            for item in selection.creates
            if not item.existing_url_issue
            or item.candidate_id in selection.url_overrides
        ]
        print(
            f"\nApplying batch: {len(actionable)} create(s), "
            f"{len(selection.dismissals)} dismissal(s)."
        )
        for candidate in actionable:
            state.approve(
                candidate,
                selection.labels[candidate.candidate_id],
                selection.supplemental_labels.get(candidate.candidate_id, ()),
            )
        successes: list[str] = []
        failures: list[str] = []
        for candidate in actionable:
            label = selection.labels[candidate.candidate_id]
            supplemental_labels = selection.supplemental_labels.get(
                candidate.candidate_id, ()
            )
            draft = issue_for(candidate, label, supplemental_labels)
            try:
                issue_url = client.create_issue(draft)
                try:
                    state.capture(candidate, label, issue_url, supplemental_labels)
                except IngestionError:
                    print(
                        "CAPTURED BUT RECEIPT NOT RECORDED: "
                        f"{issue_url}. Stop creating issues; preserve this URL and "
                        "rerun after repairing local state so remote reconciliation "
                        "can prevent recreation.",
                        file=sys.stderr,
                    )
                    raise
            except CaptureError as exc:
                state.failure(
                    candidate,
                    label,
                    exc.safe_detail,
                    supplemental_labels,
                )
                failures.append(exc.detail)
                print(
                    f"NOT CAPTURED [{candidate.candidate_id[:10]}]: {exc.detail}",
                    file=sys.stderr,
                )
                continue
            successes.append(issue_url)
            print(f"Captured: {issue_url}")
        print(
            f"Done: applied {len(selection.dismissals)} dismissal(s); created "
            f"{len(successes)} issue(s); retained {len(failures)} approved failure(s)."
        )
        return 1 if failures else 0


def local_source_receipts(candidate: Candidate) -> list[dict]:
    return [dict(source_key="messages:" + occurrence, occurrence_hash=occurrence,
                 source_hash=source, candidate_hash=candidate.candidate_hash,
                 source_marker=marker)
            for occurrence, source, marker in zip(candidate.occurrence_hashes,
                candidate.source_hashes, candidate.source_markers, strict=True)]


def run_local_review(args, paths, config, *, fzf=None, input_fn=input):
    """Called under the existing importer lock; no remote client or legacy write."""
    import inbox
    store = inbox.Inbox(inbox.default_path())
    try:
        records = store.receipts()
        snapshot = StateSnapshot({r["occurrence_hash"]: DecisionRecord(
            r["occurrence_hash"], r["candidate_hash"] or "", r["source_hash"] or "",
            Decision(r["decision"]), "inbox", (), r["legacy_url"], None)
            for r in records if r["occurrence_hash"]})
        existing = ExistingIssues(
            {r["source_marker"]: r["item_id"] or r["legacy_url"] or "legacy receipt"
             for r in records if r["source_marker"] and r["decision"] == "captured"},
            {url: item["id"] for item in store.list_items(state="all") for url in item["urls"]})
        messages, stats = MessagesDatabase(paths.messages_db).messages(
            config.chat_ids, config.initial_review_start)
        since, until = getattr(args, "since", None), getattr(args, "until", None)
        occurrences = [c for c in occurrence_candidates(messages)
                       if (since is None or c.sent_at.astimezone().date() >= since)
                       and (until is None or c.sent_at.astimezone().date() <= until)]
        candidates, unavailable = prepare_candidates(occurrences, snapshot, existing)
        print("Local inbox review; duplicate reconciliation uses local receipts.")
        print_discovery(stats, len(candidates))
        if unavailable:
            print(f"Unresolved approved occurrences unavailable: {unavailable}.")
        reviewable = [c for c in candidates if c.creatable]
        if not reviewable:
            print("No reviewable candidates remain.")
            return 0
        selection = review_picker(reviewable, fzf or FzfClient(),
                                  create_all=getattr(args, "create_all", False))
        if not selection.creates and not selection.dismissals:
            print("No changes staged.")
            return 0
        if not finalize_selection(selection, input_fn=input_fn, dry_run=args.dry_run, local=True):
            print("Review canceled; no inbox changes made.")
            return 0
        if args.dry_run:
            print("Dry run complete; no inbox changes made.")
            return 0
        captures = []
        for c in selection.creates:
            if c.existing_url_issue and c.candidate_id not in selection.url_overrides:
                continue
            labels = selection.supplemental_labels.get(c.candidate_id, ())
            draft = issue_for(c, selection.labels[c.candidate_id], labels)
            captures.append(dict(title=draft.title, notes=c.text,
                urls=[c.url] if c.url else [u for u, _, _ in extract_urls(c.text)],
                workflow=selection.labels[c.candidate_id], labels=list(labels),
                source_date=iso_z(c.sent_at), sources=local_source_receipts(c)))
        dismissed = [r for c in selection.dismissals for r in local_source_receipts(c)]
        saved = store.capture_batch(captures, dismissed)
        for item in saved:
            print(f"Captured locally: {item['id']}")
        print(f"Saved: {len(saved)} item receipt(s), {len(dismissed)} dismissal receipt(s).")
        return 0
    except inbox.InboxError as exc:
        raise IngestionError(f"NOT CAPTURED: local batch was not saved: {exc}") from exc


def _doctor_line(name: str, passed: bool, detail: str) -> tuple[str, bool, str]:
    return name, passed, detail


def run_doctor(
    args: argparse.Namespace,
    paths: Paths,
    *,
    github_factory: Callable[[str], GitHubClient] = GitHubClient,
    linear_factory: Callable[[str], LinearClient] = LinearClient.from_environment,
) -> int:
    checks: list[tuple[str, bool, str]] = [
        _doctor_line("python", sys.version_info >= (3, 11), sys.version.split()[0]),
        _doctor_line("fzf", shutil.which("fzf") is not None, "required local picker"),
    ]
    try:
        MessagesDatabase(paths.messages_db).probe()
        checks.append(_doctor_line("Messages DB", True, "read-only access and schema"))
    except IngestionError as exc:
        checks.append(_doctor_line("Messages DB", False, str(exc)))

    destination = destination_from_args(args)
    if paths.config.exists():
        try:
            config = load_config(paths.config)
            destination = destination_from_args(args, config.destination)
            permissions = _safe_permissions(paths.config)
            checks.append(
                _doctor_line(
                    "config",
                    permissions,
                    str(paths.config) if permissions else "must have mode 0600",
                )
            )
        except IngestionError as exc:
            checks.append(_doctor_line("config", False, str(exc)))
    else:
        checks.append(_doctor_line("config", True, "not created yet; run setup"))

    if paths.state.exists():
        try:
            StateStore(paths.state).snapshot()
            permissions = _safe_permissions(paths.state)
            checks.append(
                _doctor_line(
                    "state",
                    permissions,
                    str(paths.state) if permissions else "must have mode 0600",
                )
            )
        except IngestionError as exc:
            checks.append(_doctor_line("state", False, str(exc)))
    else:
        checks.append(_doctor_line("state", True, "not created yet"))

    if destination.kind == "github":
        gh_available = shutil.which("gh") is not None
        checks.append(_doctor_line("gh", gh_available, "GitHub CLI"))
        if not gh_available:
            checks.append(
                _doctor_line("todo destination", False, "gh is unavailable")
            )
        else:
            try:
                github_factory(destination.target).preflight()
                checks.append(
                    _doctor_line("todo destination", True, destination.description)
                )
            except IngestionError as exc:
                checks.append(_doctor_line("todo destination", False, str(exc)))
    else:
        try:
            linear_factory(destination.target).preflight()
            checks.append(
                _doctor_line("todo destination", True, destination.description)
            )
        except IngestionError as exc:
            checks.append(_doctor_line("todo destination", False, str(exc)))
    for name, passed, detail in checks:
        print(f"{'OK' if passed else 'FAIL':4}  {name}: {detail}")
    return 0 if all(passed for _, passed, _ in checks) else 1


def review_date(value: str) -> dt.date:
    try:
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", value):
            raise ValueError
        return dt.date.fromisoformat(value)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("use a valid date in YYYY-MM-DD format") from exc


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="imessage-todo",
        description="Review selected Messages locally before saving approved tasks.",
        epilog="Local inbox commands: add, capture, list, backup, restore, export, migrate, app, app-setup, app-config, app-login, cutover, recovery-release. Run imessage-todo COMMAND --help for details.",
    )
    subparsers = parser.add_subparsers(dest="command", required=True)
    setup = subparsers.add_parser(
        "setup", help="choose exact source conversations with fzf"
    )
    setup_destination = setup.add_mutually_exclusive_group()
    setup_destination.add_argument(
        "--repo", default=None, help=f"GitHub destination (default: {DEFAULT_REPOSITORY})"
    )
    setup_destination.add_argument(
        "--linear-team", default=None, help="Linear destination team UUID"
    )
    review = subparsers.add_parser(
        "review", help="stage Create, Dismiss, or Pending decisions locally"
    )
    review_destination = review.add_mutually_exclusive_group()
    review_destination.add_argument("--local", action="store_true", help="save confirmed content atomically to the local SQLite inbox")
    review_destination.add_argument(
        "--repo", default=None, help="override the configured GitHub repository"
    )
    review_destination.add_argument(
        "--linear-team", default=None, help="override with a Linear team UUID"
    )
    review.add_argument(
        "--since", type=review_date, metavar="YYYY-MM-DD",
        help="include messages on or after this local date (within configured discovery window)",
    )
    review.add_argument(
        "--until", type=review_date, metavar="YYYY-MM-DD",
        help="include messages through this local date, inclusive",
    )
    review.add_argument(
        "--create-all", action="store_true",
        help="stage all matching fresh items for Create; skip exact URL duplicates; still review and confirm",
    )
    review.add_argument(
        "--dry-run",
        action="store_true",
        help="run discovery and review without state or destination writes",
    )
    review.add_argument(
        "--timings", action="store_true",
        help="print aggregate pre-picker stage durations to stderr",
    )
    doctor = subparsers.add_parser(
        "doctor", help="check local requirements without changing Messages or state"
    )
    doctor_destination = doctor.add_mutually_exclusive_group()
    doctor_destination.add_argument("--repo", default=None)
    doctor_destination.add_argument("--linear-team", default=None)
    return parser


def run_preview_helper(
    manifest: Path,
    candidate_id: str,
    *,
    preview_client: LinkPreviewClient | None = None,
) -> int:
    try:
        if not _safe_permissions(manifest):
            raise ValueError("unsafe preview manifest permissions")
        payload = json.loads(manifest.read_text(encoding="utf-8"))
        candidate_urls = payload.get("candidate_urls")
        external_ids = payload.get("external_ids")
        if (
            payload.get("version") != 1
            or not isinstance(candidate_urls, dict)
            or not isinstance(external_ids, list)
        ):
            raise ValueError("invalid preview manifest")
        value = candidate_urls.get(candidate_id)
        if not isinstance(value, str):
            if candidate_id in external_ids:
                print("External preview disabled for this host.\n\nURL and local note only.")
            else:
                print("No link on this item.")
            return 0
    except (OSError, UnicodeError, json.JSONDecodeError, ValueError, AttributeError):
        print("Link preview unavailable.")
        return 0
    print((preview_client or LinkPreviewClient()).render(value))
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    effective_argv = list(sys.argv[1:] if argv is None else argv)
    if effective_argv[:1] and effective_argv[0] in {"add", "capture", "cutover", "recovery-release", "list", "backup", "restore", "export", "app", "app-setup", "app-config", "app-login", "migrate"}:
        import inbox_cli
        return inbox_cli.main(effective_argv)
    if effective_argv[:1] == ["__preview"]:
        if len(effective_argv) != 3:
            print("Link preview unavailable.")
            return 0
        return run_preview_helper(Path(effective_argv[1]), effective_argv[2])
    if not effective_argv:
        effective_argv = ["review"]
    args = build_parser().parse_args(effective_argv)
    paths = Paths.from_environment()
    try:
        if args.command == "setup":
            return run_setup(args, paths)
        if args.command == "review":
            return run_review(args, paths)
        if args.command == "doctor":
            return run_doctor(args, paths)
    except KeyboardInterrupt:
        print(
            "imessage-todo: stopped; any completed issue receipts were preserved",
            file=sys.stderr,
        )
        return 130
    except IngestionError as exc:
        print(f"imessage-todo: ERROR: {exc}", file=sys.stderr)
        return 2
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
