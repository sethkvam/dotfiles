"""Private web portal for codex-limit-watch: Horizon, Settings and Pocket.

`codex-limit-watch serve` runs this on 127.0.0.1. All rules logic lives in the
watcher module, which is passed in, so previews use the same would_send() and
upcoming() as delivery. Access control mirrors Later's web server: local hosts
only, plus exact `tailscale serve` origins that carry the configured login.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import parse_qs, urlsplit

WEB = Path(__file__).resolve().parent / "web"
DEFAULT_PORT = 8779
MAX_BODY = 64 * 1024
TEST_INTERVAL = 10.0
LOG_LIMIT = 1_000_000
PAGES = {"/": "index.html", "/settings": "index.html"}
ASSETS = {
    "/static/portal.css": ("portal.css", "text/css; charset=utf-8"),
    "/static/core.js": ("core.js", "text/javascript; charset=utf-8"),
    "/static/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/static/horizon.js": ("horizon.js", "text/javascript; charset=utf-8"),
    "/static/settings.js": ("settings.js", "text/javascript; charset=utf-8"),
    "/static/pocket.js": ("pocket.js", "text/javascript; charset=utf-8"),
}
SOURCES = (
    ("codex", "Codex meter", "Codex app-server · every minute"),
    ("claude", "Claude meter", "OAuth usage endpoint · every minute"),
    ("announcements", "OpenAI changelog", "Official RSS · hourly"),
    ("resetbeacon", "ResetBeacon", "Public forecast · every 15 min"),
)
SOURCE_IDS = {source_id for source_id, _, _ in SOURCES}
SECURITY_HEADERS = {
    # Inline style attributes position timeline marks; scripts stay same-origin only.
    "Content-Security-Policy": ("default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
                                "img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; "
                                "base-uri 'none'; form-action 'none'"),
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
}


def mask_topic(topic: str) -> str:
    """Enough to recognize the destination; the shared-secret topic itself never leaves."""
    keep = 12 if topic.startswith("codex-reset-") and len(topic) > 20 else 2
    return f"{topic[:keep]}••••••••{topic[-4:]}" if len(topic) > keep + 6 else "••••••••"


class Portal:
    def __init__(self, watch: Any, port: int, origins: tuple[str, ...] = (), tailscale_user: str | None = None):
        self.watch = watch
        self.proxy_origins = set(origins)
        self.tailscale_user = tailscale_user
        self.set_port(port)
        self.test_lock = threading.Lock()
        self.last_test = -TEST_INTERVAL

    def set_port(self, port: int) -> None:
        self.port = port
        self.local_origins = {f"http://127.0.0.1:{port}", f"http://localhost:{port}"}

    # ---- data ----
    def directory(self) -> Path:
        return self.watch.state_directory()

    def state(self) -> dict[str, Any]:
        return self.watch.load_state(self.directory() / "state.json")

    def log(self, message: str) -> None:
        directory = self.directory()
        path = directory / "portal.log"
        try:
            if path.exists() and path.stat().st_size > LOG_LIMIT:
                os.replace(path, directory / "portal.log.1")
            descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
            with os.fdopen(descriptor, "a", encoding="utf-8") as handle:
                handle.write(f"{self.watch.utc_now()} {message}\n")
        except OSError:
            pass  # Logging must never break a response.

    def recent_log_errors(self, now: float) -> dict[str, int]:
        """Failed reads per source in the last hour, from the watcher's own log."""
        counts: dict[str, int] = {}
        try:
            with open(self.directory() / "watch.log", "rb") as handle:
                handle.seek(0, os.SEEK_END)
                handle.seek(max(0, handle.tell() - 65536))
                lines = handle.read().decode("utf-8", "replace").splitlines()[1:]
        except OSError:
            return counts
        for line in lines:
            stamp, _, message = line.partition(" ")
            try:
                when = self.watch.datetime.fromisoformat(stamp).timestamp()
            except ValueError:
                continue
            if now - when > 3600:
                continue
            for part in message.split("; "):
                source = part.split(":", 1)[0]
                if source in SOURCE_IDS:
                    counts[source] = counts.get(source, 0) + 1
        return counts

    def state_payload(self) -> dict[str, Any]:
        watch = self.watch
        now = time.time()
        state = self.state()
        rules, rules_error = watch.effective_rules()
        delay = rules["rules"]["health"]["afterMinutes"] * 60
        recent = self.recent_log_errors(now)
        sources = []
        for source_id, name, how in SOURCES:
            saved = state.get("sources", {}).get(source_id, {})
            error, since = saved.get("lastError"), saved.get("errorSince")
            if error:
                status = "down" if since and now - since >= delay else "warn"
            else:
                status = "warn" if recent.get(source_id) else "ok"
            sources.append({"id": source_id, "name": name, "how": how, "status": status,
                            "lastSuccessAt": saved.get("lastSuccessAt"), "lastError": error,
                            "errorSince": since if error else None, "recentErrors": recent.get(source_id, 0)})
        windows = [{"id": key, "label": watch.WINDOW_LABELS[key], "usedPercent": window.used_percent,
                    "resetsAt": window.resets_at, "durationMins": window.window_duration_mins}
                   for key, window in sorted(watch.deserialize_windows(state.get("windows", {})).items(),
                                             key=lambda item: list(watch.WINDOW_LABELS).index(item[0]))]
        banks = {}
        for provider, bank in state.get("resetBanks", {}).items():
            reminders = bank.get("reminders", {})
            banks[provider] = {
                "availableCount": bank.get("availableCount"), "complete": bank.get("complete"),
                "reason": bank.get("reason"), "checkedAt": bank.get("checkedAt"),
                "grants": sorted(({"id": key[:8], "expiresAt": grant.get("expires_at"),
                                   "remaining": grant.get("remaining"),
                                   "remindersSent": reminders.get(key, {}).get("thresholds", [])}
                                  for key, grant in (bank.get("grants") or {}).items()),
                                 key=lambda grant: grant["expiresAt"] or 0),
            }
        try:
            config = watch.load_ntfy_config()
            ntfy = ({"configured": True, "approved": config.enabled, "server": urlsplit(config.base_url).netloc,
                     "topic": mask_topic(config.topic)} if config else {"configured": False, "approved": False})
        except (OSError, watch.WatchError):
            ntfy = {"configured": True, "approved": False, "error": "ntfy configuration is unreadable"}
        snapshot = state.get("resetForecast", {}).get("snapshot")
        forecast = None
        if watch.forecast_is_current(snapshot, now) and not state.get("sources", {}).get("resetbeacon", {}).get("lastError"):
            forecast = {key: snapshot[key] for key in ("h24", "h48", "validUntil", "headline")}
        return {
            "now": now, "lastCheckedAt": state.get("lastCheckedAt"), "lastNotifiedAt": state.get("lastNotifiedAt"),
            "lastError": state.get("lastError"), "rulesError": rules_error, "windows": windows, "banks": banks,
            "sources": sources, "forecast": forecast,
            "pending": [{"title": event.get("title"), "rule": event.get("rule"), "holdUntil": event.get("holdUntil"),
                         "delivered": event.get("delivered", [])} for event in state.get("pending", [])],
            "delivery": {"ntfy": ntfy, "mac": {"sound": "Glass"}},
        }

    def rules_payload(self) -> dict[str, Any]:
        rules, error = self.watch.effective_rules()
        return {"rules": rules, "rulesError": error, "catalog": self.watch.RULE_CATALOG,
                "options": {"thresholds": [[seconds, label] for seconds, label in self.watch.EXPIRY_REMINDERS],
                            "minShiftSeconds": list(self.watch.SHIFT_OPTIONS),
                            "cooldownHours": list(self.watch.COOLDOWN_OPTIONS),
                            "afterMinutes": list(self.watch.HEALTH_DELAY_OPTIONS),
                            "windows": self.watch.WINDOW_LABELS}}

    def history(self, days: int) -> list[dict[str, Any]]:
        return self.watch.read_deliveries(self.directory(), time.time() - days * 86400)

    def upcoming(self, rules: dict[str, Any]) -> list[dict[str, Any]]:
        return self.watch.upcoming(self.state(), rules, time.time())

    def preview(self, draft: Any) -> dict[str, Any]:
        watch = self.watch
        if not isinstance(draft, dict):
            raise watch.WatchError("draft rules must be an object")
        rules = watch.validate_rules({**draft, "revision": 0})
        records = self.history(7)
        by_rule = {rule_id: {"actual": 0, "wouldSend": 0} for rule_id in watch.RULE_IDS}
        flags = []
        for record in records:
            send = watch.would_send(record, rules)
            flags.append({"id": record.get("id"), "wouldSend": send})
            counts = by_rule.get(record.get("rule"))
            if counts is not None:
                counts["actual"] += record.get("status") == "sent"
                counts["wouldSend"] += send
        return {
            "counts": {"days": 7, "events": sum(1 for record in records if record.get("rule") in by_rule),
                       "sentActual": sum(item["actual"] for item in by_rule.values()),
                       "wouldSend": sum(item["wouldSend"] for item in by_rule.values()), "byRule": by_rule},
            "history": flags,
            "upcoming": self.upcoming(rules),
        }

    def send_test(self, rule_id: str | None) -> tuple[int, dict[str, Any], dict[str, str]]:
        with self.test_lock:
            wait = self.last_test + TEST_INTERVAL - time.monotonic()
            if wait > 0:
                return 429, {"error": "Wait a few seconds between tests."}, {"Retry-After": str(int(wait) + 1)}
            self.last_test = time.monotonic()
        if rule_id is not None and rule_id not in self.watch.RULE_CATALOG:
            return 400, {"error": "Unknown rule."}, {}
        try:
            return 200, self.watch.send_test(rule_id), {}
        except (OSError, self.watch.WatchError) as error:
            message = str(error) if isinstance(error, self.watch.WatchError) else "local delivery failed"
            return 502, {"error": message}, {}


