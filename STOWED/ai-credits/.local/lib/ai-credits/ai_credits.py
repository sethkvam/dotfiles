#!/usr/bin/env python3
"""Machine-local Codex and OpenCode credit estimator.

The ledger stores usage metadata only. It intentionally never stores prompts,
responses, tool output, filenames, source paths, or raw OpenCode message JSON.
"""

from __future__ import annotations

import argparse
import contextlib
import dataclasses
import datetime as dt
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tomllib
from typing import Any, Callable, Iterable, Iterator, Mapping, Sequence


UTC = dt.timezone.utc
SCHEMA_VERSION = 1
JSON_SCHEMA_VERSION = 1
EXPECTED_SOURCES = ("codex-cli", "codex-desktop", "opencode")
NOTIFICATION_THRESHOLDS = (250.0, 100.0, 50.0, 0.0)


class CreditError(RuntimeError):
    """An expected configuration, source, or state error."""


@dataclasses.dataclass(frozen=True)
class Paths:
    state_dir: Path
    rate_card: Path
    codex_home: Path
    opencode_db: Path

    @classmethod
    def from_environment(cls) -> "Paths":
        home = Path.home()
        state_home = Path(os.environ.get("XDG_STATE_HOME", home / ".local/state"))
        config_home = Path(os.environ.get("XDG_CONFIG_HOME", home / ".config"))
        return cls(
            state_dir=Path(
                os.environ.get("AI_CREDITS_STATE_DIR", state_home / "ai-credits")
            ).expanduser(),
            rate_card=Path(
                os.environ.get(
                    "AI_CREDITS_RATE_CARD",
                    config_home / "ai-credits/rates.toml",
                )
            ).expanduser(),
            codex_home=Path(
                os.environ.get("AI_CREDITS_CODEX_HOME", home / ".codex")
            ).expanduser(),
            opencode_db=Path(
                os.environ.get(
                    "AI_CREDITS_OPENCODE_DB",
                    home / ".local/share/opencode/opencode.db",
                )
            ).expanduser(),
        )

    @property
    def database(self) -> Path:
        return self.state_dir / "ledger.sqlite3"

    @property
    def lock_file(self) -> Path:
        return self.state_dir / "ledger.lock"


def utc_now() -> dt.datetime:
    return dt.datetime.now(UTC)


def iso_z(value: dt.datetime) -> str:
    return value.astimezone(UTC).isoformat(timespec="milliseconds").replace(
        "+00:00", "Z"
    )


def parse_timestamp(value: Any) -> dt.datetime:
    if isinstance(value, bool):
        raise ValueError("boolean is not a timestamp")
    if isinstance(value, (int, float)):
        seconds = float(value)
        if abs(seconds) >= 10_000_000_000:
            seconds /= 1000.0
        return dt.datetime.fromtimestamp(seconds, UTC)
    if not isinstance(value, str) or not value.strip():
        raise ValueError("timestamp is empty")
    text = value.strip()
    if text.lower() == "now":
        return utc_now()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    parsed = dt.datetime.fromisoformat(text)
    if parsed.tzinfo is None:
        parsed = parsed.astimezone()
    return parsed.astimezone(UTC)


def integer_or_none(value: Any) -> int | None:
    if isinstance(value, bool) or value is None:
        return None
    try:
        converted = int(value)
    except (TypeError, ValueError):
        return None
    return converted


