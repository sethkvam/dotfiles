#!/usr/bin/env python3
"""Seed missing host settings and detach legacy Stow links without losing edits."""

import argparse
from datetime import datetime, timezone
import os
from pathlib import Path
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
# Destination: (old Stow source, seed). A None seed means migrate only if present;
# a None source means the file was never linked, so any existing entry is kept.
FILES = {
    ".claude/settings.json": (None, "_templates/claude/settings.json"),
    ".codex/config.toml": ("STOWED/agents/.codex/config.toml", "_templates/codex/config.toml"),
    ".codex/config.toml.bak": ("STOWED/agents/.codex/config.toml.bak", None),
    ".gitconfig.local": ("STOWED/git/.gitconfig.local", "STOWED/git/.gitconfig.local.example"),
    ".gitconfig.personal": ("STOWED/git/.gitconfig.personal", None),
    ".gitconfig.work": ("STOWED/git/.gitconfig.work", None),
    ".zshrc.local": ("STOWED/zsh/.zshrc.local", "_templates/zshrc.local"),
}


def check_parents(path: Path, target: Path) -> None:
    for parent in path.parents:
        if parent == target:
            break
        if parent.is_symlink() or (parent.exists() and not parent.is_dir()):
            raise ValueError(f"Expected a real directory, not a folded Stow link: {parent}")


def plan(target: Path):
    changes = []
    for relative, (legacy, seed) in FILES.items():
        destination = target / relative
        check_parents(destination, target)
        if legacy is None and (destination.is_symlink() or destination.exists()):
            print(f"Keep existing {destination}")
        elif destination.is_symlink():
            if destination.resolve() != (ROOT / legacy).resolve():
                raise ValueError(f"Refusing unrelated symlink: {destination}")
            changes.append((destination, destination.read_bytes(), os.readlink(destination)))
        elif destination.exists():
            if not destination.is_file():
                raise ValueError(f"Expected a regular file: {destination}")
            print(f"Keep existing {destination}")
        elif seed:
            changes.append((destination, (ROOT / seed).read_bytes(), None))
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
            if link is None:
                # Exclusive creation: a concurrently created local file wins.
                os.link(temporary, destination)
            else:
                if (not destination.is_symlink() or os.readlink(destination) != link
                        or destination.read_bytes() != content):
                    raise ValueError(f"Settings changed during migration; rerun: {destination}")
                os.replace(temporary, destination)
        finally:
            temporary.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", type=Path, default=Path.home(),
                        help="existing home directory (also supports disposable test targets)")
    parser.add_argument("--simulate", action="store_true", help="show changes without writing")
    args = parser.parse_args()
    target = args.target.expanduser().resolve()
    try:
        if not target.is_dir():
            raise ValueError(f"Target directory does not exist: {target}")
        changes = plan(target)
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