class Handler(BaseHTTPRequestHandler):
    server_version = "limit-watch-portal"
    sys_version = ""

    @property
    def portal(self) -> Portal:
        return self.server.portal  # type: ignore[attr-defined]

    def log_message(self, format: str, *args: Any) -> None:
        # Only failures are worth keeping; never log query strings or bodies.
        return

    def valid_host(self) -> bool:
        hosts = self.headers.get_all("Host", [])
        if len(hosts) != 1:
            return False
        if hosts[0] in {urlsplit(origin).netloc for origin in self.portal.local_origins}:
            return True
        if hosts[0] in {urlsplit(origin).netloc for origin in self.portal.proxy_origins}:
            return self.headers.get_all("Tailscale-User-Login", []) == [self.portal.tailscale_user]
        return False

    def valid_origin(self, required: bool) -> bool:
        origins = self.headers.get_all("Origin", [])
        if not origins:
            return not required
        allowed = self.portal.local_origins | self.portal.proxy_origins
        return len(origins) == 1 and origins[0] in allowed and urlsplit(origins[0]).netloc == self.headers.get("Host")

    def reply(self, status: int, payload: Any, headers: dict[str, str] | None = None) -> None:
        body = json.dumps(payload, sort_keys=True).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for name, value in {**SECURITY_HEADERS, **(headers or {})}.items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body)
        if status >= 400 and status != 409:
            self.portal.log(f"{self.command} {urlsplit(self.path).path} {status}")

    def file(self, name: str, content_type: str) -> None:
        try:
            body = (WEB / name).read_bytes()
        except OSError:
            return self.reply(404, {"error": "Not found."})
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-cache")
        for header, value in SECURITY_HEADERS.items():
            self.send_header(header, value)
        self.end_headers()
        self.wfile.write(body)

    def body(self) -> Any:
        length = self.headers.get("Content-Length")
        if not length or not length.isdigit() or int(length) > MAX_BODY:
            raise self.portal.watch.WatchError("request body is missing or too large")
        try:
            return json.loads(self.rfile.read(int(length)))
        except ValueError:
            raise self.portal.watch.WatchError("request body must be JSON") from None

    def do_GET(self) -> None:  # noqa: N802 (http.server naming)
        if not self.valid_host() or not self.valid_origin(required=False):
            return self.reply(403, {"error": "Open the portal from this Mac or its private Tailscale address."})
        parts = urlsplit(self.path)
        path = parts.path
        try:
            if path in PAGES:
                return self.file(PAGES[path], "text/html; charset=utf-8")
            if path in ASSETS:
                return self.file(*ASSETS[path])
            if path == "/api/state":
                return self.reply(200, self.portal.state_payload())
            if path == "/api/rules":
                return self.reply(200, self.portal.rules_payload())
            if path == "/api/history":
                raw = parse_qs(parts.query).get("days", ["7"])[0]
                days = int(raw) if raw.isdigit() else 0
                if not 1 <= days <= 30:
                    return self.reply(400, {"error": "days must be 1 to 30."})
                return self.reply(200, {"items": self.portal.history(days)})
            if path == "/api/upcoming":
                return self.reply(200, {"items": self.portal.upcoming(self.portal.watch.effective_rules()[0])})
        except (OSError, self.portal.watch.WatchError) as error:
            return self.reply(500, {"error": str(error) if isinstance(error, self.portal.watch.WatchError) else "Read failed."})
        return self.reply(404, {"error": "Not found."})

    def writable(self) -> bool:
        return (self.valid_host() and self.valid_origin(required=True)
                and self.headers.get("Content-Type", "").split(";")[0].strip() == "application/json"
                and self.headers.get("X-Limit-Watch") == "1")

    def do_PUT(self) -> None:  # noqa: N802
        if not self.writable():
            return self.reply(403, {"error": "Use the portal page for changes."})
        if urlsplit(self.path).path != "/api/rules":
            return self.reply(404, {"error": "Not found."})
        watch = self.portal.watch
        try:
            document = self.body()
            if not isinstance(document, dict):
                raise watch.WatchError("rules must be a JSON object")
            saved = watch.save_rules(document, document.get("revision"))
        except watch.RevisionConflict:
            return self.reply(409, {**self.portal.rules_payload(),
                                    "error": "Rules changed elsewhere. Reloaded the latest version."})
        except (OSError, watch.WatchError) as error:
            return self.reply(400, {"error": str(error) if isinstance(error, watch.WatchError) else "Save failed."})
        self.portal.log(f"rules saved at revision {saved['revision']}")
        return self.reply(200, {**self.portal.rules_payload(), "rules": saved})

    def do_POST(self) -> None:  # noqa: N802
        if not self.writable():
            return self.reply(403, {"error": "Use the portal page for changes."})
        parts = urlsplit(self.path)
        watch = self.portal.watch
        if parts.path == "/api/preview":
            try:
                return self.reply(200, self.portal.preview(self.body()))
            except (OSError, watch.WatchError) as error:
                return self.reply(400, {"error": str(error) if isinstance(error, watch.WatchError) else "Preview failed."})
        if parts.path == "/api/test":
            rule = parse_qs(parts.query).get("rule", [None])[0] or None
            status, payload, headers = self.portal.send_test(rule)
            return self.reply(status, payload, headers)
        return self.reply(404, {"error": "Not found."})