def float_or_none(value: Any) -> float | None:
    if isinstance(value, bool) or value is None:
        return None
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def canonical_hash(value: Mapping[str, Any]) -> str:
    payload = json.dumps(value, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


@dataclasses.dataclass(frozen=True)
class RateCard:
    version: str
    effective_at: dt.datetime
    allowance_credits: float
    window_hours: int
    monthly_credits: float
    models: Mapping[str, Mapping[str, Any]]

    @classmethod
    def load(cls, path: Path) -> "RateCard":
        try:
            raw = tomllib.loads(path.read_text(encoding="utf-8"))
        except FileNotFoundError as exc:
            raise CreditError("rate card is missing") from exc
        except (OSError, tomllib.TOMLDecodeError) as exc:
            raise CreditError("rate card cannot be parsed") from exc
        return cls.from_mapping(raw)

    @classmethod
    def from_mapping(cls, raw: Mapping[str, Any]) -> "RateCard":
        try:
            version = str(raw["version"]).strip()
            effective = raw["effective_date"]
            allowance = float(raw["allowance_credits"])
            window_hours = int(raw["window_hours"])
            monthly = float(raw["monthly_credits"])
            models = raw["models"]
        except (KeyError, TypeError, ValueError) as exc:
            raise CreditError("rate card is missing required fields") from exc
        if not version or not isinstance(models, Mapping) or not models:
            raise CreditError("rate card version and models must be non-empty")
        if allowance <= 0 or window_hours <= 0 or monthly <= 0:
            raise CreditError("rate card allowances must be positive")
        if isinstance(effective, dt.date):
            effective_at = dt.datetime.combine(effective, dt.time(), UTC)
        else:
            effective_at = parse_timestamp(str(effective))
        normalized: dict[str, Mapping[str, Any]] = {}
        for name, definition in models.items():
            if not isinstance(definition, Mapping):
                raise CreditError(f"model {name!r} must be a table")
            try:
                rates = {
                    "input": float(definition["input"]),
                    "cached_input": float(definition["cached_input"]),
                    "output": float(definition["output"]),
                }
                tiers = {
                    str(tier): float(multiplier)
                    for tier, multiplier in definition["tier_multipliers"].items()
                }
            except (KeyError, TypeError, ValueError, AttributeError) as exc:
                raise CreditError(f"model {name!r} has invalid rates") from exc
            if any(rate < 0 for rate in rates.values()) or any(
                multiplier <= 0 for multiplier in tiers.values()
            ):
                raise CreditError(f"model {name!r} rates must be non-negative")
            normalized[str(name)] = {**rates, "tier_multipliers": tiers}
        return cls(
            version=version,
            effective_at=effective_at,
            allowance_credits=allowance,
            window_hours=window_hours,
            monthly_credits=monthly,
            models=normalized,
        )

    @classmethod
    def from_snapshot(cls, raw: Mapping[str, Any]) -> "RateCard":
        mapped = dict(raw)
        mapped["effective_date"] = mapped.pop("effective_at")
        return cls.from_mapping(mapped)

    def snapshot(self) -> dict[str, Any]:
        return {
            "version": self.version,
            "effective_at": iso_z(self.effective_at),
            "allowance_credits": self.allowance_credits,
            "window_hours": self.window_hours,
            "monthly_credits": self.monthly_credits,
            "models": self.models,
        }


@contextlib.contextmanager
def state_lock(paths: Paths) -> Iterator[None]:
    paths.state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    with paths.lock_file.open("a+", encoding="utf-8") as handle:
        try:
            os.chmod(paths.lock_file, 0o600)
        except OSError:
            pass
        fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


@dataclasses.dataclass(frozen=True)
class UsageEvent:
    source: str
    event_id: str
    occurred_at: dt.datetime
    model: str | None
    service_tier: str | None
    input_tokens: int | None
    cached_input_tokens: int | None
    output_tokens: int | None
    reasoning_output_tokens: int | None
    cache_write_input_tokens: int | None
    native_complete: bool = True


class Ledger:
    def __init__(self, path: Path) -> None:
        self.connection = sqlite3.connect(path, timeout=10)
        try:
            os.chmod(path, 0o600)
        except OSError:
            pass
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA journal_mode=WAL")
        self.connection.execute("PRAGMA foreign_keys=ON")
        self.connection.execute("PRAGMA busy_timeout=10000")
        self._initialize()

    def close(self) -> None:
        self.connection.close()

    def _initialize(self) -> None:
        current = int(self.connection.execute("PRAGMA user_version").fetchone()[0])
        if current not in (0, SCHEMA_VERSION):
            raise CreditError(f"unsupported ledger schema version {current}")
        self.connection.executescript(
            """
            CREATE TABLE IF NOT EXISTS meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS rate_cards (
                version TEXT PRIMARY KEY,
                effective_at TEXT NOT NULL,
                card_hash TEXT NOT NULL,
                card_json TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS usage_events (
                source TEXT NOT NULL,
                event_id TEXT NOT NULL,
                occurred_at TEXT NOT NULL,
                model TEXT,
                service_tier TEXT,
                input_tokens INTEGER,
                cached_input_tokens INTEGER,
                output_tokens INTEGER,
                reasoning_output_tokens INTEGER,
                cache_write_input_tokens INTEGER,
                native_complete INTEGER NOT NULL,
                credits REAL,
                pricing_status TEXT NOT NULL DEFAULT 'pending',
                pricing_reason TEXT,
                rate_card_version TEXT,
                calibration_factor REAL NOT NULL DEFAULT 1.0,
                PRIMARY KEY (source, event_id)
            );
            CREATE INDEX IF NOT EXISTS usage_events_occurred_at
                ON usage_events (occurred_at);

            CREATE TABLE IF NOT EXISTS source_files (
                file_key TEXT PRIMARY KEY,
                byte_offset INTEGER NOT NULL,
                line_number INTEGER NOT NULL,
                session_id TEXT,
                source TEXT,
                current_model TEXT,
                current_tier TEXT,
                last_checked_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS source_health (
                source TEXT PRIMARY KEY,
                state TEXT NOT NULL,
                detail TEXT NOT NULL,
                checked_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS source_verification (
                source TEXT PRIMARY KEY,
                verified_at TEXT,
                default_tier TEXT,
                cache_mode TEXT
            );

            CREATE TABLE IF NOT EXISTS calibrations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                recorded_at TEXT NOT NULL,
                window_start TEXT NOT NULL,
                estimated_credits REAL NOT NULL,
                known_credits REAL NOT NULL,
                suggested_factor REAL NOT NULL,
                status TEXT NOT NULL,
                accepted_at TEXT
            );

            CREATE TABLE IF NOT EXISTS calibration_factors (
                effective_at TEXT PRIMARY KEY,
                factor REAL NOT NULL,
                calibration_id INTEGER NOT NULL,
                FOREIGN KEY (calibration_id) REFERENCES calibrations(id)
            );

            CREATE TABLE IF NOT EXISTS notification_state (
                window_start TEXT PRIMARY KEY,
                last_remaining REAL NOT NULL,
                sent_thresholds TEXT NOT NULL
            );
            """
        )
        self.connection.execute(f"PRAGMA user_version={SCHEMA_VERSION}")
        for source in EXPECTED_SOURCES:
            self.connection.execute(
                "INSERT OR IGNORE INTO source_verification(source) VALUES (?)",
                (source,),
            )
        self.connection.commit()

    def get_meta(self, key: str) -> str | None:
        row = self.connection.execute(
            "SELECT value FROM meta WHERE key = ?", (key,)
        ).fetchone()
        return None if row is None else str(row["value"])

    def set_meta(self, key: str, value: str) -> None:
        self.connection.execute(
            """
            INSERT INTO meta(key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
            """,
            (key, value),
        )

    def import_rate_card(self, card: RateCard) -> None:
        snapshot = card.snapshot()
        card_hash = canonical_hash(snapshot)
        existing = self.connection.execute(
            "SELECT card_hash FROM rate_cards WHERE version = ?", (card.version,)
        ).fetchone()
        if existing is not None and existing["card_hash"] != card_hash:
            raise CreditError(
                "rate card content changed without a new version; choose a new version"
            )
        self.connection.execute(
            """
            INSERT OR IGNORE INTO rate_cards(
                version, effective_at, card_hash, card_json
            ) VALUES (?, ?, ?, ?)
            """,
            (
                card.version,
                iso_z(card.effective_at),
                card_hash,
                json.dumps(snapshot, sort_keys=True, separators=(",", ":")),
            ),
        )

    def upsert_event(self, event: UsageEvent) -> None:
        self.connection.execute(
            """
            INSERT INTO usage_events(
                source, event_id, occurred_at, model, service_tier,
                input_tokens, cached_input_tokens, output_tokens,
                reasoning_output_tokens, cache_write_input_tokens,
                native_complete, credits, pricing_status, pricing_reason,
                rate_card_version, calibration_factor
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending', NULL, NULL, 1.0)
            ON CONFLICT(source, event_id) DO UPDATE SET
                occurred_at = excluded.occurred_at,
                model = excluded.model,
                service_tier = excluded.service_tier,
                input_tokens = excluded.input_tokens,
                cached_input_tokens = excluded.cached_input_tokens,
                output_tokens = excluded.output_tokens,
                reasoning_output_tokens = excluded.reasoning_output_tokens,
                cache_write_input_tokens = excluded.cache_write_input_tokens,
                native_complete = excluded.native_complete,
                credits = NULL,
                pricing_status = 'pending',
                pricing_reason = NULL,
                rate_card_version = NULL,
                calibration_factor = 1.0
            """,
            (
                event.source,
                event.event_id,
                iso_z(event.occurred_at),
                event.model,
                event.service_tier,
                event.input_tokens,
                event.cached_input_tokens,
                event.output_tokens,
                event.reasoning_output_tokens,
                event.cache_write_input_tokens,
                int(event.native_complete),
            ),
        )

    def set_health(self, source: str, state: str, detail: str) -> None:
        self.connection.execute(
            """
            INSERT INTO source_health(source, state, detail, checked_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(source) DO UPDATE SET
                state = excluded.state,
                detail = excluded.detail,
                checked_at = excluded.checked_at
            """,
            (source, state, detail, iso_z(utc_now())),
        )

    def verification(self, source: str) -> sqlite3.Row:
        row = self.connection.execute(
            "SELECT * FROM source_verification WHERE source = ?", (source,)
        ).fetchone()
        if row is None:
            raise CreditError(f"unknown source {source!r}")
        return row

    def verify_source(
        self,
        source: str,
        *,
        default_tier: str | None,
        cache_mode: str | None,
    ) -> None:
        if source not in EXPECTED_SOURCES:
            raise CreditError(f"unknown source {source!r}")
        event_count = int(
            self.connection.execute(
                "SELECT COUNT(*) FROM usage_events WHERE source = ?", (source,)
            ).fetchone()[0]
        )
        if event_count == 0:
            raise CreditError(f"cannot verify {source}: no usage events were observed")
        if source == "opencode" and cache_mode not in ("included", "separate"):
            raise CreditError(
                "OpenCode verification requires --cache-mode included or separate"
            )
        self.connection.execute(
            """
            UPDATE source_verification
            SET verified_at = ?,
                default_tier = COALESCE(?, default_tier),
                cache_mode = COALESCE(?, cache_mode)
            WHERE source = ?
            """,
            (iso_z(utc_now()), default_tier, cache_mode, source),
        )

    def refresh_pricing(self) -> None:
        card_rows = self.connection.execute(
            "SELECT effective_at, card_json FROM rate_cards ORDER BY effective_at"
        ).fetchall()
        cards = [
            (
                parse_timestamp(row["effective_at"]),
                RateCard.from_snapshot(json.loads(row["card_json"])),
            )
            for row in card_rows
        ]
        verifications = {
            row["source"]: row
            for row in self.connection.execute("SELECT * FROM source_verification")
        }
        factors = [
            (parse_timestamp(row["effective_at"]), float(row["factor"]))
            for row in self.connection.execute(
                "SELECT effective_at, factor FROM calibration_factors ORDER BY effective_at"
            )
        ]
        for row in self.connection.execute("SELECT * FROM usage_events").fetchall():
            occurred = parse_timestamp(row["occurred_at"])
            status = "priced"
            reason: str | None = None
            credits: float | None = None
            version: str | None = None
            factor = 1.0

            counters = (
                row["input_tokens"],
                row["cached_input_tokens"],
                row["output_tokens"],
                row["reasoning_output_tokens"],
                row["cache_write_input_tokens"],
            )
            if not bool(row["native_complete"]):
                status, reason = "unpriced", "native_event_incomplete"
            elif any(counter is None or int(counter) < 0 for counter in counters):
                status, reason = "unpriced", "invalid_counters"
            elif int(row["cache_write_input_tokens"]) != 0:
                status, reason = "unpriced", "unsupported_cache_write"
            elif int(row["reasoning_output_tokens"]) > int(row["output_tokens"]):
                status, reason = "unpriced", "reasoning_exceeds_output"

            verification = verifications.get(row["source"])
            cache_mode = "included"
            if row["source"] == "opencode":
                if verification is None or verification["verified_at"] is None:
                    status, reason = "unpriced", "source_unverified"
                cache_mode = None if verification is None else verification["cache_mode"]
                if status == "priced" and cache_mode not in ("included", "separate"):
                    status, reason = "unpriced", "cache_semantics_unknown"

            tier = row["service_tier"]
            if not tier and verification is not None:
                tier = verification["default_tier"]
            if status == "priced" and not row["model"]:
                status, reason = "unpriced", "model_unknown"
            if status == "priced" and not tier:
                status, reason = "unpriced", "service_tier_unknown"

            card: RateCard | None = None
            if status == "priced":
                for effective, candidate in cards:
                    if effective <= occurred:
                        card = candidate
                    else:
                        break
                if card is None:
                    status, reason = "unpriced", "rate_card_not_effective"

            if status == "priced" and card is not None:
                definition = card.models.get(str(row["model"]))
                if definition is None:
                    status, reason = "unpriced", "model_not_in_rate_card"
                else:
                    multipliers = definition["tier_multipliers"]
                    if tier not in multipliers:
                        status, reason = "unpriced", "tier_not_in_rate_card"

            if status == "priced" and card is not None:
                input_tokens = int(row["input_tokens"])
                cached_tokens = int(row["cached_input_tokens"])
                if cache_mode == "included":
                    if cached_tokens > input_tokens:
                        status, reason = "unpriced", "cached_input_exceeds_input"
                        uncached_tokens = 0
                    else:
                        uncached_tokens = input_tokens - cached_tokens
                else:
                    uncached_tokens = input_tokens
                if status == "priced":
                    definition = card.models[str(row["model"])]
                    multiplier = float(definition["tier_multipliers"][tier])
                    base = (
                        uncached_tokens * float(definition["input"])
                        + cached_tokens * float(definition["cached_input"])
                        + int(row["output_tokens"]) * float(definition["output"])
                    ) / 1_000_000.0
                    for effective, candidate_factor in factors:
                        if effective <= occurred:
                            factor = candidate_factor
                        else:
                            break
                    credits = round(base * multiplier * factor, 6)
                    version = card.version

            self.connection.execute(
                """
                UPDATE usage_events
                SET credits = ?, pricing_status = ?, pricing_reason = ?,
                    rate_card_version = ?, calibration_factor = ?
                WHERE source = ? AND event_id = ?
                """,
                (
                    credits,
                    status,
                    reason,
                    version,
                    factor,
                    row["source"],
                    row["event_id"],
                ),
            )

    def rebuild_usage(self) -> None:
        self.connection.execute("DELETE FROM usage_events")
        self.connection.execute("DELETE FROM source_files")
        self.connection.execute("DELETE FROM source_health")
        self.connection.execute("DELETE FROM meta WHERE key = 'opencode.cursor_ms'")
        self.connection.execute("DELETE FROM meta WHERE key LIKE 'codex.cumulative.%'")


def codex_surface(originator: Any) -> str:
    text = "" if originator is None else str(originator).lower()
    return "codex-desktop" if "desktop" in text else "codex-cli"


def file_key(path: Path) -> str:
    return hashlib.sha256(str(path.resolve()).encode("utf-8")).hexdigest()


def cumulative_usage_valid(info: Mapping[str, Any]) -> bool:
    total = info.get("total_token_usage")
    if not isinstance(total, Mapping):
        return True
    input_tokens = integer_or_none(total.get("input_tokens"))
    output_tokens = integer_or_none(total.get("output_tokens"))
    total_tokens = integer_or_none(total.get("total_tokens"))
    cached = integer_or_none(total.get("cached_input_tokens"))
    reasoning = integer_or_none(total.get("reasoning_output_tokens"))
    if None in (input_tokens, output_tokens, total_tokens, cached, reasoning):
        return False
    return bool(
        total_tokens == input_tokens + output_tokens
        and cached <= input_tokens
        and reasoning <= output_tokens
    )


def collect_codex(ledger: Ledger, codex_home: Path) -> None:
    roots = (codex_home / "sessions", codex_home / "archived_sessions")
    files: list[Path] = []
    for root in roots:
        if root.is_dir():
            try:
                files.extend(root.rglob("*.jsonl"))
            except OSError:
                ledger.set_health("codex", "error", "source_enumeration_failed")
                return
    files = sorted(set(files), key=lambda item: str(item))
    if not files:
        ledger.set_health("codex", "no-sample", "no_session_logs")
        return

    previous_health = ledger.connection.execute(
        "SELECT state, detail FROM source_health WHERE source = 'codex'"
    ).fetchone()
    warnings: set[str] = set()
    observed = 0
    for path in files:
        key = file_key(path)
        cumulative_key = f"codex.cumulative.{key}"
        previous_total = ledger.get_meta(cumulative_key)
        state = ledger.connection.execute(
            "SELECT * FROM source_files WHERE file_key = ?", (key,)
        ).fetchone()
        offset = 0 if state is None else int(state["byte_offset"])
        line_number = 0 if state is None else int(state["line_number"])
        session_id = None if state is None else state["session_id"]
        source = "codex-cli" if state is None or not state["source"] else state["source"]
        current_model = None if state is None else state["current_model"]
        current_tier = None if state is None else state["current_tier"]
        try:
            if path.stat().st_size < offset:
                offset = 0
                line_number = 0
                session_id = None
                source = "codex-cli"
                current_model = None
                current_tier = None
                previous_total = None
                warnings.add("source_file_rewritten")
            with path.open("rb") as handle:
                handle.seek(offset)
                while True:
                    line_start = handle.tell()
                    raw_line = handle.readline()
                    if not raw_line:
                        break
                    if not raw_line.endswith(b"\n"):
                        handle.seek(line_start)
                        break
                    offset = handle.tell()
                    line_number += 1
                    try:
                        record = json.loads(raw_line.decode("utf-8"))
                    except (UnicodeDecodeError, json.JSONDecodeError):
                        warnings.add("malformed_jsonl")
                        continue
                    if not isinstance(record, Mapping):
                        warnings.add("unexpected_record")
                        continue
                    record_type = record.get("type")
                    payload = record.get("payload")
                    if not isinstance(payload, Mapping):
                        continue
                    if record_type == "session_meta":
                        session_id = str(
                            payload.get("session_id") or payload.get("id") or key
                        )
                        source = codex_surface(payload.get("originator"))
                    elif record_type == "turn_context":
                        if payload.get("model"):
                            current_model = str(payload["model"])
                        if payload.get("service_tier"):
                            current_tier = str(payload["service_tier"])
                    elif record_type == "event_msg":
                        event_type = payload.get("type")
                        if event_type == "thread_settings_applied":
                            settings = payload.get("thread_settings")
                            if isinstance(settings, Mapping):
                                if settings.get("model"):
                                    current_model = str(settings["model"])
                                if settings.get("service_tier"):
                                    current_tier = str(settings["service_tier"])
                        elif event_type == "token_count":
                            info = payload.get("info")
                            if not isinstance(info, Mapping):
                                continue
                            usage = info.get("last_token_usage")
                            if not isinstance(usage, Mapping):
                                continue
                            try:
                                occurred_at = parse_timestamp(record.get("timestamp"))
                            except (TypeError, ValueError, OverflowError):
                                warnings.add("event_timestamp_invalid")
                                continue
                            total = info.get("total_token_usage")
                            fingerprint = None
                            if isinstance(total, Mapping) and cumulative_usage_valid(info):
                                # Persist only numeric metadata, alongside the file cursor.
                                fingerprint = json.dumps([integer_or_none(total.get(name)) for name in (
                                    "input_tokens", "cached_input_tokens", "output_tokens",
                                    "reasoning_output_tokens", "total_tokens",
                                )])
                            if fingerprint is not None and fingerprint == previous_total:
                                continue
                            previous_total = fingerprint
                            stable_session = str(session_id or key)
                            ledger.upsert_event(
                                UsageEvent(
                                    source=source,
                                    event_id=f"{stable_session}:{line_number}",
                                    occurred_at=occurred_at,
                                    model=current_model,
                                    service_tier=current_tier,
                                    input_tokens=integer_or_none(
                                        usage.get("input_tokens")
                                    ),
                                    cached_input_tokens=integer_or_none(
                                        usage.get("cached_input_tokens")
                                    ),
                                    output_tokens=integer_or_none(
                                        usage.get("output_tokens")
                                    ),
                                    reasoning_output_tokens=integer_or_none(
                                        usage.get("reasoning_output_tokens")
                                    ),
                                    cache_write_input_tokens=integer_or_none(
                                        usage.get("cache_write_input_tokens", 0)
                                    ),
                                )
                            )
                            observed += 1
                            if not cumulative_usage_valid(info):
                                warnings.add("cumulative_totals_invalid")
        except OSError:
            warnings.add("source_file_unreadable")
        ledger.set_meta(cumulative_key, previous_total or "")
        ledger.connection.execute(
            """
            INSERT INTO source_files(
                file_key, byte_offset, line_number, session_id, source,
                current_model, current_tier, last_checked_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(file_key) DO UPDATE SET
                byte_offset = excluded.byte_offset,
                line_number = excluded.line_number,
                session_id = excluded.session_id,
                source = excluded.source,
                current_model = excluded.current_model,
                current_tier = excluded.current_tier,
                last_checked_at = excluded.last_checked_at
            """,
            (
                key,
                offset,
                line_number,
                session_id,
                source,
                current_model,
                current_tier,
                iso_z(utc_now()),
            ),
        )
    if warnings and previous_health is not None and previous_health["state"] == "warning":
        warnings.update(str(previous_health["detail"]).split(","))
    if warnings:
        ledger.set_health("codex", "warning", ",".join(sorted(warnings)))
    elif previous_health is not None and previous_health["state"] == "warning":
        ledger.set_health("codex", "warning", str(previous_health["detail"]))
    elif observed or int(
        ledger.connection.execute(
            "SELECT COUNT(*) FROM usage_events WHERE source LIKE 'codex-%'"
        ).fetchone()[0]
    ):
        ledger.set_health("codex", "observed", "metadata_events_available")
    else:
        ledger.set_health("codex", "no-sample", "no_token_events")


def _table_columns(connection: sqlite3.Connection, table: str) -> set[str]:
    return {
        str(row[1])
        for row in connection.execute(f'PRAGMA table_info("{table}")').fetchall()
    }


def _opencode_table(connection: sqlite3.Connection) -> str | None:
    tables = {
        str(row[0])
        for row in connection.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table'"
        )
    }
    required = {"id", "session_id", "time_created", "time_updated", "data"}
    supported: list[tuple[str, int]] = []
    for candidate in ("message", "session_message"):
        if candidate in tables and required.issubset(_table_columns(connection, candidate)):
            count = int(connection.execute(f'SELECT COUNT(*) FROM "{candidate}"').fetchone()[0])
            supported.append((candidate, count))
    if not supported:
        return None
    populated = [item for item in supported if item[1] > 0]
    if populated:
        return max(populated, key=lambda item: item[1])[0]
    return supported[0][0]


