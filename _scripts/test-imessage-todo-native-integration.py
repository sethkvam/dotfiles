#!/usr/bin/env python3
"""Run the actual Swift client against temporary FastAPI/SQLite, then restart both.

Requires the explicitly installed locked app runtime and Xcode. No personal data,
Tailscale configuration, certificate trust changes, or external requests.
"""
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
def main():
    # Repository unittest discovery may import this runner without the optional
    # web runtime. Its explicit entry point owns those dependencies and Xcode.
    sys.path.insert(0, str(ROOT / "STOWED/agents/.local/share/imessage-todo"))
    from app import create_app
    from inbox import Inbox
    import uvicorn

    started = time.monotonic()
    environment = os.environ.copy()
    environment.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    environment.setdefault("CLANG_MODULE_CACHE_PATH", "/tmp/inbox-clang-cache")
    environment.setdefault("SWIFTPM_MODULECACHE_OVERRIDE", "/tmp/inbox-swift-cache")
    build = environment.get("INBOX_SWIFT_BUILD", "/tmp/inbox-swift-check")
    command = ["swift", "test", "--disable-sandbox", "--package-path", str(ROOT / "apps/Inbox"),
               "--scratch-path", build, "--filter", "NativeHTTPIntegrationTests"]
    with tempfile.TemporaryDirectory(prefix="inbox-native-http-") as temp:
        store = Inbox(Path(temp).resolve() / "host/inbox.sqlite3")
        store.initialize()
        environment["INBOX_FIXTURE_DEVICE"] = str(Path(temp) / "device")
        for phase in ("initial", "restart"):
            batch = time.monotonic()
            listener = socket.socket()
            listener.bind(("127.0.0.1", 0))
            environment["INBOX_FIXTURE_PORT"] = str(listener.getsockname()[1])
            environment["INBOX_FIXTURE_PHASE"] = phase
            config = dict(origin="https://inbox.fixture.test", owner_login="owner@fixture.test",
                          repositories=[], promotion_enabled=False)
            server = uvicorn.Server(uvicorn.Config(create_app(store, config), log_config=None,
                log_level="critical", access_log=False, proxy_headers=False))
            thread = threading.Thread(target=server.run, kwargs={"sockets": [listener]}, daemon=True)
            thread.start()
            try:
                deadline = time.monotonic() + 5
                while not server.started and time.monotonic() < deadline and thread.is_alive():
                    time.sleep(.02)
                if not server.started:
                    raise RuntimeError("Temporary fixture failed to start")
                subprocess.run(command, cwd=ROOT, env=environment, check=True, timeout=180)
            finally:
                server.should_exit = True
                thread.join(5)
                listener.close()
            if thread.is_alive():
                raise RuntimeError("Temporary fixture did not stop")
            print(f"Native HTTP {phase} passed in {time.monotonic() - batch:.2f}s", flush=True)
    print(f"Native HTTP integration passed in {time.monotonic() - started:.2f}s")


if __name__ == "__main__":
    main()
