#!/usr/bin/env python3
"""Seed missing host settings and detach legacy Stow links without losing edits."""

import argparse
from datetime import datetime, timezone
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
LAUNCH_AGENT = "Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
# Destination: (old Stow source, seed). None means migrate only if present.
FILES = {
    ".codex/config.toml": ("STOWED/agents/.codex/config.toml", "_templates/codex/config.toml"),
    ".codex/hooks.json": ("STOWED/agents/.codex/hooks.json", "_templates/codex/hooks.json"),
    ".codex/config.toml.bak": ("STOWED/agents/.codex/config.toml.bak", None),
    ".codex/hooks.json.bak": ("STOWED/agents/.codex/hooks.json.bak", None),
    ".gitconfig.local": ("STOWED/git/.gitconfig.local", "STOWED/git/.gitconfig.local.example"),
    ".gitconfig.personal": ("STOWED/git/.gitconfig.personal", None),
    ".gitconfig.work": ("STOWED/git/.gitconfig.work", None),
    ".zshrc.local": ("STOWED/zsh/.zshrc.local", "_templates/zshrc.local"),
    LAUNCH_AGENT: (f"STOWED/codex-limit-watch/{LAUNCH_AGENT}", None),
}


def check_parents(path: Path, target: Path) -> None:
    for parent in path.parents:
        if parent == target:
            break
        if parent.is_symlink() or (parent.exists() and not parent.is_dir()):
            raise ValueError(f"Expected a real directory, not a folded Stow link: {parent}")


def legacy_contents(destination: Path, legacy: str) -> bytes:
    try:
        return destination.read_bytes()
    except FileNotFoundError:
        # Updating the checkout removes formerly tracked sources before this
        # helper can detach their home links. Recover only the known path.
        revision = subprocess.run(
            ["git", "-C", str(ROOT), "log", "-1", "--format=%H",
             "--diff-filter=AM", "HEAD", "--", legacy], capture_output=True,
        )
        if revision.returncode == 0 and revision.stdout.strip():
            result = subprocess.run(
                ["git", "-C", str(ROOT), "show",
                 f"{revision.stdout.decode().strip()}:{legacy}"], capture_output=True,
            )
            if result.returncode == 0:
                return result.stdout
        raise ValueError(
            f"Cannot recover removed settings for {destination}; restore the legacy "
            "source from a backup or fetch its Git history, then rerun."
        ) from None


def plan(target: Path, with_limit_watch: bool):
    changes = []
    for relative, (legacy, seed) in FILES.items():
        destination = target / relative
        check_parents(destination, target)
        if destination.is_symlink():
            if destination.resolve() != (ROOT / legacy).resolve():
                raise ValueError(f"Refusing unrelated symlink: {destination}")
            changes.append((destination, legacy_contents(destination, legacy), os.readlink(destination)))
        elif destination.exists():
            if not destination.is_file():
                raise ValueError(f"Expected a regular file: {destination}")
            print(f"Keep existing {destination}")
        elif seed:
            changes.append((destination, (ROOT / seed).read_bytes(), None))
        elif relative == LAUNCH_AGENT and with_limit_watch:
            data = plistlib.loads((ROOT / "_templates/com.kvams.codex-limit-watch.plist").read_bytes())
            data["ProgramArguments"][0] = str(target / ".local/bin/codex-limit-watch")
            changes.append((destination, plistlib.dumps(data, sort_keys=False), None))
    return changes


def install(target: Path, changes) -> None:
    backup = None
    if any(link is not None for _, _, link in changes):
        directory = target / ".local/state/dotfiles/backups"
        check_parents(directory / "entry", target)
        directory.mkdir(parents=True, exist_ok=True)
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ-")
        backup = Path(tempfile.mkdtemp(prefix=stamp, dir=directory))
        # Back up all migrating contents before replacing any links.
        for destination, content, link in changes:
            if link is not None:
                copy = backup / destination.relative_to(target)
                copy.parent.mkdir(parents=True, exist_ok=True)
                copy.write_bytes(content)
                copy.chmod(0o600)
        print(f"Migration backup: {backup}")

    for destination, content, link in changes:
        check_parents(destination, target)
        destination.parent.mkdir(parents=True, exist_ok=True)
        descriptor, name = tempfile.mkstemp(prefix=f".{destination.name}.", dir=destination.parent)
        temporary = Path(name)
        try:
            with os.fdopen(descriptor, "wb") as stream:
                stream.write(content)
                stream.flush()
                os.fsync(stream.fileno())
            if destination.relative_to(target).as_posix() == LAUNCH_AGENT:
                temporary.chmod(0o644)
            if link is None:
                # Exclusive creation: a concurrently created local file wins.
                os.link(temporary, destination)
            else:
                if (not destination.is_symlink() or os.readlink(destination) != link
                        or legacy_contents(destination, FILES[destination.relative_to(target).as_posix()][0]) != content):
                    raise ValueError(f"Settings changed during migration; rerun: {destination}")
                os.replace(temporary, destination)
        finally:
            temporary.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", type=Path, default=Path.home(),
                        help="existing home directory (also supports disposable test targets)")
    parser.add_argument("--simulate", action="store_true", help="show changes without writing")
    parser.add_argument("--with-limit-watch", action="store_true",
                        help="also create a missing LaunchAgent; never loads it")
    args = parser.parse_args()
    target = args.target.expanduser().resolve()
    try:
        if not target.is_dir():
            raise ValueError(f"Target directory does not exist: {target}")
        changes = plan(target, args.with_limit_watch)
        for destination, _, link in changes:
            print(f"{'Detach and preserve' if link is not None else 'Seed'} {destination}")
        if not args.simulate:
            install(target, changes)
        return 0
    except (OSError, ValueError) as exc:
        print(f"Local configuration failed: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