def collect_opencode(ledger: Ledger, database: Path) -> None:
    if not database.is_file():
        ledger.set_health("opencode", "no-sample", "database_missing")
        return
    try:
        source = sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True, timeout=5)
        source.row_factory = sqlite3.Row
        source.execute("PRAGMA busy_timeout=5000")
    except sqlite3.Error:
        ledger.set_health("opencode", "error", "database_unreadable")
        return
    warnings: set[str] = set()
    try:
        table = _opencode_table(source)
        if table is None:
            ledger.set_health("opencode", "schema-drift", "message_schema_unsupported")
            return
        cursor = integer_or_none(ledger.get_meta("opencode.cursor_ms")) or 0
        query = f"""
            SELECT
                id,
                session_id,
                time_created,
                time_updated,
                json_extract(data, '$.role') AS role,
                COALESCE(
                    json_extract(data, '$.providerID'),
                    json_extract(data, '$.providerId')
                ) AS provider_id,
                COALESCE(
                    json_extract(data, '$.modelID'),
                    json_extract(data, '$.modelId')
                ) AS model_id,
                json_extract(data, '$.tokens.input') AS tokens_input,
                json_extract(data, '$.tokens.output') AS tokens_output,
                json_extract(data, '$.tokens.reasoning') AS tokens_reasoning,
                json_extract(data, '$.tokens.cache.read') AS tokens_cache_read,
                json_extract(data, '$.tokens.cache.write') AS tokens_cache_write,
                COALESCE(
                    json_extract(data, '$.serviceTier'),
                    json_extract(data, '$.service_tier'),
                    json_extract(data, '$.providerMetadata.openai.serviceTier')
                ) AS service_tier,
                json_extract(data, '$.time.completed') AS time_completed,
                json_extract(data, '$.finish') AS finish
            FROM "{table}"
            WHERE time_updated >= ?
              AND json_extract(data, '$.role') = 'assistant'
            ORDER BY time_updated, id
        """
        rows = source.execute(query, (cursor,)).fetchall()
        maximum_cursor = cursor
        observed = 0
        for row in rows:
            updated = integer_or_none(row["time_updated"])
            if updated is not None:
                maximum_cursor = max(maximum_cursor, updated)
            provider = row["provider_id"]
            if provider is None or not str(provider).strip():
                warnings.add("provider_missing")
                continue
            if str(provider).lower() not in ("openai", "openai-codex"):
                continue
            try:
                occurred_at = parse_timestamp(
                    row["time_completed"]
                    if row["time_completed"] is not None
                    else row["time_created"]
                )
            except (TypeError, ValueError, OverflowError):
                warnings.add("event_timestamp_invalid")
                continue
            ledger.upsert_event(
                UsageEvent(
                    source="opencode",
                    event_id=str(row["id"]),
                    occurred_at=occurred_at,
                    model=None if row["model_id"] is None else str(row["model_id"]),
                    service_tier=(
                        None
                        if row["service_tier"] is None
                        else str(row["service_tier"])
                    ),
                    input_tokens=integer_or_none(row["tokens_input"]),
                    cached_input_tokens=integer_or_none(row["tokens_cache_read"] or 0),
                    output_tokens=integer_or_none(row["tokens_output"]),
                    reasoning_output_tokens=integer_or_none(
                        row["tokens_reasoning"] or 0
                    ),
                    cache_write_input_tokens=integer_or_none(
                        row["tokens_cache_write"] or 0
                    ),
                    native_complete=bool(row["time_completed"] or row["finish"]),
                )
            )
            observed += 1
        ledger.set_meta("opencode.cursor_ms", str(maximum_cursor))
        if warnings:
            ledger.set_health("opencode", "warning", ",".join(sorted(warnings)))
        elif observed or int(
            ledger.connection.execute(
                "SELECT COUNT(*) FROM usage_events WHERE source = 'opencode'"
            ).fetchone()[0]
        ):
            ledger.set_health("opencode", "observed", "metadata_events_available")
        else:
            ledger.set_health("opencode", "no-sample", "no_assistant_messages")
    except sqlite3.Error:
        ledger.set_health("opencode", "schema-drift", "metadata_query_failed")
    finally:
        source.close()


