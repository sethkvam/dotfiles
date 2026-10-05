#!/usr/bin/env python3
"""Expose tracked skill directories while leaving other Stow targets unfolded."""

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import sys
import uuid


REPO = Path(__file__).resolve().parents[1]
PACKAGE = REPO / "STOWED/agents"
SKILL_ROOTS = (".agents/skills", ".claude/skills", ".codex/skills", ".config/opencode/skills")


def check_parents(path: Path, target: Path) -> None:
    """Never write through a folded or independently managed parent."""
    for parent in path.parents:
        if parent == target:
            break
        if parent.is_symlink() or (parent.exists() and not parent.is_dir()):
            raise ValueError(f"Skill parent must be a real directory: {parent}")


def owned_directory(destination: Path, source: Path) -> None:
    """A legacy directory may contain only this package's matching links."""
    for parent, directories, files in os.walk(destination, followlinks=False):
        for name in directories + files:
            path = Path(parent) / name
            expected = source / path.relative_to(destination)
            if path.is_symlink():
                if path.resolve() != expected.resolve():
                    raise ValueError(f"Preserve unrelated skill link: {path}")
            elif path.is_dir() and expected.is_dir():
                continue
            else:
                raise ValueError(f"Preserve local skill content: {path}")


def plan(target: Path, delete: bool) -> list[tuple[Path, Path, str]]:
    changes = []
    for root in SKILL_ROOTS:
        directory = PACKAGE / root
        if not directory.is_dir():
            continue
        for source in sorted(directory.iterdir()):
            if source.name.startswith(".") or not (source / "SKILL.md").is_file():
                continue
            destination = target / root / source.name
            check_parents(destination, target)
            if destination.is_symlink():
                if destination.resolve() != source.resolve():
                    raise ValueError(f"Preserve unrelated skill link: {destination}")
                if delete:
                    changes.append((destination, source, "link"))
            elif destination.is_dir():
                owned_directory(destination, source)
                changes.append((destination, source, "directory"))
            elif destination.exists():
                raise ValueError(f"Preserve local skill content: {destination}")
            elif not delete:
                changes.append((destination, source, "missing"))
    if changes:
        check_parents(target / ".local/state/dotfiles/skill-links/run", target)
    return changes


def make_parents(path: Path, created: list[Path]) -> None:
    missing = []
    while not path.exists():
        missing.append(path)
        path = path.parent
    for directory in reversed(missing):
        directory.mkdir(mode=0o700)
        created.append(directory)


def apply(target: Path, changes: list[tuple[Path, Path, str]], delete: bool) -> Path:
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    backup = target / ".local/state/dotfiles/skill-links" / f"{stamp}-{uuid.uuid4().hex[:8]}"
    created: list[Path] = []
    make_parents(backup, [])
    records = [
        {"path": str(path.relative_to(target)), "source": str(source), "before": kind}
        for path, source, kind in changes
    ]
    manifest = {"target": str(target), "delete": delete, "status": "applying", "changes": records}
    manifest_path = backup / "manifest.json"

    def save(status: str) -> None:
        manifest["status"] = status
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
        manifest_path.chmod(0o600)

    save("applying")
    completed = []
    try:
        for destination, source, kind in changes:
            check_parents(destination, target)
            if kind == "directory":
                owned_directory(destination, source)
            elif kind == "link":
                if not destination.is_symlink() or destination.resolve() != source.resolve():
                    raise ValueError(f"Skill changed during provisioning: {destination}")
            elif destination.exists() or destination.is_symlink():
                raise ValueError(f"Skill changed during provisioning: {destination}")
            make_parents(destination.parent, created)
            saved = backup / destination.relative_to(target)
            if kind != "missing":
                make_parents(saved.parent, [])
                destination.rename(saved)
            completed.append((destination, source, saved, kind))
            if not delete:
                destination.symlink_to(os.path.relpath(source, destination.parent), target_is_directory=True)
        save("applied")
    except Exception:
        try:
            for destination, source, saved, kind in reversed(completed):
                if destination.is_symlink() and destination.resolve() == source.resolve():
                    destination.unlink()
                elif destination.exists() or destination.is_symlink():
                    raise ValueError(f"Recovery preserves a later edit at {destination}; backups: {backup}")
                if kind != "missing":
                    saved.rename(destination)
            for directory in reversed(created):
                directory.rmdir()
            save("rolled_back")
        except Exception as recovery:
            save("recovery_required")
            raise RuntimeError(f"Skill-link recovery needs attention: {backup}: {recovery}") from recovery
        raise
    return backup


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", type=Path, default=Path.home())
    parser.add_argument("--simulate", action="store_true")
    parser.add_argument("--check", action="store_true", help="Preflight ownership without writes or output")
    parser.add_argument("--delete", action="store_true", help="Remove only this checkout's skill exposures")
    args = parser.parse_args()
    target = args.target.resolve()
    try:
        if not target.is_dir():
            raise ValueError(f"Skill target must be an existing directory: {target}")
        changes = plan(target, args.delete)
        if args.check:
            return 0
        action = "remove" if args.delete else "link"
        if args.simulate:
            for destination, source, _ in changes:
                print(f"Would {action}: {destination} -> {source}")
            print(f"Skill links: {len(changes)} planned changes; no files changed.")
        elif changes:
            backup = apply(target, changes, args.delete)
            print(f"Skill links: {len(changes)} changes applied. Original layout: {backup}")
        else:
            print("Skill links: already match this checkout.")
    except (OSError, ValueError, RuntimeError) as error:
        print(f"Skill links: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
