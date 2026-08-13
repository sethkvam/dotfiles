#!/usr/bin/env python3
"""Poll Codex's local account meter and notify when weekly usage resets.

The CLI is the module's external interface. Extension seams, data contracts,
privacy invariants, and validation requirements are documented in
``_docs/codex-limit-watch.md``.
"""

from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
import fcntl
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
import time
from typing import Any
from urllib import error as url_error
from urllib import parse as url_parse
from urllib import request as url_request


WEEKLY_WINDOW_MINUTES = 7 * 24 * 60
STATE_VERSION = 1
APP_SERVER_TIMEOUT_SECONDS = 20.0
MAIN_LIMIT_ID = "codex"
NTFY_TOPIC_PATTERN = re.compile(r"[-_A-Za-z0-9]{1,64}\Z")
LAUNCH_AGENT_LABEL = "com.kvams.codex-limit-watch"
COMPLETION_REASON = "main_weekly_usage_drop_delivered"


class WatchError(RuntimeError):
    """A failure that should be visible without discarding the last baseline."""


@dataclass(frozen=True)
class WeeklyWindow:
    limit_id: str
    used_percent: int
    resets_at: int | None
    window_duration_mins: int


@dataclass(frozen=True)
class ResetTransition:
    limit_id: str
    previous_used_percent: int
    current_used_percent: int
    previous_resets_at: int | None
    current_resets_at: int | None