def month_bounds(now: dt.datetime) -> tuple[dt.datetime, dt.datetime]:
    local = now.astimezone()
    start_local = local.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    if start_local.month == 12:
        end_local = start_local.replace(year=start_local.year + 1, month=1)
    else:
        end_local = start_local.replace(month=start_local.month + 1)
    return start_local.astimezone(UTC), end_local.astimezone(UTC)


def _active_window_start(
    priced_times: Sequence[dt.datetime],
    now: dt.datetime,
    duration: dt.timedelta,
    override: dt.datetime | None,
) -> dt.datetime | None:
    start = override
    for occurred in priced_times:
        if start is None:
            start = occurred
        elif occurred >= start + duration:
            start = occurred
    if start is not None and now >= start + duration:
        return None
    return start


def build_status(ledger: Ledger, card: RateCard, now: dt.datetime) -> dict[str, Any]:
    rows = ledger.connection.execute(
        "SELECT * FROM usage_events ORDER BY occurred_at, source, event_id"
    ).fetchall()
    parsed = [(row, parse_timestamp(row["occurred_at"])) for row in rows]
    priced_times = [when for row, when in parsed if row["credits"] is not None]
    override_raw = ledger.get_meta("window.anchor_override")
    override = parse_timestamp(override_raw) if override_raw else None
    duration = dt.timedelta(hours=card.window_hours)
    start = _active_window_start(priced_times, now, duration, override)
    end = None if start is None else start + duration
    if start is None:
        window_rows: list[sqlite3.Row] = []
    else:
        window_rows = [row for row, when in parsed if start <= when < end]
    used = round(
        sum(float(row["credits"]) for row in window_rows if row["credits"] is not None),
        6,
    )
    remaining = max(0.0, round(card.allowance_credits - used, 6))
    unpriced = sum(row["credits"] is None for row in window_rows)

    month_start, month_end = month_bounds(now)
    month_rows = [row for row, when in parsed if month_start <= when < month_end]
    month_used = round(
        sum(float(row["credits"]) for row in month_rows if row["credits"] is not None),
        6,
    )
    month_unpriced = sum(row["credits"] is None for row in month_rows)
    recent_cutoff = now - duration
    recent_unpriced_rows = [
        row
        for row, when in parsed
        if recent_cutoff <= when <= now and row["credits"] is None
    ]
    unpriced_by_reason: dict[str, int] = {}
    unpriced_by_model: dict[str, int] = {}
    unpriced_by_source: dict[str, int] = {}
    for row in recent_unpriced_rows:
        reason = str(row["pricing_reason"] or "unknown")
        model = str(row["model"] or "<missing>")
        source = str(row["source"])
        unpriced_by_reason[reason] = unpriced_by_reason.get(reason, 0) + 1
        unpriced_by_model[model] = unpriced_by_model.get(model, 0) + 1
        unpriced_by_source[source] = unpriced_by_source.get(source, 0) + 1

    health = {
        row["source"]: dict(row)
        for row in ledger.connection.execute("SELECT * FROM source_health")
    }
    sources: list[dict[str, Any]] = []
    partial_reasons: set[str] = set()
    for source in EXPECTED_SOURCES:
        verification = ledger.verification(source)
        count = int(
            ledger.connection.execute(
                "SELECT COUNT(*) FROM usage_events WHERE source = ?", (source,)
            ).fetchone()[0]
        )
        adapter = "opencode" if source == "opencode" else "codex"
        source_health = health.get(adapter)
        state = "verified" if verification["verified_at"] else "unverified"
        if state == "unverified":
            partial_reasons.add(f"{source}_unverified")
        health_state = "unknown" if source_health is None else source_health["state"]
        if health_state != "observed":
            partial_reasons.add(f"{adapter}_{health_state}")
        sources.append(
            {
                "name": source,
                "state": state,
                "events": count,
                "health": health_state,
            }
        )
    if recent_unpriced_rows:
        partial_reasons.add("unpriced_usage")
    if start is not None and override is None:
        earliest = min((when for _, when in parsed), default=None)
        if earliest is None or earliest > start - duration:
            partial_reasons.add("history_coverage")

    latest_factor = ledger.connection.execute(
        """
        SELECT factor FROM calibration_factors
        WHERE effective_at <= ?
        ORDER BY effective_at DESC
        LIMIT 1
        """,
        (iso_z(now),),
    ).fetchone()
    confidence = "partial" if partial_reasons else "estimated"
    if latest_factor is not None and not partial_reasons:
        confidence = "calibrated"
    return {
        "schema_version": JSON_SCHEMA_VERSION,
        "generated_at": iso_z(now),
        "kind": "credit_estimate",
        "confidence": confidence,
        "partial_reasons": sorted(partial_reasons),
        "window": {
            "active": start is not None,
            "starts_at": None if start is None else iso_z(start),
            "resets_at": None if end is None else iso_z(end),
            "allowance_credits": card.allowance_credits,
            "used_credits": used,
            "remaining_credits": remaining,
            "unpriced_events": unpriced,
        },
        "month": {
            "starts_at": iso_z(month_start),
            "allowance_credits": card.monthly_credits,
            "used_credits": month_used,
            "unpriced_events": month_unpriced,
            "informational": True,
        },
        "unpriced": {
            "recent_168h_events": len(recent_unpriced_rows),
            "month_events": month_unpriced,
            "by_reason": unpriced_by_reason,
            "by_model": unpriced_by_model,
            "by_source": unpriced_by_source,
        },
        "rate_card": {
            "version": card.version,
            "effective_at": iso_z(card.effective_at),
        },
        "sources": sources,
    }


