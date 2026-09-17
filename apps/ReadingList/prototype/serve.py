#!/usr/bin/env python3
"""THROWAWAY UI prototype. Run: python3 apps/ReadingList/prototype/serve.py."""
import os
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

if os.environ.get("NODE_ENV") == "production":
    raise SystemExit("This throwaway prototype is for local development only.")

root = Path(__file__).resolve().parent
port = int(os.environ.get("READING_PROTOTYPE_PORT", "8769"))
print(f"Reading UI prototype: http://127.0.0.1:{port}/?variant=A", flush=True)
ThreadingHTTPServer(("127.0.0.1", port), partial(SimpleHTTPRequestHandler, directory=root)).serve_forever()
