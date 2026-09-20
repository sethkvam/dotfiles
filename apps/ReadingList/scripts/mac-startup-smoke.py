#!/usr/bin/env python3
"""Start the real Mac client over a stale socket, using a disposable demo only."""
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import tempfile
import time
import uuid

app = Path(sys.argv[1]).resolve()
root = Path(tempfile.mkdtemp(prefix="later-startup-", dir="/tmp"))
started = time.monotonic()
try:
    # A crashed collector leaves this pathname, but no listener.
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as stale:
        stale.bind(str(root / "library.sock"))
    subprocess.run(["open", "-n", str(app), "--args", "--demo", "--root", str(root)], check=True)
    deadline = started + 20
    while True:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
                conn.settimeout(2)
                conn.connect(str(root / "library.sock"))
                conn.sendall(json.dumps(dict(command="snapshot", requestID=str(uuid.uuid4()))).encode() + b"\n")
                data = b""
                while b"\n" not in data:
                    chunk = conn.recv(65536)
                    if not chunk:
                        raise ConnectionError("Collector disconnected")
                    data += chunk
                reply = json.loads(data)
            assert reply["accountID"] == "demo" and not reply.get("error")
            assert len(reply["items"]) == 7
            break
        except (OSError, ConnectionError):
            if time.monotonic() >= deadline:
                raise RuntimeError("Client did not recover the stale collector socket")
            time.sleep(0.1)
    print(f"PASS real Mac client starts collector over stale socket ({time.monotonic() - started:.2f}s)")
finally:
    # Only processes with this randomly created synthetic root are ours.
    processes = subprocess.check_output(["ps", "-axo", "pid=,command="], text=True)
    for line in processes.splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) == 2 and f"--root {root}" in parts[1] and str(app) in parts[1]:
            try:
                os.kill(int(parts[0]), signal.SIGTERM)
            except ProcessLookupError:
                pass
    # Keep the disposable fixture for a failed-startup investigation, like collector-smoke.