def format_credits(value: float) -> str:
    if abs(value - round(value)) < 0.05:
        return str(int(round(value)))
    return f"{value:.1f}"


def format_local_time(value: str | None) -> str:
    if value is None:
        return "starts on next use"
    parsed = parse_timestamp(value).astimezone()
    return parsed.strftime("%a %-I:%M %p")


def render_compact(status: Mapping[str, Any]) -> str:
    window = status["window"]
    allowance = format_credits(float(window["allowance_credits"]))
    remaining = format_credits(float(window["remaining_credits"]))
    prefix = "≤" if status["confidence"] == "partial" else "≈"
    reset = format_local_time(window["resets_at"])
    return f"AI {prefix}{remaining}/{allowance} · {reset}"


def render_human(status: Mapping[str, Any]) -> str:
    window = status["window"]
    month = status["month"]
    lines = [
        "AI credit estimate",
        "  Remaining: "
        f"{format_credits(float(window['remaining_credits']))} / "
        f"{format_credits(float(window['allowance_credits']))}",
        f"  Used: {format_credits(float(window['used_credits']))}",
        f"  Reset: {format_local_time(window['resets_at'])}",
        f"  Confidence: {status['confidence']}",
        "  Month: "
        f"{format_credits(float(month['used_credits']))} / "
        f"{format_credits(float(month['allowance_credits']))} informational",
        f"  Rate card: {status['rate_card']['version']}",
        "  Sources: "
        + ", ".join(
            f"{source['name']}={source['state']}/{source['health']}"
            for source in status["sources"]
        ),
    ]
    if status["partial_reasons"]:
        lines.append("  Warnings: " + ", ".join(status["partial_reasons"]))
    if int(window["unpriced_events"]):
        lines.append(
            f"  Unpriced events in window: {int(window['unpriced_events'])}"
        )
    if status["unpriced"]["by_reason"]:
        lines.append(
            "  Unpriced reasons (recent): "
            + ", ".join(
                f"{reason}={count}"
                for reason, count in status["unpriced"]["by_reason"].items()
            )
        )
        lines.append(
            "  Unpriced models (recent): "
            + ", ".join(
                f"{model}={count}"
                for model, count in status["unpriced"]["by_model"].items()
            )
        )
    lines.append("  This is a local estimate, not an account balance.")
    return "\n".join(lines)


