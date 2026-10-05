#!/usr/bin/env python3
"""Watch Codex and Claude account meters and deliver durable reset notifications.

The CLI is the module's external interface. Extension seams, data contracts,
privacy invariants, and validation requirements are documented in
``_docs/codex-limit-watch.md``.
"""

from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import fcntl
import hashlib
from html.parser import HTMLParser
import math
import json
import os
from pathlib import Path
import re
import select
import secrets
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from typing import Any
import uuid
from xml.etree import ElementTree as ET
from urllib import error as url_error
from urllib import parse as url_parse
from urllib import request as url_request


WEEKLY_WINDOW_MINUTES = 7 * 24 * 60
STATE_VERSION = 4
APP_SERVER_TIMEOUT_SECONDS = 20.0
MAIN_LIMIT_ID = "codex"
NTFY_TOPIC_PATTERN = re.compile(r"[-_A-Za-z0-9]{1,64}\Z")
LAUNCH_AGENT_LABEL = "com.kvams.codex-limit-watch"
CLAUDE_USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
CHANGELOG_URL = "https://learn.chatgpt.com/docs/changelog/rss.xml"
RESET_FORECAST_URL = "https://resetbeacon.com/api/forecast"
FORECAST_CHECK_SECONDS = 15 * 60
FORECAST_ALERT_INTERVAL = 48 * 3600
FORECAST_ALERT_PERCENT = 80
UNANCHORED_WINDOW_SLACK = 5 * 60
WINDOW_LABELS = {
    "codex.weekly": "Codex weekly",
    "codex.five_hour": "Codex five-hour",
    "claude.weekly": "Claude weekly",
    "claude.five_hour": "Claude five-hour",
}
EXPIRY_REMINDERS = (
    (5 * 86400, "5 days"), (3 * 86400, "3 days"), (2 * 86400, "2 days"),
    (86400, "1 day"), (8 * 3600, "8 hours"), (3600, "1 hour"), (20 * 60, "20 minutes"),
)


class WatchError(RuntimeError):
    """A failure that should be visible without discarding the last baseline."""

    def __init__(self, message: str, retry_after: float | None = None):
        super().__init__(message)
        self.retry_after = retry_after


@dataclass(frozen=True)
class LimitWindow:
    limit_id: str
    used_percent: float
    resets_at: int | None
    window_duration_mins: int


@dataclass(frozen=True)
class ResetTransition:
    limit_id: str
    previous_used_percent: float
    current_used_percent: float
    previous_resets_at: int | None
    current_resets_at: int | None


@dataclass(frozen=True)
class NtfyConfig:
    base_url: str
    topic: str
    access_token: str | None = None
    enabled: bool = False


@dataclass(frozen=True)
class ResetGrant:
    key: str  # One-way fingerprint of provider, opaque grant ID and expiry.
    expires_at: int | None
    remaining: int


@dataclass(frozen=True)
class ResetBank:
    grants: tuple[ResetGrant, ...]
    available_count: int | None
    complete: bool
    reason: str | None = None


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def state_directory() -> Path:
    override = os.environ.get("CODEX_LIMIT_WATCH_STATE_DIR")
    if override:
        return Path(override).expanduser()
    return Path.home() / ".local/state/codex-limit-watch"


def ntfy_config_path() -> Path:
    override = os.environ.get("CODEX_LIMIT_WATCH_NTFY_CONFIG")
    if override:
        return Path(override).expanduser()
    return Path.home() / ".config/codex-limit-watch/ntfy.json"


def prepare_state_directory() -> Path:
    directory = state_directory()
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    directory.chmod(0o700)
    return directory