def make_server(watch: Any, port: int, origins: tuple[str, ...] = (), tailscale_user: str | None = None) -> ThreadingHTTPServer:
    portal = Portal(watch, port, origins, tailscale_user)
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.daemon_threads = True
    server.portal = portal  # type: ignore[attr-defined]
    portal.set_port(server.server_address[1])  # Port 0 picks a free port in tests.
    return server


def portal_settings(watch: Any, arguments: Any) -> tuple[int, tuple[str, ...], str | None]:
    """CLI flags win; otherwise the local, untracked portal.json supplies proxy settings."""
    path = watch.rules_path().with_name("portal.json")
    saved: dict[str, Any] = {}
    if path.exists() or path.is_symlink():
        saved = watch.read_private_json(path, "portal.json")
        if not isinstance(saved, dict) or set(saved) - {"port", "allowedOrigins", "tailscaleUser"}:
            raise watch.WatchError("portal.json may hold only port, allowedOrigins and tailscaleUser")
    port = arguments.port or saved.get("port") or DEFAULT_PORT
    origins = tuple(arguments.allowed_origin or saved.get("allowedOrigins") or ())
    user = arguments.tailscale_user or saved.get("tailscaleUser")
    if not isinstance(port, int) or isinstance(port, bool) or not 1024 <= port <= 65535:
        raise watch.WatchError("port must be 1024-65535")
    if origins and not user:
        raise watch.WatchError("allowed origins require a Tailscale login")
    for origin in origins:
        parsed = urlsplit(origin) if isinstance(origin, str) else None
        if (not parsed or parsed.scheme != "https" or not (parsed.hostname or "").endswith(".ts.net")
                or parsed.path or parsed.query or parsed.fragment):
            raise watch.WatchError("allowed origins must be exact private HTTPS .ts.net origins")
    if user is not None and (not isinstance(user, str) or not user or any(ord(c) < 33 or ord(c) > 126 for c in user)):
        raise watch.WatchError("the Tailscale login must be exact ASCII without spaces")
    return port, origins, user


def main(watch: Any, arguments: Any) -> int:
    port, origins, user = portal_settings(watch, arguments)
    server = make_server(watch, port, origins, user)
    server.portal.log(f"portal listening on 127.0.0.1:{port}; {len(origins)} proxy origin(s)")  # type: ignore[attr-defined]
    print(f"Limit watch portal: http://127.0.0.1:{port}/", flush=True)
    for origin in origins:
        print(f"Limit watch portal: {origin}/ · Tailscale login required", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit("Run through `codex-limit-watch serve`.")