def render_swiftbar(status: Mapping[str, Any]) -> str:
    remaining = float(status["window"]["remaining_credits"])
    if remaining <= 50:
        color = "red"
    elif remaining <= 100:
        color = "#ff9500"
    elif remaining <= 250:
        color = "#d4a000"
    else:
        color = "#34c759"
    lines = [
        f"{render_compact(status)} | color={color}",
        "---",
        f"Used: {format_credits(float(status['window']['used_credits']))}",
        f"Monthly: {format_credits(float(status['month']['used_credits']))} (informational)",
        f"Confidence: {status['confidence']}",
        f"Unpriced (recent): {int(status['unpriced']['recent_168h_events'])}",
        f"Rate card: {status['rate_card']['version']}",
        "---",
        "Refresh | refresh=true",
    ]
    if status["partial_reasons"]:
        lines.append("Warnings: " + ", ".join(status["partial_reasons"]))
    return "\n".join(lines)


def _default_notifier(title: str, body: str) -> None:
    if sys.platform != "darwin" or not Path("/usr/bin/osascript").is_file():
        return
    script = f"display notification {json.dumps(body)} with title {json.dumps(title)}"
    subprocess.run(
        ["/usr/bin/osascript", "-e", script],
        check=False,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        timeout=5,
    )


def maybe_notify(
    ledger: Ledger,
    status: Mapping[str, Any],
    notifier: Callable[[str, str], None] = _default_notifier,
) -> None:
    if os.environ.get("AI_CREDITS_DISABLE_NOTIFICATIONS") == "1":
        return
    window = status["window"]
    start = window["starts_at"]
    if start is None:
        return
    remaining = float(window["remaining_credits"])
    row = ledger.connection.execute(
        "SELECT * FROM notification_state WHERE window_start = ?", (start,)
    ).fetchone()
    if row is None:
        ledger.connection.execute(
            """
            INSERT INTO notification_state(
                window_start, last_remaining, sent_thresholds
            ) VALUES (?, ?, '[]')
            """,
            (start, remaining),
        )
        return
    last = float(row["last_remaining"])
    sent = {float(value) for value in json.loads(row["sent_thresholds"])}
    crossed = [
        threshold
        for threshold in NOTIFICATION_THRESHOLDS
        if threshold not in sent and last > threshold >= remaining
    ]
    if crossed:
        urgent = min(crossed)
        notifier(
            "AI credit estimate",
            (
                "Estimated allowance exhausted"
                if urgent == 0
                else f"About {format_credits(remaining)} credits remain"
            ),
        )
        sent.update(crossed)
    ledger.connection.execute(
        """
        UPDATE notification_state
        SET last_remaining = ?, sent_thresholds = ?
        WHERE window_start = ?
        """,
        (remaining, json.dumps(sorted(sent)), start),
    )