def load_state(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {"version": STATE_VERSION, "windows": {}, "pending": [], "sources": {}, "resetBanks": {}, "resetTiming": {}}
    try:
        state = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise WatchError("cannot read watcher state") from error
    if not isinstance(state, dict):
        raise WatchError("watcher state must be an object")
    if state.get("version") == 1:
        # The old one-shot completion is deliberately not carried into the new service.
        old = state.get("weeklyWindows", {}).get("codex")
        windows = {}
        if isinstance(old, dict) and not state.get("watchCompletedAt"):
            windows["codex.weekly"] = {**old, "limit_id": "codex.weekly"}
        state = {"version": STATE_VERSION, "windows": windows, "pending": [],
                 "sources": {}, "migratedFromVersion": 1}
    if state.get("version") in (2, 3):
        state["migratedFromVersion"] = state["version"]
        state["version"] = STATE_VERSION
    if state.get("version") != STATE_VERSION:
        raise WatchError("unsupported watcher state version")
    if not isinstance(state.get("windows"), dict) or not isinstance(state.get("pending"), list):
        raise WatchError("invalid watcher state")
    state.setdefault("sources", {})
    state.setdefault("resetBanks", {})
    if "resetTiming" not in state:
        # Existing baselines already queued or reported their known reset time.
        state["resetTiming"] = {key: [window.resets_at // 60]
                                for key, window in deserialize_windows(state["windows"]).items()
                                if key.startswith("codex.") and window.resets_at is not None}
    return state


def save_state(path: Path, state: dict[str, Any]) -> None:
    temporary = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    payload = json.dumps(state, indent=2, sort_keys=True) + "\n"
    try:
        descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            handle.write(payload)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, path)
        path.chmod(0o600)
    finally:
        try:
            temporary.unlink()
        except FileNotFoundError:
            pass


def append_log(directory: Path, message: str) -> None:
    log_path = directory / "watch.log"
    if log_path.exists() and log_path.stat().st_size > 1_000_000:
        os.replace(log_path, directory / "watch.log.1")
    descriptor = os.open(log_path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(descriptor, "a", encoding="utf-8") as handle:
        handle.write(f"{utc_now()} {message}\n")


def parse_ntfy_config(raw: Any) -> NtfyConfig:
    if not isinstance(raw, dict):
        raise WatchError("ntfy config must be a JSON object")
    base_url = raw.get("baseUrl")
    topic = raw.get("topic")
    access_token = raw.get("accessToken")
    enabled = raw.get("enabled", False)
    if not isinstance(base_url, str):
        raise WatchError("ntfy baseUrl is missing or invalid")
    parsed = url_parse.urlparse(base_url)
    if parsed.scheme != "https" or not parsed.netloc or parsed.query or parsed.fragment:
        raise WatchError("ntfy baseUrl must be an HTTPS server URL")
    if not isinstance(topic, str) or not NTFY_TOPIC_PATTERN.fullmatch(topic):
        raise WatchError("ntfy topic is missing or invalid")
    if access_token is not None and not isinstance(access_token, str):
        raise WatchError("ntfy accessToken is invalid")
    if not isinstance(enabled, bool):
        raise WatchError("ntfy enabled value is invalid")
    return NtfyConfig(
        base_url=base_url.rstrip("/"),
        topic=topic,
        access_token=access_token,
        enabled=enabled,
    )


def load_ntfy_config() -> NtfyConfig | None:
    path = ntfy_config_path()
    if not path.exists():
        return None
    if path.is_symlink():
        raise WatchError("ntfy config must be a private local file, not a symlink")
    mode = stat.S_IMODE(path.stat().st_mode)
    if mode & 0o077:
        raise WatchError("ntfy config permissions must be 0600 or stricter")
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise WatchError(f"cannot read ntfy config: {error}") from error
    return parse_ntfy_config(raw)


def save_ntfy_config(config: NtfyConfig, replace: bool) -> Path:
    path = ntfy_config_path()
    if path.exists() and not replace:
        raise WatchError(
            f"ntfy config already exists at {path}; use --replace to rotate it"
        )
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    path.parent.chmod(0o700)
    temporary = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    raw: dict[str, Any] = {
        "baseUrl": config.base_url,
        "topic": config.topic,
    }
    raw["enabled"] = config.enabled
    if config.access_token:
        raw["accessToken"] = config.access_token
    payload = json.dumps(raw, indent=2, sort_keys=True) + "\n"
    try:
        descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            handle.write(payload)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, path)
        path.chmod(0o600)
    finally:
        try:
            temporary.unlink()
        except FileNotFoundError:
            pass
    return path


def ntfy_subscription_url(config: NtfyConfig) -> str:
    return f"{config.base_url}/{url_parse.quote(config.topic, safe='')}"


def configure_ntfy(base_url: str, topic: str | None, replace: bool) -> int:
    selected_topic = topic or f"codex-reset-{secrets.token_hex(16)}"
    config = parse_ntfy_config({"baseUrl": base_url, "topic": selected_topic})
    path = save_ntfy_config(config, replace=replace)
    print(f"Saved private ntfy config: {path}")
    print(f"Subscribe on iPhone: {ntfy_subscription_url(config)}")
    print("Publishing is disabled until enable-ntfy is run after privacy approval.")
    return 0


def enable_ntfy() -> int:
    config = load_ntfy_config()
    if config is None:
        raise WatchError("ntfy is not configured; run configure-ntfy first")
    enabled = NtfyConfig(
        base_url=config.base_url,
        topic=config.topic,
        access_token=config.access_token,
        enabled=True,
    )
    save_ntfy_config(enabled, replace=True)
    print("ntfy iPhone publishing enabled.")
    return 0


def _send_request(process: subprocess.Popen[bytes], request: dict[str, Any]) -> None:
    if process.stdin is None:
        raise WatchError("Codex app-server stdin is unavailable")
    process.stdin.write(json.dumps(request, separators=(",", ":")).encode() + b"\n")
    process.stdin.flush()


def read_account_rate_limits() -> dict[str, Any]:
    codex = os.environ.get("CODEX_LIMIT_WATCH_CODEX") or shutil.which("codex")
    if not codex:
        raise WatchError("codex is not available on PATH")

    process = subprocess.Popen(
        [codex, "app-server", "--stdio"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        bufsize=0,
    )
    stdout_buffer = b""
    initialized = False
    deadline = time.monotonic() + APP_SERVER_TIMEOUT_SECONDS

    try:
        _send_request(
            process,
            {
                "id": 1,
                "method": "initialize",
                "params": {
                    "clientInfo": {
                        "name": "codex-limit-watch",
                        "version": "1.0.0",
                    }
                },
            },
        )

        while time.monotonic() < deadline:
            streams = [stream for stream in (process.stdout, process.stderr) if stream]
            readable, _, _ = select.select(
                streams, [], [], max(0.0, deadline - time.monotonic())
            )
            if not readable:
                break

            for stream in readable:
                chunk = os.read(stream.fileno(), 8192)
                if stream is process.stderr:
                    continue
                if not chunk:
                    continue
                stdout_buffer += chunk
                while b"\n" in stdout_buffer:
                    line, stdout_buffer = stdout_buffer.split(b"\n", 1)
                    if not line.strip():
                        continue
                    try:
                        message = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if message.get("id") == 1 and not initialized:
                        if "error" in message:
                            raise WatchError(
                                "Codex app-server initialize failed"
                            )
                        initialized = True
                        _send_request(
                            process,
                            {
                                "id": 2,
                                "method": "account/rateLimits/read",
                                "params": None,
                            },
                        )
                    elif message.get("id") == 2:
                        if "error" in message:
                            raise WatchError("Codex rate-limit read failed; check Codex sign-in")
                        result = message.get("result")
                        if not isinstance(result, dict):
                            raise WatchError("Codex rate-limit response is invalid")
                        return result

            if process.poll() is not None and not stdout_buffer:
                break

        raise WatchError("could not read the Codex account meter; check Codex sign-in")
    finally:
        if process.stdin:
            process.stdin.close()
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=2)


def parse_window(limit_id: str, used: Any, reset: Any, minutes: int) -> LimitWindow:
    if isinstance(used, bool) or not isinstance(used, (int, float)) or not math.isfinite(used) or not 0 <= used <= 100:
        raise WatchError(f"invalid usage percentage for {limit_id}")
    if reset is not None:
        if isinstance(reset, str):
            try:
                parsed = datetime.fromisoformat(reset.replace("Z", "+00:00"))
                if parsed.tzinfo is None:
                    raise ValueError("timezone missing")
                reset = int(parsed.timestamp())
            except ValueError as error:
                raise WatchError(f"invalid reset time for {limit_id}") from error
        if isinstance(reset, bool) or not isinstance(reset, int) or not 0 < reset < 253402300800:
            raise WatchError(f"invalid reset time for {limit_id}")
    return LimitWindow(limit_id, float(used), reset, minutes)


def codex_windows(payload: dict[str, Any]) -> dict[str, LimitWindow]:
    buckets = payload.get("rateLimitsByLimitId")
    bucket = buckets.get("codex") if isinstance(buckets, dict) else payload.get("rateLimits")
    if not isinstance(bucket, dict) or bucket.get("limitId") not in (None, "codex"):
        raise WatchError("the main Codex account meter is unavailable")
    result = {}
    for slot in ("primary", "secondary"):
        window = bucket.get(slot)
        if not isinstance(window, dict):
            continue
        minutes = window.get("windowDurationMins")
        if isinstance(minutes, bool) or not isinstance(minutes, int):
            continue
        suffix = {10080: "weekly", 300: "five_hour"}.get(minutes)
        if suffix:
            key = f"codex.{suffix}"
            result[key] = parse_window(key, window.get("usedPercent"), window.get("resetsAt"), minutes)
    if "codex.weekly" not in result:
        raise WatchError("the weekly Codex account meter is unavailable")
    return result


class NoRedirect(url_request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        # Never forward an account credential or topic to another destination.
        raise WatchError("unexpected HTTP redirect")


def fetch_bytes(request: Any, maximum: int = 2_000_000) -> bytes:
    try:
        with url_request.build_opener(NoRedirect).open(request, timeout=15) as response:
            data = response.read(maximum + 1)
    except url_error.HTTPError as error:
        delay = None
        if error.code in (429, 503):
            retry = error.headers.get("Retry-After", "") if error.headers else ""
            try:
                delay = float(retry) if retry.isdigit() else parsedate_to_datetime(retry).timestamp() - time.time()
            except (ValueError, TypeError, OverflowError):
                delay = 300
            delay = max(60, delay)
        error.close()
        raise WatchError(f"HTTP {error.code}", retry_after=delay) from None
    except (url_error.URLError, TimeoutError, OSError):
        raise WatchError("server unavailable") from None
    if len(data) > maximum:
        raise WatchError("response is too large")
    return data


def claude_credential() -> dict[str, Any]:
    result = subprocess.run(
        ["/usr/bin/security", "find-generic-password", "-s", "Claude Code-credentials", "-w"],
        capture_output=True, text=True, timeout=10, check=False,
    )
    if result.returncode:
        raise WatchError("Claude Keychain sign-in unavailable; open Claude Code and sign in")
    try:
        credential = json.loads(result.stdout)["claudeAiOauth"]
        token = credential["accessToken"]
        if not isinstance(token, str) or not token:
            raise ValueError()
    except (ValueError, KeyError, TypeError):
        raise WatchError("Claude Keychain sign-in invalid; open Claude Code and sign in") from None
    return credential


def renew_claude_sign_in() -> None:
    # Let the credential owner refresh with its native locking/CAS, never copy or
    # rotate its refresh token ourselves. Initialize only: no user/model message.
    claude = shutil.which("claude") or str(Path.home() / ".local/bin/claude")
    request = {"type": "control_request", "request_id": "limit-watch-auth",
               "request": {"subtype": "initialize"}}
    with tempfile.TemporaryDirectory(prefix="codex-limit-auth-") as directory:
        result = subprocess.run(
            [claude, "--safe-mode", "-p", "--input-format", "stream-json",
             "--output-format", "stream-json", "--verbose", "--no-session-persistence",
             "--permission-mode", "plan", "--tools", ""],
            input=json.dumps(request) + "\n", capture_output=True, text=True,
            cwd=directory, timeout=15, check=False,
        )
    if result.returncode:
        raise WatchError("Claude sign-in renewal failed; open Claude Code to renew it")


def read_claude_usage() -> dict[str, Any]:
    credential = claude_credential()
    expiry = credential.get("expiresAt")
    if isinstance(expiry, (int, float)) and expiry <= (time.time() + 60) * 1000:
        renew_claude_sign_in()
        credential = claude_credential()
    token = credential["accessToken"]
    request = url_request.Request(CLAUDE_USAGE_URL + "?cedar_ember=1&skip_spend=1", headers={
        "Authorization": f"Bearer {token}", "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "codex-limit-watch/3.0",
    })
    try:
        payload = json.loads(fetch_bytes(request))
    except WatchError as error:
        if str(error) in ("HTTP 401", "HTTP 403"):
            raise WatchError("Claude sign-in expired or unavailable; open Claude Code to renew it") from None
        raise
    if not isinstance(payload, dict):
        raise WatchError("invalid Claude usage response")
    return payload


def claude_windows(payload: dict[str, Any]) -> dict[str, LimitWindow]:
    result = {}
    for field, suffix, minutes in (("five_hour", "five_hour", 300), ("seven_day", "weekly", 10080)):
        window = payload.get(field)
        if not isinstance(window, dict):
            raise WatchError(f"Claude {field} meter unavailable")
        key = f"claude.{suffix}"
        result[key] = parse_window(key, window.get("utilization"), window.get("resets_at"), minutes)
    return result


def reset_grant(provider: str, identity: Any, expiry: Any, remaining: Any) -> ResetGrant:
    if not isinstance(identity, str) or not identity or not isinstance(remaining, int) or isinstance(remaining, bool) or remaining < 0:
        raise WatchError("invalid banked reset metadata")
    expires_at = parse_window("banked reset", 0, expiry, 0).resets_at
    key = hashlib.sha256(f"{provider}:{identity}:{expires_at}".encode()).hexdigest()
    return ResetGrant(key, expires_at, remaining)


def codex_reset_bank(payload: dict[str, Any], now: float) -> ResetBank:
    bank = payload.get("rateLimitResetCredits")
    if not isinstance(bank, dict):
        return ResetBank((), None, False, "Banked-reset details were not supplied by Codex.")
    count = bank.get("availableCount")
    if isinstance(count, bool) or not isinstance(count, int) or count < 0:
        return ResetBank((), None, False, "Codex banked-reset count is unavailable.")
    if count == 0:
        return ResetBank((), 0, True)
    rows = bank.get("credits")
    if not isinstance(rows, list):
        return ResetBank((), count, False, "Codex supplied a count without expiration details.")
    grants = {}
    invalid = False
    for row in rows:
        if not isinstance(row, dict):
            invalid = True
            continue
        if row.get("status") != "available":
            continue
        try:
            grant = reset_grant("codex", row.get("id"), row.get("expiresAt"), 1)
        except WatchError:
            invalid = True
            continue
        if grant.expires_at is None or grant.expires_at > now:
            grants[grant.key] = grant
    complete = not invalid and len(grants) == count
    return ResetBank(tuple(grants.values()), count, complete,
                     None if complete else "Codex returned only partial banked-reset details.")


def claude_reset_bank(payload: dict[str, Any], now: float) -> ResetBank:
    bank = payload.get("cedar_ember")
    if not isinstance(bank, dict):
        return ResetBank((), None, False, "Claude did not expose banked-reset details to this client.")
    if bank.get("eligible") is not True:
        # Surface eligibility is not account eligibility. Do not report zero grants.
        return ResetBank((), None, False, "Claude did not expose eligible reset grants to this client.")
    rows = bank.get("grants")
    if not isinstance(rows, list):
        return ResetBank((), None, False, "Claude reset-grant details are unavailable.")
    grants = {}
    invalid = False
    for row in rows:
        if not isinstance(row, dict):
            invalid = True
            continue
        try:
            grant = reset_grant("claude", row.get("id"), row.get("ends_at"), row.get("resets_left"))
            start = parse_window("banked reset", 0, row.get("starts_at"), 0).resets_at
            if not isinstance(row.get("paused"), bool):
                raise WatchError("invalid reset grant availability")
        except WatchError:
            invalid = True
            continue
        if (grant.remaining > 0 and not row["paused"] and (start is None or start <= now)
                and (grant.expires_at is None or grant.expires_at > now)):
            grants[grant.key] = grant
    return ResetBank(tuple(grants.values()), None if invalid else sum(g.remaining for g in grants.values()),
                     not invalid, "Some Claude reset-grant details are invalid." if invalid else None)


def expiry_message(provider: str, grant: ResetGrant, threshold: int, now: float) -> str:
    label = dict(EXPIRY_REMINDERS)[threshold]
    minutes = max(1, math.ceil((grant.expires_at - now) / 60))
    days, hours = divmod(minutes // 60, 24)
    parts = ([f"{days}d"] if days else []) + ([f"{hours}h"] if hours else [])
    if minutes % 60 or not parts:
        parts.append(f"{minutes % 60}m")
    return (f"{provider.title()}: {grant.remaining} unused banked reset(s) expire in {' '.join(parts)} "
            f"({reset_time(grant.expires_at)}). {label} reminder. "
            "Use them in the provider app before they expire if needed; no reset is used automatically.")


def check_reset_bank(state: dict[str, Any], provider: str, bank: ResetBank, now: float) -> dict[str, ResetGrant]:
    saved = state.setdefault("resetBanks", {}).setdefault(provider, {})
    history = saved.setdefault("reminders", {})
    history = {key: value for key, value in history.items() if value["expiresAt"] > now}
    grants = {grant.key: grant for grant in bank.grants}
    # Cancel used/expired/withdrawn grants only when the inventory is authoritative.
    # Partial or unavailable reads keep queued reminders suspended until reconfirmed.
    for event in list(state["pending"]):
        metadata = event.get("bankedReset")
        if not metadata or metadata["provider"] != provider:
            continue
        if metadata["expiresAt"] <= now or (bank.complete and metadata["key"] not in grants):
            state["pending"].remove(event)
    for grant in grants.values():
        if grant.expires_at is None or grant.expires_at <= now:
            continue
        receipt = history.setdefault(grant.key, {"expiresAt": grant.expires_at, "thresholds": []})
        due = [seconds for seconds, _ in EXPIRY_REMINDERS if grant.expires_at - now <= seconds]
        new = [seconds for seconds in due if seconds not in receipt["thresholds"]]
        if not new:
            continue
        # Coalesce missed thresholds and supersede an older undelivered reminder.
        threshold = min(new)
        state["pending"] = [event for event in state["pending"]
                            if event.get("bankedReset", {}).get("key") != grant.key]
        enqueue(state, f"{provider.title()} banked reset expires soon", expiry_message(provider, grant, threshold, now))
        state["pending"][-1]["bankedReset"] = {
            "provider": provider, "key": grant.key, "expiresAt": grant.expires_at, "threshold": threshold,
        }
        receipt["thresholds"] = sorted(set(receipt["thresholds"] + due), reverse=True)
    saved.update({"checkedAt": utc_now(), "availableCount": bank.available_count,
                  "complete": bank.complete, "reason": bank.reason,
                  "grants": {key: asdict(grant) for key, grant in grants.items()}, "reminders": history})
    return grants


def deserialize_windows(raw: Any) -> dict[str, LimitWindow]:
    result = {}
    if not isinstance(raw, dict):
        raise WatchError("invalid stored windows")
    for key, item in raw.items():
        if key not in WINDOW_LABELS or not isinstance(item, dict):
            raise WatchError("invalid stored limit window")
        result[key] = parse_window(key, item.get("used_percent"), item.get("resets_at"), item.get("window_duration_mins"))
    return result


def detect_resets(previous: dict[str, LimitWindow], current: dict[str, LimitWindow], now: float | None = None) -> list[ResetTransition]:
    now = time.time() if now is None else now
    transitions = []
    for key, window in current.items():
        old = previous.get(key)
        if old is None:
            continue
        became_full = old.used_percent > 0 and window.used_percent == 0
        # A fresh live window past the old deadline catches usage resumed between polls.
        rolled_over = (old.resets_at is not None and window.resets_at is not None
                       and old.resets_at <= now and window.resets_at > old.resets_at + 60)
        if became_full or rolled_over:
            transitions.append(ResetTransition(key, old.used_percent, window.used_percent,
                                               old.resets_at, window.resets_at))
    return transitions


def reset_time(timestamp: int | None) -> str:
    if timestamp is None:
        return "not yet scheduled"
    return datetime.fromtimestamp(timestamp, timezone.utc).astimezone().strftime("%a %b %d, %I:%M %p %Z")


def notification_message(transition: ResetTransition, test: bool = False) -> str:
    label = WINDOW_LABELS[transition.limit_id]
    remaining = 100 - transition.current_used_percent
    if transition.current_used_percent == 0:
        message = f"{label} is back to 100% remaining."
    else:
        message = f"{label} window reset; {remaining:g}% remains after new usage."
    if transition.current_resets_at:
        message += f" Next reset: {reset_time(transition.current_resets_at)}."
    return ("Test successful. " if test else "") + message


def check_reset_timing(state: dict[str, Any], current: dict[str, LimitWindow], reset_keys: set[str], now: float) -> None:
    history = state["resetTiming"]
    for key, minutes in history.items():
        history[key] = [minute for minute in minutes if (minute + 1) * 60 > now]
    for key, window in current.items():
        if window.resets_at is None or window.resets_at <= now:
            continue
        # An unused window has no anchor, so its reset slides with each poll.
        # Wait for first usage to fix the deadline before announcing it.
        if (window.used_percent == 0
                and window.resets_at >= now + window.window_duration_mins * 60 - UNANCHORED_WINDOW_SLACK):
            continue
        # Match the minute shown by reset_time(), retaining precise meter data.
        minute = window.resets_at // 60
        seen = history.setdefault(key, [])
        if minute in seen:
            continue
        if key not in reset_keys:
            enqueue(state, f"{WINDOW_LABELS[key]} reset timing",
                    f"Your account meter reports the next reset: {reset_time(window.resets_at)}. Current allowance: {100-window.used_percent:g}% remaining.")
        # A reset alert already includes the next time. Save this with its queue
        # entry before delivery, so retries reuse the existing channel receipts.
        seen.append(minute)


def publish_ntfy(
    config: NtfyConfig,
    title: str,
    message: str,
    priority: str = "default",
    tags: str = "computer",
) -> None:
    headers = {
        "Content-Type": "text/plain; charset=utf-8",
        "Title": title,
        "Priority": priority,
        "Tags": tags,
    }
    if config.access_token:
        headers["Authorization"] = f"Bearer {config.access_token}"
    request = url_request.Request(
        ntfy_subscription_url(config),
        data=message.encode("utf-8"),
        headers=headers,
        method="POST",
    )
    try:
        with url_request.build_opener(NoRedirect).open(request, timeout=10) as response:
            if response.status < 200 or response.status >= 300:
                raise WatchError(f"ntfy publish failed with HTTP {response.status}")
    except url_error.HTTPError as error:
        raise WatchError(f"ntfy publish failed with HTTP {error.code}") from error
    except (url_error.URLError, TimeoutError) as error:
        raise WatchError(
            "ntfy publish failed because the server is unavailable"
        ) from error


def notify_macos(title: str, message: str) -> None:
    # argv keeps provider/feed text out of executable AppleScript.
    script = ('on run argv\n display notification (item 2 of argv) with title '
              '(item 1 of argv) sound name "Glass"\nend run')
    result = subprocess.run(["/usr/bin/osascript", "-e", script, title, message],
                            capture_output=True, text=True, timeout=10, check=False)
    if result.returncode:
        raise WatchError("macOS notification failed")


def enqueue(state: dict[str, Any], title: str, message: str) -> None:
    state["pending"].append({"id": str(uuid.uuid4()), "title": title, "message": message,
                             "createdAt": utc_now(), "delivered": []})


def deliver_pending(state: dict[str, Any], path: Path, fresh_grants: dict[str, ResetGrant] | None = None) -> list[str]:
    errors = []
    config = load_ntfy_config()
    channels = (["ntfy"] if config and config.enabled else []) + ["macos"]
    # A broken channel does not block the other or the other provider's next poll.
    failed_channels = set()
    for event in list(state["pending"]):
        forecast_expiry = event.get("resetForecastExpiresAt")
        if forecast_expiry is not None:
            forecast = state.get("resetForecast", {}).get("snapshot")
            if forecast_expiry <= time.time():
                state["pending"].remove(event)
                save_state(path, state)
                continue
            if (state["sources"].get("resetbeacon", {}).get("lastError")
                    or not forecast_is_current(forecast, time.time())):
                continue
            if forecast["h48"] < FORECAST_ALERT_PERCENT:
                state["pending"].remove(event)
                save_state(path, state)
                continue
            event["message"] = forecast_message(forecast)
        banked = event.get("bankedReset")
        if banked:
            if banked["expiresAt"] <= time.time():
                state["pending"].remove(event)
                save_state(path, state)
                continue
            grant = (fresh_grants or {}).get(banked["key"])
            if grant is None:
                continue
            # Recompute quantity and time before retrying a delayed reminder.
            event["message"] = expiry_message(banked["provider"], grant, banked["threshold"], time.time())
        for channel in channels:
            if channel in event["delivered"] or channel in failed_channels:
                continue
            try:
                if channel == "ntfy":
                    publish_ntfy(config, title=event["title"], message=event["message"], priority="high")
                else:
                    notify_macos(event["title"], event["message"])
                event["delivered"].append(channel)
                save_state(path, state)
            except (OSError, subprocess.SubprocessError, WatchError):
                errors.append(f"{channel} delivery failed; queued for retry")
                failed_channels.add(channel)
        if all(channel in event["delivered"] for channel in channels):
            state["pending"].remove(event)
            state["lastNotifiedAt"] = utc_now()
            save_state(path, state)
    return errors


def format_windows(windows: dict[str, LimitWindow]) -> str:
    return "; ".join(f"{WINDOW_LABELS[key]}: {100-window.used_percent:g}% remaining, reset {reset_time(window.resets_at)}"
                     for key, window in sorted(windows.items())) or "no saved account meters"


class FeedText(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []

    def handle_starttag(self, tag, attrs):
        if tag in ("p", "li", "br", "h2", "h3"):
            self.parts.append("\n")

    def handle_data(self, data):
        self.parts.append(data)


def reset_announcements(data: bytes) -> dict[str, dict[str, str]]:
    if b"<!DOCTYPE" in data.upper() or b"<!ENTITY" in data.upper():
        raise WatchError("unsupported feed XML declarations")
    root = ET.fromstring(data)
    if root.tag != "rss" or root.find("channel") is None:
        raise WatchError("invalid official changelog feed")
    entries = {}
    for item in root.findall("./channel/item"):
        title = item.findtext("title") or "Codex update"
        link = item.findtext("link") or ""
        parsed = url_parse.urlparse(link)
        if parsed.scheme != "https" or parsed.hostname not in ("developers.openai.com", "learn.chatgpt.com"):
            continue
        parser = FeedText()
        parser.feed(item.findtext("description") or "")
        lines = [title] + "".join(parser.parts).splitlines()
        # Match a usage-related reset in the same item/paragraph, not git/UI resets.
        if not any(re.search(r"\breset(?:s|ting)?\b", line, re.I) and
                   re.search(r"\b(?:usage|quota|rate.limit|weekly.limit|allowance)\b", line, re.I) for line in lines):
            continue
        identity = item.findtext("guid") or link
        key = hashlib.sha256((identity + "\n" + "\n".join(lines)).encode()).hexdigest()
        entries[key] = {"title": " ".join(title.split())[:180], "link": link}
    return entries


def check_announcements(state: dict[str, Any], now: float) -> bool:
    feed = state.setdefault("announcements", {})
    if now < feed.get("nextCheckAt", 0):
        return False
    # Limit requests even when the feed is down; the account meters keep working.
    feed["nextCheckAt"] = now + 3600
    entries = reset_announcements(fetch_bytes(CHANGELOG_URL))
    if "seen" in feed:
        for key, entry in entries.items():
            if key not in feed["seen"]:
                enqueue(state, "Official Codex reset news", f"{entry['title']}\n{entry['link']}\nOfficial changelog announcement; account reset is confirmed separately.")
    feed["seen"] = list(dict.fromkeys(feed.get("seen", []) + list(entries)))[-500:]
    feed["lastSuccessAt"] = utc_now()
    return True


def normalize_reset_forecast(payload: Any, now: float) -> dict[str, Any] | None:
    if not isinstance(payload, dict):
        raise WatchError("invalid ResetBeacon forecast")
    # The public contract names unavailable states but does not enumerate every
    # usable band/announcement state. Require its usable display contract too.
    publication = payload.get("publicationState")
    if (not isinstance(publication, str) or not publication
            or publication in ("stale", "unavailable") or payload.get("displayMode") != "probability"):
        return None
    timestamps = {}
    for key in ("calculatedAt", "validUntil"):
        value = payload.get(key)
        if not isinstance(value, str) or not value.endswith("Z"):
            raise WatchError("invalid ResetBeacon forecast timestamp")
        try:
            # Python 3.9 (the macOS launchd fallback) requires an explicit offset.
            timestamps[key] = datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp()
        except (ValueError, OverflowError):
            raise WatchError("invalid ResetBeacon forecast timestamp") from None
    if timestamps["calculatedAt"] > now + 60 or timestamps["validUntil"] <= timestamps["calculatedAt"]:
        raise WatchError("invalid ResetBeacon forecast validity")
    if timestamps["validUntil"] <= now or payload.get("probabilities") is None:
        return None
    probabilities = payload["probabilities"]
    if not isinstance(probabilities, dict):
        raise WatchError("invalid ResetBeacon probabilities")
    normalized = {**timestamps, "publicationState": payload["publicationState"]}
    for horizon in ("h24", "h48"):
        row = probabilities.get(horizon)
        percent = row.get("display") if isinstance(row, dict) else None
        if isinstance(percent, bool) or not isinstance(percent, int) or not 0 <= percent <= 100:
            raise WatchError("invalid ResetBeacon probability")
        normalized[horizon] = percent
    if normalized["h24"] > normalized["h48"]:
        raise WatchError("invalid ResetBeacon probability horizons")
    answer = payload.get("answer")
    if not isinstance(answer, dict):
        raise WatchError("invalid ResetBeacon answer")
    for key in ("headline", "secondLine"):
        value = answer.get(key)
        if not isinstance(value, str) or not value or len(value) > 1600 or any(ord(c) < 32 for c in value):
            raise WatchError("invalid ResetBeacon answer text")
        normalized[key] = value
    gate = payload.get("accuracyGate")
    normalized["accuracyGatePasses"] = (
        gate.get("passes") if isinstance(gate, dict) and isinstance(gate.get("passes"), bool) else None
    )
    return normalized


def forecast_is_current(forecast: dict[str, Any] | None, now: float) -> bool:
    return forecast is not None and forecast["calculatedAt"] <= now + 60 and forecast["validUntil"] > now


def forecast_message(forecast: dict[str, Any]) -> str:
    # The API's answer wording distinguishes forecasts, schedules and overdue news.
    message = f"{forecast['headline']}\n{forecast['secondLine']}\nThird-party advisory for extra Codex resets; your account meter confirms your reset."
    if forecast["accuracyGatePasses"] is not True:
        message += "\nForecast accuracy has not been established above the base-rate benchmark."
    return message + "\nhttps://resetbeacon.com/"


def check_reset_forecast(state: dict[str, Any], now: float) -> bool:
    saved = state.setdefault("resetForecast", {})
    if now < saved.get("nextCheckAt", 0):
        return False
    saved["nextCheckAt"] = now + FORECAST_CHECK_SECONDS
    # Public GET only: account credentials and meter metadata never go to this host.
    request = url_request.Request(RESET_FORECAST_URL, headers={"Accept": "application/json"})
    snapshot = normalize_reset_forecast(json.loads(fetch_bytes(request)), now)
    saved["snapshot"] = snapshot
    if snapshot is None or snapshot["h48"] < FORECAST_ALERT_PERCENT:
        state["pending"] = [event for event in state["pending"] if "resetForecastExpiresAt" not in event]
        return True
    queued = [event for event in state["pending"] if "resetForecastExpiresAt" in event]
    if queued:
        for event in queued:
            event["resetForecastExpiresAt"] = snapshot["validUntil"]
            event["message"] = forecast_message(snapshot)
    elif now >= saved.get("lastAlertQueuedAt", -FORECAST_ALERT_INTERVAL) + FORECAST_ALERT_INTERVAL:
        enqueue(state, "Codex extra-reset advisory (ResetBeacon)", forecast_message(snapshot))
        state["pending"][-1]["resetForecastExpiresAt"] = snapshot["validUntil"]
        saved["lastAlertQueuedAt"] = now
    return True


def record_source_error(state: dict[str, Any], source: str, message: str, now: float) -> None:
    status = state["sources"].setdefault(source, {})
    status.setdefault("errorSince", now)
    status["lastError"] = message
    if now - status["errorSince"] >= 900 and not status.get("errorNotified"):
        label = "ResetBeacon forecast" if source == "resetbeacon" else f"{source.title()} limit"
        enqueue(state, f"{label} monitoring needs attention",
                f"Live checks have failed for at least 15 minutes. {message}. Other sources continue; saved alerts will retry.")
        status["errorNotified"] = True


def check_once() -> int:
    directory = prepare_state_directory()
    descriptor = os.open(directory / "watch.lock", os.O_WRONLY | os.O_CREAT, 0o600)
    with os.fdopen(descriptor, "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0
        path = directory / "state.json"
        state = load_state(path)
        previous = deserialize_windows(state["windows"])
        now = time.time()
        fresh_grants = {}
        for source, reader, normalizer in (("codex", read_account_rate_limits, codex_windows),
                                            ("claude", read_claude_usage, claude_windows)):
            if now < state["sources"].get(source, {}).get("nextCheckAt", 0):
                continue
            try:
                payload = reader()
                current = normalizer(payload)
                transitions = detect_resets(previous, current, now)
                reset_keys = {transition.limit_id for transition in transitions}
                for transition in transitions:
                    enqueue(state, f"{WINDOW_LABELS[transition.limit_id]} limit reset", notification_message(transition))
                if source == "codex":
                    check_reset_timing(state, current, reset_keys, now)
                    credit_details = payload.get("rateLimitResetCredits")
                    credits = credit_details.get("availableCount") if isinstance(credit_details, dict) else None
                    if isinstance(credits, int) and not isinstance(credits, bool) and credits >= 0:
                        if credits > state.get("codexResetCredits", 0):
                            enqueue(state, "Codex reset available", f"Your account reports {credits} banked reset(s) available. Review them in Codex; the watcher does not redeem them.")
                        state["codexResetCredits"] = credits
                bank = codex_reset_bank(payload, now) if source == "codex" else claude_reset_bank(payload, now)
                fresh_grants.update(check_reset_bank(state, source, bank, now))
                for key, window in current.items():
                    state["windows"][key] = asdict(window)
                state["sources"][source] = {"lastSuccessAt": utc_now(), "lastError": None}
            except (OSError, ValueError, subprocess.SubprocessError, WatchError) as error:
                # Reader errors are deliberately sanitized before they reach here.
                message = str(error) if isinstance(error, WatchError) else f"{source} meter read failed"
                record_source_error(state, source, message, now)
                if isinstance(error, WatchError) and error.retry_after is not None:
                    state["sources"][source]["nextCheckAt"] = time.time() + error.retry_after
        try:
            if check_announcements(state, now):
                state["sources"]["announcements"] = {"lastSuccessAt": state["announcements"]["lastSuccessAt"], "lastError": None}
        except (OSError, ValueError, ET.ParseError, WatchError):
            record_source_error(state, "announcements", "official changelog unavailable", now)
        try:
            if check_reset_forecast(state, now):
                state["sources"]["resetbeacon"] = {"lastSuccessAt": utc_now(), "lastError": None}
        except (OSError, ValueError, WatchError) as error:
            state["resetForecast"]["snapshot"] = None
            reason = str(error) if isinstance(error, WatchError) else "invalid forecast response"
            record_source_error(state, "resetbeacon", f"third-party reset forecast unavailable ({reason})", now)
            if isinstance(error, WatchError) and error.retry_after is not None:
                state["resetForecast"]["nextCheckAt"] = time.time() + max(FORECAST_CHECK_SECONDS, error.retry_after)
        for source, status in list(state["sources"].items()):
            if status.get("lastError"):
                record_source_error(state, source, status["lastError"], now)
        state["lastCheckedAt"] = utc_now()
        # Save events and baselines together before any delivery, including failed sends.
        save_state(path, state)
        try:
            errors = deliver_pending(state, path, fresh_grants)
        except (OSError, ValueError, WatchError):
            errors = ["notification configuration unavailable; alerts remain queued"]
        errors += [f"{key}: {value['lastError']}" for key, value in state["sources"].items() if value.get("lastError")]
        state["lastError"] = "; ".join(errors) or None
        save_state(path, state)
        if errors:
            append_log(directory, state["lastError"])
            print(state["lastError"], file=sys.stderr)
        print(format_windows(deserialize_windows(state["windows"])))
        return int(bool(errors))


def show_status(as_json: bool) -> int:
    state = load_state(state_directory() / "state.json")
    forecast = state.get("resetForecast", {}).get("snapshot")
    if (not forecast_is_current(forecast, time.time())
            or state["sources"].get("resetbeacon", {}).get("lastError")):
        forecast = None
        if "resetForecast" in state:
            state["resetForecast"]["snapshot"] = None
    if as_json:
        print(json.dumps(state, indent=2, sort_keys=True))
    else:
        print(format_windows(deserialize_windows(state["windows"])))
        print(f"Last checked: {state.get('lastCheckedAt', 'never')}")
        print(f"Pending notifications: {len(state['pending'])}")
        if forecast is not None:
            print(f"ResetBeacon: {forecast['h24']}% within 24h; {forecast['h48']}% within 48h (extra resets)")
            print(forecast_message(forecast))
        else:
            print("ResetBeacon: no current forecast")
        for provider, bank in state.get("resetBanks", {}).items():
            count = bank.get("availableCount")
            print(f"{provider.title()} banked resets: {count if count is not None else 'unknown'}")
            if bank.get("reason"):
                print(f"  Expiry coverage: {bank['reason']}")
            for grant in bank.get("grants", {}).values():
                expiry = reset_time(grant['expires_at']) if grant['expires_at'] is not None else "not supplied"
                print(f"  {grant['remaining']} unused; expiry: {expiry}")
        config = load_ntfy_config()
        print(f"iPhone ntfy: {'enabled' if config and config.enabled else 'disabled'}")
        if state.get("lastError"):
            print(f"Last error: {state['lastError']}")
    return int(bool(state.get("lastError")))


def send_current_usage() -> int:
    config = load_ntfy_config()
    if config is None or not config.enabled:
        raise WatchError("ntfy iPhone publishing is not enabled")
    windows = codex_windows(read_account_rate_limits())
    windows.update(claude_windows(read_claude_usage()))
    message = format_windows(windows)
    publish_ntfy(config, title="Codex and Claude usage", message=message)
    print(message)
    return 0


def test_notification() -> int:
    title = "Codex and Claude limit watcher"
    message = "Test successful. Continuous Codex and Claude reset monitoring is configured."
    config = load_ntfy_config()
    if config and config.enabled:
        publish_ntfy(config, title=title, message=message)
    notify_macos(title, message)
    print("Test notification sent to all enabled channels.")
    return 0


def parser() -> argparse.ArgumentParser:
    root = argparse.ArgumentParser(description="Continuously watch Codex and Claude allowance resets.")
    commands = root.add_subparsers(dest="command", required=True)
    commands.add_parser("check", help="read account meters, reset news and forecasts, then retry delivery")
    status = commands.add_parser("status", help="show saved metadata without polling")
    status.add_argument("--json", action="store_true")
    configure = commands.add_parser("configure-ntfy", help="create a private ntfy configuration")
    configure.add_argument("--base-url", default="https://ntfy.sh")
    configure.add_argument("--topic")
    configure.add_argument("--replace", action="store_true")
    commands.add_parser("enable-ntfy", help="enable ntfy publishing")
    commands.add_parser("send-current", help="send both live account meters to ntfy")
    commands.add_parser("test-notification", help="test all enabled notification channels")
    return root


def main(argv: list[str] | None = None) -> int:
    arguments = parser().parse_args(argv)
    try:
        if arguments.command == "check":
            return check_once()
        if arguments.command == "status":
            return show_status(arguments.json)
        if arguments.command == "configure-ntfy":
            return configure_ntfy(arguments.base_url, arguments.topic, arguments.replace)
        if arguments.command == "enable-ntfy":
            return enable_ntfy()
        if arguments.command == "send-current":
            return send_current_usage()
        if arguments.command == "test-notification":
            return test_notification()
    except (OSError, subprocess.SubprocessError, WatchError) as error:
        message = str(error) if isinstance(error, WatchError) else "local operation failed"
        print(f"codex-limit-watch: {message}", file=sys.stderr)
        return 1
    raise AssertionError("unhandled command")


if __name__ == "__main__":
    raise SystemExit(main())