@dataclass(frozen=True)
class NtfyConfig:
    base_url: str
    topic: str
    access_token: str | None = None
    enabled: bool = False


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
        return {"version": STATE_VERSION, "weeklyWindows": {}}
    try:
        state = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise WatchError(f"cannot read state: {error}") from error
    if state.get("version") != STATE_VERSION:
        version = state.get("version")
        raise WatchError(
            f"unsupported state version {version!r}; expected {STATE_VERSION}"
        )
    if not isinstance(state.get("weeklyWindows"), dict):
        raise WatchError("state weeklyWindows value is invalid")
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
    stderr_buffer = b""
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
                    stderr_buffer = (stderr_buffer + chunk)[-8192:]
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
                            detail = message["error"]
                            raise WatchError(
                                f"Codex app-server initialize failed: {detail}"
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
                            detail = message["error"]
                            raise WatchError(f"Codex rate-limit read failed: {detail}")
                        result = message.get("result")
                        if not isinstance(result, dict):
                            raise WatchError("Codex rate-limit response is invalid")
                        return result

            if process.poll() is not None and not stdout_buffer:
                break

        detail = stderr_buffer.decode(errors="replace").strip()
        suffix = f": {detail}" if detail else ""
        raise WatchError(f"timed out reading the Codex account meter{suffix}")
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


def weekly_windows(payload: dict[str, Any]) -> dict[str, WeeklyWindow]:
    buckets = payload.get("rateLimitsByLimitId")
    if not isinstance(buckets, dict):
        fallback = payload.get("rateLimits")
        buckets = {MAIN_LIMIT_ID: fallback} if isinstance(fallback, dict) else {}

    result: dict[str, WeeklyWindow] = {}
    for bucket_key, bucket in buckets.items():
        if not isinstance(bucket, dict):
            continue
        primary = bucket.get("primary")
        if not isinstance(primary, dict):
            continue
        if primary.get("windowDurationMins") != WEEKLY_WINDOW_MINUTES:
            continue
        used_percent = primary.get("usedPercent")
        if not isinstance(used_percent, int) or isinstance(used_percent, bool):
            continue
        resets_at = primary.get("resetsAt")
        if resets_at is not None and (
            not isinstance(resets_at, int) or isinstance(resets_at, bool)
        ):
            continue
        limit_id = bucket.get("limitId") or bucket_key
        if not isinstance(limit_id, str):
            continue
        result[limit_id] = WeeklyWindow(
            limit_id=limit_id,
            used_percent=used_percent,
            resets_at=resets_at,
            window_duration_mins=WEEKLY_WINDOW_MINUTES,
        )
    return result


def deserialize_windows(raw: Any) -> dict[str, WeeklyWindow]:
    if not isinstance(raw, dict):
        return {}
    result: dict[str, WeeklyWindow] = {}
    for limit_id, item in raw.items():
        if not isinstance(limit_id, str) or not isinstance(item, dict):
            continue
        try:
            result[limit_id] = WeeklyWindow(
                limit_id=limit_id,
                used_percent=int(item["used_percent"]),
                resets_at=(
                    int(item["resets_at"])
                    if item.get("resets_at") is not None
                    else None
                ),
                window_duration_mins=int(item["window_duration_mins"]),
            )
        except (KeyError, TypeError, ValueError):
            continue
    return result


def detect_resets(
    previous: dict[str, WeeklyWindow], current: dict[str, WeeklyWindow]
) -> list[ResetTransition]:
    transitions: list[ResetTransition] = []
    for limit_id in (MAIN_LIMIT_ID,):
        current_window = current.get(limit_id)
        previous_window = previous.get(limit_id)
        if current_window is None or previous_window is None:
            continue
        if current_window.used_percent >= previous_window.used_percent:
            continue
        transitions.append(
            ResetTransition(
                limit_id=limit_id,
                previous_used_percent=previous_window.used_percent,
                current_used_percent=current_window.used_percent,
                previous_resets_at=previous_window.resets_at,
                current_resets_at=current_window.resets_at,
            )
        )
    return transitions


def notification_message(transition: ResetTransition, test: bool = False) -> str:
    prefix = "Test successful. " if test else ""
    return (
        prefix
        + "Weekly Codex usage reset detected: "
        + f"{transition.previous_used_percent}% used to "
        + f"{transition.current_used_percent}% used."
    )


def notify_ntfy(
    config: NtfyConfig, transition: ResetTransition, test: bool = False
) -> None:
    publish_ntfy(
        config,
        title="Codex weekly limit reset",
        message=notification_message(transition, test=test),
        priority="high",
        tags="tada,computer",
    )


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
        with url_request.urlopen(request, timeout=10) as response:
            if response.status < 200 or response.status >= 300:
                raise WatchError(f"ntfy publish failed with HTTP {response.status}")
    except url_error.HTTPError as error:
        raise WatchError(f"ntfy publish failed with HTTP {error.code}") from error
    except url_error.URLError as error:
        raise WatchError(
            "ntfy publish failed because the server is unavailable"
        ) from error


def send_current_usage() -> int:
    config = load_ntfy_config()
    if config is None or not config.enabled:
        raise WatchError("ntfy iPhone publishing is not enabled")
    windows = weekly_windows(read_account_rate_limits())
    current = windows.get(MAIN_LIMIT_ID)
    if current is None:
        raise WatchError("the main weekly Codex rate-limit bucket is unavailable")
    message = f"Current weekly Codex usage: {current.used_percent}% used."
    publish_ntfy(
        config,
        title="Codex weekly usage",
        message=message,
        tags="chart_with_upwards_trend,computer",
    )
    print(message)
    return 0


def request_launch_agent_stop() -> None:
    target = f"gui/{os.getuid()}/{LAUNCH_AGENT_LABEL}"
    result = subprocess.run(
        ["/bin/launchctl", "bootout", target],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    if result.returncode != 0:
        detail = result.stderr.strip() or f"exit {result.returncode}"
        raise WatchError(f"LaunchAgent auto-stop failed: {detail}")


def notify_macos(transition: ResetTransition, test: bool = False) -> None:
    message = notification_message(transition, test=test)
    script = (
        'display notification "' + message.replace('"', '\\"') + '" '
        'with title "Codex weekly limit reset" sound name "Glass"'
    )
    result = subprocess.run(
        ["/usr/bin/osascript", "-e", script],
        capture_output=True,
        text=True,
        timeout=10,
        check=False,
    )
    if result.returncode != 0:
        detail = result.stderr.strip() or f"exit {result.returncode}"
        raise WatchError(f"macOS notification failed: {detail}")


def notify(transitions: list[ResetTransition], test: bool = False) -> None:
    main = next(
        (
            transition
            for transition in transitions
            if transition.limit_id == MAIN_LIMIT_ID
        ),
        transitions[0],
    )
    ntfy_config = load_ntfy_config()
    if ntfy_config and ntfy_config.enabled:
        notify_ntfy(ntfy_config, main, test=test)
    notify_macos(main, test=test)


def format_windows(windows: dict[str, WeeklyWindow]) -> str:
    if not windows:
        return "no weekly Codex rate-limit bucket found"
    parts = []
    for limit_id, window in sorted(windows.items()):
        reset = (
            datetime.fromtimestamp(window.resets_at, timezone.utc)
            .astimezone()
            .isoformat(timespec="minutes")
            if window.resets_at is not None
            else "unknown"
        )
        parts.append(
            f"{limit_id}: {window.used_percent}% used, scheduled reset {reset}"
        )
    return "; ".join(parts)


def check_once(stop_after_reset: bool = False) -> int:
    directory = prepare_state_directory()
    lock_path = directory / "watch.lock"
    lock_descriptor = os.open(lock_path, os.O_WRONLY | os.O_CREAT, 0o600)
    with os.fdopen(lock_descriptor, "w", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0

        state_path = directory / "state.json"
        state = load_state(state_path)
        previous = deserialize_windows(state.get("weeklyWindows"))

        if stop_after_reset and state.get("watchCompletedAt"):
            try:
                state["lastCheckedAt"] = utc_now()
                state["lastError"] = None
                save_state(state_path, state)
                request_launch_agent_stop()
            except (OSError, subprocess.SubprocessError, WatchError) as error:
                state["lastError"] = str(error)
                save_state(state_path, state)
                append_log(directory, f"auto-stop retry failed: {error}")
                print(f"codex-limit-watch: ERROR: {error}", file=sys.stderr)
                return 1
            print("Watch already completed; LaunchAgent unloaded.")
            return 0

        try:
            current = weekly_windows(read_account_rate_limits())
            if MAIN_LIMIT_ID not in current:
                raise WatchError(
                    "the main weekly Codex rate-limit bucket is unavailable"
                )
            transitions = detect_resets(previous, current)
            if transitions:
                notify(transitions)
            state.update(
                {
                    "version": STATE_VERSION,
                    "lastCheckedAt": utc_now(),
                    "lastError": None,
                    "weeklyWindows": {
                        limit_id: asdict(window) for limit_id, window in current.items()
                    },
                }
            )
            if transitions:
                state["lastNotifiedAt"] = utc_now()
                state["lastTransitions"] = [
                    asdict(transition) for transition in transitions
                ]
                if stop_after_reset:
                    state["watchCompletedAt"] = utc_now()
                    state["completionReason"] = COMPLETION_REASON
                append_log(directory, f"reset detected: {format_windows(current)}")
            save_state(state_path, state)
            if transitions and stop_after_reset:
                append_log(directory, "one-shot watch complete; unloading LaunchAgent")
                request_launch_agent_stop()
        except (OSError, subprocess.SubprocessError, WatchError) as error:
            state["lastCheckedAt"] = utc_now()
            state["lastError"] = str(error)
            save_state(state_path, state)
            append_log(directory, f"check failed: {error}")
            print(f"codex-limit-watch: ERROR: {error}", file=sys.stderr)
            return 1

        if transitions:
            prefix = "Reset detected"
        elif not previous:
            prefix = "Baseline saved"
        else:
            prefix = "OK"
        print(f"{prefix}: {format_windows(current)}")
        return 0


def rearm() -> int:
    directory = prepare_state_directory()
    lock_path = directory / "watch.lock"
    lock_descriptor = os.open(lock_path, os.O_WRONLY | os.O_CREAT, 0o600)
    with os.fdopen(lock_descriptor, "w", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise WatchError("cannot rearm while another watcher check is running")

        state_path = directory / "state.json"
        state = load_state(state_path)
        current = weekly_windows(read_account_rate_limits())
        if MAIN_LIMIT_ID not in current:
            raise WatchError("the main weekly Codex rate-limit bucket is unavailable")
        for key in ("watchCompletedAt", "completionReason"):
            state.pop(key, None)
        state.update(
            {
                "version": STATE_VERSION,
                "lastCheckedAt": utc_now(),
                "lastError": None,
                "rearmedAt": utc_now(),
                "weeklyWindows": {
                    limit_id: asdict(window) for limit_id, window in current.items()
                },
            }
        )
        save_state(state_path, state)
    print(f"One-shot watch rearmed: {format_windows(current)}")
    print("Bootstrap the LaunchAgent to resume one-minute polling.")
    return 0


def show_status(as_json: bool) -> int:
    path = state_directory() / "state.json"
    state = load_state(path)
    if as_json:
        print(json.dumps(state, indent=2, sort_keys=True))
        return 0
    windows = deserialize_windows(state.get("weeklyWindows"))
    print(format_windows(windows))
    print(f"Last checked: {state.get('lastCheckedAt', 'never')}")
    if state.get("lastNotifiedAt"):
        print(f"Last notified: {state['lastNotifiedAt']}")
    if state.get("watchCompletedAt"):
        print(f"One-shot watch completed: {state['watchCompletedAt']}")
    if state.get("lastError"):
        print(f"Last error: {state['lastError']}")
        return 1
    ntfy_config = load_ntfy_config()
    if ntfy_config is None:
        ntfy_status = "not configured"
    elif ntfy_config.enabled:
        ntfy_status = "enabled"
    else:
        ntfy_status = "pending privacy approval"
    print(f"iPhone ntfy: {ntfy_status}")
    return 0


def test_notification() -> int:
    notify(
        [
            ResetTransition(
                limit_id=MAIN_LIMIT_ID,
                previous_used_percent=46,
                current_used_percent=0,
                previous_resets_at=None,
                current_resets_at=None,
            )
        ],
        test=True,
    )
    ntfy_config = load_ntfy_config()
    channels = "macOS and ntfy" if ntfy_config and ntfy_config.enabled else "macOS"
    print(f"Test notification sent to {channels}.")
    return 0


def parser() -> argparse.ArgumentParser:
    root = argparse.ArgumentParser(
        description="Watch the authenticated Codex weekly account meter for a reset."
    )
    commands = root.add_subparsers(dest="command", required=True)
    check = commands.add_parser(
        "check", help="poll once, save the baseline, and notify on a drop"
    )
    check.add_argument(
        "--stop-after-reset",
        action="store_true",
        help="unload the LaunchAgent after the first delivered reset alert",
    )
    status = commands.add_parser("status", help="show the last saved meter state")
    status.add_argument(
        "--json", action="store_true", help="emit the metadata-only state"
    )
    configure = commands.add_parser(
        "configure-ntfy", help="create a private local ntfy topic configuration"
    )
    configure.add_argument(
        "--base-url", default="https://ntfy.sh", help="HTTPS ntfy server URL"
    )
    configure.add_argument(
        "--topic", help="topic name; omitted generates a 128-bit random topic"
    )
    configure.add_argument(
        "--replace", action="store_true", help="replace an existing ntfy config"
    )
    commands.add_parser(
        "enable-ntfy", help="enable ntfy publishing after privacy approval"
    )
    commands.add_parser(
        "send-current", help="send the live weekly Codex usage to ntfy"
    )
    commands.add_parser(
        "rearm", help="clear one-shot completion and save a fresh live baseline"
    )
    commands.add_parser(
        "test-notification", help="test all configured notification channels"
    )
    return root


def main(argv: list[str] | None = None) -> int:
    arguments = parser().parse_args(argv)
    if arguments.command == "check":
        return check_once(arguments.stop_after_reset)
    if arguments.command == "status":
        return show_status(arguments.json)
    if arguments.command == "configure-ntfy":
        return configure_ntfy(arguments.base_url, arguments.topic, arguments.replace)
    if arguments.command == "enable-ntfy":
        return enable_ntfy()
    if arguments.command == "send-current":
        return send_current_usage()
    if arguments.command == "rearm":
        return rearm()
    if arguments.command == "test-notification":
        return test_notification()
    raise AssertionError(f"unhandled command: {arguments.command}")


if __name__ == "__main__":
    raise SystemExit(main())