class CreditApplication:
    def __init__(self, paths: Paths) -> None:
        self.paths = paths
        self.card = RateCard.load(paths.rate_card)
        self.ledger = Ledger(paths.database)

    def close(self) -> None:
        self.ledger.close()

    def refresh(self) -> None:
        self.ledger.import_rate_card(self.card)
        collect_codex(self.ledger, self.paths.codex_home)
        collect_opencode(self.ledger, self.paths.opencode_db)
        self.ledger.refresh_pricing()
        self.ledger.connection.commit()

    def status(self, *, notify: bool = True) -> dict[str, Any]:
        self.refresh()
        result = build_status(self.ledger, self.card, utc_now())
        if notify:
            maybe_notify(self.ledger, result)
            self.ledger.connection.commit()
        return result


def doctor_report(app: CreditApplication) -> dict[str, Any]:
    checks: list[dict[str, str]] = []

    def check(name: str, status: str, detail: str) -> None:
        checks.append({"name": name, "status": status, "detail": detail})

    check("python", "ok", f"{sys.version_info.major}.{sys.version_info.minor}")
    check("rate-card", "ok", app.card.version)
    check("ledger", "ok", f"schema-{SCHEMA_VERSION}")
    health = {
        row["source"]: row
        for row in app.ledger.connection.execute("SELECT * FROM source_health")
    }
    for adapter in ("codex", "opencode"):
        item = health.get(adapter)
        if item is None:
            check(adapter, "warning", "not_checked")
        elif item["state"] in ("error", "schema-drift"):
            check(adapter, "error", str(item["detail"]))
        elif item["state"] in ("warning", "no-sample"):
            check(adapter, "warning", str(item["detail"]))
        else:
            check(adapter, "ok", str(item["detail"]))
    for source in EXPECTED_SOURCES:
        verification = app.ledger.verification(source)
        check(
            source,
            "ok" if verification["verified_at"] else "warning",
            "verified" if verification["verified_at"] else "unverified",
        )
    pricing_cutoff = iso_z(
        utc_now() - dt.timedelta(hours=app.card.window_hours)
    )
    unpriced = app.ledger.connection.execute(
        """
        SELECT COALESCE(pricing_reason, 'unknown') AS reason, COUNT(*) AS count
        FROM usage_events
        WHERE credits IS NULL AND occurred_at >= ?
        GROUP BY COALESCE(pricing_reason, 'unknown')
        ORDER BY reason
        """,
        (pricing_cutoff,),
    ).fetchall()
    check(
        "pricing",
        "warning" if unpriced else "ok",
        (
            ",".join(f"{row['reason']}={row['count']}" for row in unpriced)
            if unpriced
            else "all_observed_events_priced"
        ),
    )
    shipped_swiftbar = (
        Path.home() / ".local/share/ai-credits/swiftbar/ai-credits.30s.sh"
    )
    swiftbar_available = bool(shutil.which("swiftbar")) or any(
        candidate.is_file()
        for candidate in (
            Path("/Applications/SwiftBar.app/Contents/MacOS/SwiftBar"),
            Path.home()
            / "Applications/SwiftBar.app/Contents/MacOS/SwiftBar",
        )
    )
    if swiftbar_available and shipped_swiftbar.is_file():
        check("swiftbar", "ok", "available_not_auto_enabled")
    elif shipped_swiftbar.is_file():
        check("swiftbar", "warning", "plugin_shipped_app_missing")
    else:
        check("swiftbar", "warning", "plugin_not_stowed")
    check("notchy", "warning", "publisher_deferred_protocol_unverified")
    forbidden_columns = {
        "prompt",
        "response",
        "path",
        "filename",
        "tool_output",
        "raw_json",
    }
    stored_columns = {
        str(row[1])
        for table in (
            "meta",
            "rate_cards",
            "usage_events",
            "source_files",
            "source_health",
            "source_verification",
            "calibrations",
            "calibration_factors",
            "notification_state",
        )
        for row in app.ledger.connection.execute(f'PRAGMA table_info("{table}")')
    }
    leaked = forbidden_columns.intersection(stored_columns)
    check(
        "privacy-schema",
        "error" if leaked else "ok",
        "forbidden_columns" if leaked else "metadata_only",
    )
    return {
        "schema_version": JSON_SCHEMA_VERSION,
        "checks": checks,
        "fatal": any(item["status"] == "error" for item in checks),
    }


def render_doctor(report: Mapping[str, Any]) -> str:
    lines = []
    for item in report["checks"]:
        marker = {"ok": "OK", "warning": "WARN", "error": "ERROR"}[item["status"]]
        lines.append(f"{marker:5} {item['name']}: {item['detail']}")
    return "\n".join(lines)


