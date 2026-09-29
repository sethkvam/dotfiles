#!/usr/bin/env python3
"""Report where the local Codex config differs from the settings chosen in its seed.

Read-only. Only keys present in the seed are compared; keys the app adds
(project trust, hook hashes, desktop state, plugins) and settings changed during
daily use are ignored. Exit status:
0 when every seed key matches, 1 on drift, 2 when a file is missing or invalid.
"""

import argparse
from pathlib import Path
import sys
import tomllib


ROOT = Path(__file__).resolve().parents[1]
SEED = ROOT / "_templates/codex/config.toml"
CONFIG = ".codex/config.toml"
MISSING = object()
# Seeded for new machines but routinely changed by hand, so never drift.
VOLATILE = {("model_reasoning_effort",)}


def load(path: Path) -> dict:
    try:
        with path.open("rb") as stream:
            return tomllib.load(stream)
    except FileNotFoundError:
        raise ValueError(f"Missing file: {path}") from None
    except tomllib.TOMLDecodeError as exc:
        raise ValueError(f"Invalid TOML in {path}: {exc}") from None


def leaves(table: dict, prefix=()):
    for key, value in table.items():
        if isinstance(value, dict) and value:
            yield from leaves(value, (*prefix, key))
        else:
            yield (*prefix, key), value


def lookup(table: dict, path: tuple):
    for key in path:
        if not isinstance(table, dict) or key not in table:
            return MISSING
        table = table[key]
    return table


def dotted(path: tuple) -> str:
    return ".".join(key if key.replace("_", "").replace("-", "").isalnum() else f'"{key}"'
                    for key in path)


def compared(seed: dict):
    return [(path, value) for path, value in leaves(seed) if path not in VOLATILE]


def drift(seed: dict, live: dict):
    """Yield (key, seed value, live value) for each seed setting the live file lacks."""
    for path, expected in compared(seed):
        actual = lookup(live, path)
        if actual != expected:
            yield dotted(path), expected, actual


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--target", type=Path, default=Path.home(),
                        help="home directory holding the installed config")
    parser.add_argument("--show-values", action="store_true",
                        help="print seed and live values; omitted by default to keep output private")
    args = parser.parse_args()
    try:
        seed = load(SEED)
        live_path = args.target.expanduser() / CONFIG
        live = load(live_path)
    except ValueError as exc:
        print(f"Drift check failed: {exc}", file=sys.stderr)
        return 2

    differences = list(drift(seed, live))
    for key, expected, actual in differences:
        status = "missing" if actual is MISSING else "differs"
        line = f"{status:8} {key}"
        if args.show_values:
            line += f"\n         seed: {expected!r}"
            line += "\n         live: " + ("(absent)" if actual is MISSING else repr(actual))
        print(line)
    checked = len(compared(seed))
    if differences:
        print(f"{len(differences)} of {checked} seed settings drifted in {live_path}")
        return 1
    print(f"All {checked} seed settings match {live_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
