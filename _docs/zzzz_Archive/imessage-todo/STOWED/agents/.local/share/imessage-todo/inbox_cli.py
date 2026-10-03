"""Standard-library commands; web dependencies are installed only by app-setup."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import plistlib
import socket
import stat
import datetime as dt
import subprocess
import sys
import uuid

from inbox import Inbox, InboxError, default_path
from app_config import validate_config

SOURCE = Path(__file__).resolve().parent
RUNTIME = Path.home() / "Library/Application Support/imessage-todo/app-venv"
CONFIG = Path.home() / ".config/imessage-todo/app.json"
ACTIVATION = Path.home() / ".config/imessage-todo/capture-mode.json"
LABEL = "com.sethkvam.imessage-todo-inbox"
APP_PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"


def private_write(path, data):
    path = Path(path).expanduser()
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    if path.is_symlink():
        raise InboxError("Refusing a symlink output")
    tmp = path.with_name(path.name + "." + uuid.uuid4().hex + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)


def app_environment():
    return {"HOME": str(Path.home()), "PATH": APP_PATH, "LANG": "en_US.UTF-8"}


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if argv[:1] == ["migrate"]:
        import migration
        return migration.main(argv[1:])
    parser = argparse.ArgumentParser(prog="imessage-todo", description="Local SQLite inbox commands")
    sub = parser.add_subparsers(dest="command", required=True)
    add = sub.add_parser("add", aliases=["capture"], help="commit an approved manual item locally; capture additionally requires host cutover")
    add.add_argument("title", nargs="?")
    add.add_argument("--json-stdin", action="store_true", help="read capture JSON from stdin; avoids private command arguments")
    add.add_argument("--notes", default="")
    add.add_argument("--workflow", choices=["inbox", "explore", "implement"], default="inbox")
    add.add_argument("--label", action="append", default=[])
    add.add_argument("--url", action="append", default=[])
    add.add_argument("--request-id", help="reuse this UUID after an uncertain result")
    cutover = sub.add_parser("cutover", help="activate agent capture on this verified inbox host")
    cutover.add_argument("--migration-reviewed", action="store_true", required=True)
    cutover.add_argument("--devices-reviewed", action="store_true", required=True)
    release = sub.add_parser("recovery-release", help="release restored inbox publication hold after operator reconciliation")
    release.add_argument("--history-reconciled", action="store_true", required=True)
    release.add_argument("--writers-stopped", action="store_true", required=True)
    ls = sub.add_parser("list")
    ls.add_argument("--state", default="active", choices=["active", "done", "archived", "promoted", "all"])
    ls.add_argument("--workflow", default="")
    ls.add_argument("--search", default="")
    backup = sub.add_parser("backup")
    backup.add_argument("directory", type=Path)
    backup.add_argument("--keep", type=int, default=10)
    restore = sub.add_parser("restore")
    restore.add_argument("backup", type=Path)
    restore.add_argument("--writers-stopped", action="store_true", required=True)
    export = sub.add_parser("export")
    export.add_argument("path", type=Path)
    setup = sub.add_parser("app-setup", help="explicitly install locked web dependencies")
    setup.add_argument("--venv", type=Path, default=RUNTIME)
    for command in ("app", "app-config", "app-login"):
        p = sub.add_parser(command)
        p.add_argument("--config", type=Path, default=CONFIG)
        p.add_argument("--venv", type=Path, default=RUNTIME)
        if command == "app-config":
            p.add_argument("--origin", required=True)
            p.add_argument("--owner-login", required=True)
            p.add_argument("--port", type=int, default=8766)
            p.add_argument("--repository", action="append", default=[])
            p.add_argument("--enable-promotion", action="store_true")
        if command == "app-login":
            p.add_argument("--install", action="store_true", help="write and bootstrap the per-user LaunchAgent")
            p.add_argument("--output", type=Path, help="write a reviewable plist without activation")
    args = parser.parse_args(argv)
    store = Inbox(default_path())
    try:
        if args.command in {"add", "capture"}:
            if args.command == "capture":
                if ACTIVATION.is_symlink() or stat.S_IMODE(ACTIVATION.stat().st_mode) != 0o600:
                    raise InboxError("Capture activation must be a private regular file")
                activation = json.loads(ACTIVATION.read_text())
                if (activation.get("mode") != "local" or activation.get("host") != socket.gethostname()
                        or activation.get("inbox") != str(store.path) or not store.path.is_file()):
                    raise InboxError("This host has not activated this local inbox")
            if args.json_stdin:
                payload = json.loads(sys.stdin.read(262145))
                if not isinstance(payload, dict) or set(payload) - {"title", "notes", "workflow", "labels", "urls", "request_id"}:
                    raise InboxError("Invalid capture JSON")
                if "request_id" not in payload:
                    raise InboxError("JSON capture requires a stable request_id UUID")
            else:
                if not args.title:
                    raise InboxError("A title is required")
                payload = dict(title=args.title, notes=args.notes, workflow=args.workflow,
                               labels=args.label, urls=args.url, request_id=args.request_id or str(uuid.uuid4()))
            print(json.dumps(store.add(**payload)))
        elif args.command == "cutover":
            if not store.path.is_file():
                raise InboxError("Initialize and reconcile the inbox before activating capture")
            store.counts()
            backup = store.backup(store.path.parent / "backups")
            private_write(ACTIVATION, (json.dumps(dict(mode="local", host=socket.gethostname(),
                inbox=str(store.path), activated_at=dt.datetime.now(dt.timezone.utc).isoformat(),
                backup=str(backup)), indent=2) + "\n").encode())
            print(f"Local capture activated on {socket.gethostname()}: {ACTIVATION}")
        elif args.command == "recovery-release":
            # This is an explicit operator assertion after comparing preserved history.
            # Pending delivery states remain quarantined; this only permits new operations.
            with store._lock(".publish.lock"):
                with store.transaction() as connection:
                    connection.execute("DELETE FROM metadata WHERE key='restore_publication_hold'")
            print("Publication hold released; existing ambiguous deliveries still require reconciliation")
        elif args.command == "list":
            print(json.dumps(store.list_items(q=args.search, state=args.state, workflow=args.workflow)))
        elif args.command == "backup":
            print(store.backup(args.directory, keep=args.keep))
        elif args.command == "restore":
            print(json.dumps(store.restore(args.backup)))
        elif args.command == "export":
            store.export_json(args.path)
            print(f"Export saved: {args.path}")
        elif args.command == "app-setup":
            os.umask(0o077)
            subprocess.run([sys.executable, "-m", "venv", str(args.venv)], check=True)
            subprocess.run([str(args.venv / "bin/python"), "-m", "pip", "install", "--require-hashes", "-r", str(SOURCE / "requirements.lock")], check=True)
            print(f"Web runtime installed: {args.venv}")
        elif args.command == "app-config":
            config = validate_config(dict(origin=args.origin, owner_login=args.owner_login,
                port=args.port, repositories=args.repository, promotion_enabled=args.enable_promotion))
            if args.enable_promotion:
                if not args.repository:
                    raise InboxError("Configure a repository before enabling promotion")
                for repo in args.repository:
                    result = subprocess.run(["gh", "repo", "view", repo, "--json", "nameWithOwner"],
                        env=app_environment(), capture_output=True, timeout=30)
                    if result.returncode:
                        raise InboxError("GitHub preflight failed in the app launch environment")
            private_write(args.config, (json.dumps(config, indent=2) + "\n").encode())
            print(f"App configuration saved: {args.config}")
        elif args.command in {"app", "app-login"}:
            validate_config(json.loads(args.config.read_text()))
            python = args.venv / "bin/python"
            if not python.is_file():
                raise InboxError("Run imessage-todo app-setup once before launching")
            command = [str(python.resolve()), "-B", str(SOURCE / "app.py"), "--config", str(args.config.resolve()), "--inbox", str(default_path().absolute())]
            # Keep venv path: resolving its Python symlink loses venv package discovery.
            command[0] = str(python.absolute())
            if args.command == "app":
                os.execve(command[0], command, app_environment())
            else:
                plist = dict(Label=LABEL, ProgramArguments=command, RunAtLoad=True,
                    KeepAlive=True, ThrottleInterval=10, Umask=0o077,
                    EnvironmentVariables=app_environment(), WorkingDirectory=str(SOURCE))
                if args.install == bool(args.output):
                    raise InboxError("Choose --output for review or --install for activation")
                path = args.output or Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
                if args.install and path.exists():
                    raise InboxError("Existing LaunchAgent: bootout and preserve it before replacement")
                private_write(path, plistlib.dumps(plist))
                if args.install:
                    subprocess.run(["launchctl", "bootstrap", f"gui/{os.getuid()}", str(path)], check=True)
                print(f"LaunchAgent {'installed' if args.install else 'prepared'}: {path}")
        return 0
    except (InboxError, OSError, ValueError, TypeError, subprocess.SubprocessError):
        print("NOT CAPTURED / operation failed: no success receipt. Check configuration and preserve the draft before retrying.", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