def record_exhaustion(app: CreditApplication) -> str:
    status = app.status(notify=False)
    window = status["window"]
    if not window["active"] or window["starts_at"] is None:
        raise CreditError("cannot calibrate exhaustion without an active window")
    estimated = float(window["used_credits"])
    if estimated <= 0:
        raise CreditError("cannot calibrate an empty estimate")
    known = float(window["allowance_credits"])
    # Stored factors are absolute multipliers, not corrections to the previous
    # factor. Remove applied factors before proposing the next one.
    uncalibrated = app.ledger.connection.execute(
        """SELECT SUM(credits / calibration_factor) FROM usage_events
           WHERE occurred_at >= ? AND occurred_at < ? AND credits IS NOT NULL""",
        (window["starts_at"], window["resets_at"]),
    ).fetchone()[0]
    factor = known / float(uncalibrated)
    cursor = app.ledger.connection.execute(
        """
        INSERT INTO calibrations(
            recorded_at, window_start, estimated_credits, known_credits,
            suggested_factor, status
        ) VALUES (?, ?, ?, ?, ?, 'pending')
        """,
        (iso_z(utc_now()), window["starts_at"], estimated, known, factor),
    )
    app.ledger.connection.commit()
    return (
        f"Calibration {cursor.lastrowid} recorded as pending. "
        f"Estimate={estimated:.3f}, known cutoff={known:.3f}, "
        f"suggested future factor={factor:.6f}. "
        f"Review, then run: ai-credits calibrate accept {cursor.lastrowid}"
    )


def accept_calibration(app: CreditApplication, calibration_id: int) -> str:
    row = app.ledger.connection.execute(
        "SELECT * FROM calibrations WHERE id = ?", (calibration_id,)
    ).fetchone()
    if row is None:
        raise CreditError(f"calibration {calibration_id} does not exist")
    if row["status"] != "pending":
        raise CreditError(f"calibration {calibration_id} is not pending")
    effective = parse_timestamp(row["window_start"]) + dt.timedelta(
        hours=app.card.window_hours
    )
    accepted_at = utc_now()
    effective = max(effective, accepted_at)
    accepted = iso_z(accepted_at)
    app.ledger.connection.execute(
        "UPDATE calibrations SET status = 'accepted', accepted_at = ? WHERE id = ?",
        (accepted, calibration_id),
    )
    app.ledger.connection.execute(
        "INSERT INTO calibration_factors(effective_at, factor, calibration_id) VALUES (?, ?, ?)",
        (iso_z(effective), float(row["suggested_factor"]), calibration_id),
    )
    app.ledger.refresh_pricing()
    app.ledger.connection.commit()
    return (
        f"Calibration {calibration_id} accepted for Usage Events on or after "
        f"{format_local_time(iso_z(effective))}. Historical estimates were preserved."
    )


def list_calibrations(app: CreditApplication) -> str:
    rows = app.ledger.connection.execute(
        "SELECT * FROM calibrations ORDER BY id"
    ).fetchall()
    if not rows:
        return "No calibrations recorded."
    return "\n".join(
        f"{row['id']}: {row['status']} "
        f"estimated={row['estimated_credits']:.3f} "
        f"factor={row['suggested_factor']:.6f}"
        for row in rows
    )


def parser() -> argparse.ArgumentParser:
    root = argparse.ArgumentParser(
        prog="ai-credits", description="Local Codex and OpenCode credit estimator"
    )
    subcommands = root.add_subparsers(dest="command", required=True)

    status = subcommands.add_parser("status", help="show the current Credit Estimate")
    output = status.add_mutually_exclusive_group()
    output.add_argument("--compact", action="store_true")
    output.add_argument("--json", action="store_true")
    output.add_argument("--swiftbar", action="store_true")
    status.add_argument("--no-notify", action="store_true")

    doctor = subcommands.add_parser("doctor", help="check source and renderer readiness")
    doctor.add_argument("--json", action="store_true")

    subcommands.add_parser("rebuild", help="replay native metadata into the Usage Ledger")

    reset = subcommands.add_parser(
        "reset-at", help="correct the current Allowance Window anchor"
    )
    reset.add_argument("timestamp", help="ISO-8601 timestamp or 'now'")

    verify = subcommands.add_parser(
        "verify-source", help="record a completed source-specific smoke test"
    )
    verify.add_argument("source", choices=EXPECTED_SOURCES)
    verify.add_argument("--default-tier")
    verify.add_argument("--cache-mode", choices=("included", "separate"))

    calibrate = subcommands.add_parser("calibrate", help="review cutoff calibration")
    calibration = calibrate.add_subparsers(dest="calibration_command", required=True)
    calibration.add_parser("exhausted", help="record a real 1,000-credit cutoff")
    accept = calibration.add_parser("accept", help="accept a pending future factor")
    accept.add_argument("id", type=int)
    calibration.add_parser("list", help="list recorded calibrations")
    return root


def main(argv: Sequence[str] | None = None) -> int:
    arguments = parser().parse_args(argv)
    paths = Paths.from_environment()
    try:
        with state_lock(paths):
            app = CreditApplication(paths)
            try:
                if arguments.command == "status":
                    status = app.status(notify=not arguments.no_notify)
                    if arguments.json:
                        print(json.dumps(status, sort_keys=True, separators=(",", ":")))
                    elif arguments.swiftbar:
                        print(render_swiftbar(status))
                    elif arguments.compact:
                        print(render_compact(status))
                    else:
                        print(render_human(status))
                    return 0
                if arguments.command == "doctor":
                    app.refresh()
                    report = doctor_report(app)
                    print(
                        json.dumps(report, sort_keys=True, separators=(",", ":"))
                        if arguments.json
                        else render_doctor(report)
                    )
                    return 1 if report["fatal"] else 0
                if arguments.command == "rebuild":
                    app.ledger.rebuild_usage()
                    app.ledger.connection.commit()
                    status = app.status(notify=False)
                    print("Usage Ledger rebuilt.\n" + render_human(status))
                    return 0
                if arguments.command == "reset-at":
                    anchor = parse_timestamp(arguments.timestamp)
                    app.ledger.set_meta("window.anchor_override", iso_z(anchor))
                    app.ledger.connection.commit()
                    print(f"Allowance Window anchor set to {format_local_time(iso_z(anchor))}.")
                    return 0
                if arguments.command == "verify-source":
                    app.refresh()
                    app.ledger.verify_source(
                        arguments.source,
                        default_tier=arguments.default_tier,
                        cache_mode=arguments.cache_mode,
                    )
                    app.ledger.refresh_pricing()
                    app.ledger.connection.commit()
                    print(f"{arguments.source} marked verified for this machine.")
                    return 0
                if arguments.command == "calibrate":
                    if arguments.calibration_command == "exhausted":
                        print(record_exhaustion(app))
                    elif arguments.calibration_command == "accept":
                        print(accept_calibration(app, arguments.id))
                    else:
                        print(list_calibrations(app))
                    return 0
                raise CreditError("unknown command")
            finally:
                app.close()
    except (CreditError, OSError, sqlite3.Error, ValueError) as exc:
        print(f"ai-credits: ERROR: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
