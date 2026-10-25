#!/usr/bin/env python3
"""Install a durable, per-user copy of the limit watcher and its portal, then reload launchd."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import os
from pathlib import Path
import plistlib
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / 'STOWED/codex-limit-watch'
LABEL = 'com.kvams.codex-limit-watch'
WEB_LABEL = f'{LABEL}.web'
WEB = '.local/lib/codex-limit-watch/web'
FILES = {
    '.local/bin/codex-limit-watch': 0o755,
    '.local/lib/codex-limit-watch/codex_limit_watch.py': 0o644,
    '.local/lib/codex-limit-watch/limit_watch_portal.py': 0o644,
    **{f'{WEB}/{path.name}': 0o644 for path in sorted((PACKAGE / WEB).iterdir()) if not path.name.startswith('.')},
    f'Library/LaunchAgents/{LABEL}.plist': 0o644,
    f'Library/LaunchAgents/{WEB_LABEL}.plist': 0o644,
}


def install(target: Path, start: bool = True) -> Path:
    # Read and validate all inputs before touching the installed service.
    payloads = {name: (PACKAGE / name).read_bytes() for name in FILES}
    compile(payloads['.local/lib/codex-limit-watch/codex_limit_watch.py'], '<watcher>', 'exec')
    compile(payloads['.local/lib/codex-limit-watch/limit_watch_portal.py'], '<portal>', 'exec')
    job = plistlib.loads(payloads[f'Library/LaunchAgents/{LABEL}.plist'])
    if job['Label'] != LABEL or '--stop-after-reset' in job['ProgramArguments']:
        raise ValueError('invalid continuous watcher LaunchAgent')
    web = plistlib.loads(payloads[f'Library/LaunchAgents/{WEB_LABEL}.plist'])
    if web['Label'] != WEB_LABEL or web['ProgramArguments'][-1] != 'serve' or web.get('KeepAlive') is not True:
        raise ValueError('invalid portal LaunchAgent')
    if start and target.resolve() != Path.home().resolve():
        raise ValueError('starting launchd requires the current user home')
    backup = target / '.local/state/codex-limit-watch/install-backups' / datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    backup.mkdir(parents=True, mode=0o700)
    for name, mode in FILES.items():
        destination = target / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        if destination.exists():
            old = backup / name
            old.parent.mkdir(parents=True, exist_ok=True)
            old.write_bytes(destination.read_bytes())
            old.chmod(0o600)
        temporary = destination.with_name(f'.{destination.name}.{os.getpid()}.install')
        temporary.write_bytes(payloads[name])
        temporary.chmod(mode)
        # Replace a former Stow link itself, leaving the source checkout untouched.
        os.replace(temporary, destination)
    if start:
        domain = f'gui/{os.getuid()}'
        for label in (LABEL, WEB_LABEL):
            subprocess.run(['/bin/launchctl', 'bootout', f'{domain}/{label}'], capture_output=True, check=False)
            subprocess.run(['/bin/launchctl', 'enable', f'{domain}/{label}'], check=True)
            subprocess.run(['/bin/launchctl', 'bootstrap', domain, str(target / f'Library/LaunchAgents/{label}.plist')], check=True)
    return backup


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', type=Path, default=Path.home())
    parser.add_argument('--no-start', action='store_true', help='copy files without changing launchd')
    args = parser.parse_args()
    backup = install(args.target.expanduser(), not args.no_start)
    print(f'Installed durable watcher; previous files saved in {backup}')
    if not args.no_start:
        print('Watcher LaunchAgent enabled: run at login, then every 60 seconds.')
        print('Portal LaunchAgent enabled: http://127.0.0.1:8779/ (see _docs/codex-limit-watch.md for iPhone access).')


if __name__ == '__main__':
    main()
