#!/usr/bin/env python3
"""Report where local Codex and Claude Code settings differ from their seeds.

Read-only. Only keys present in the seed are compared; keys the app adds
(project trust, hook hashes, desktop state, plugins), Codex reasoning effort,
and Claude's editor schema are ignored. Both files are checked. Exit status:
0 when every compared key matches, 1 on drift, 2 when a file is missing or invalid
(even if the other file drifts).
"""

import argparse
import json
from pathlib import Path
import sys
import tomllib


ROOT = Path(__file__).resolve().parents[1]
CONFIGS = (
    # Reasoning effort is seeded but routinely changed during daily use.
    ("_templates/codex/config.toml", ".codex/config.toml", {("model_reasoning_effort",)}),
    # The schema URL supports editors; it does not change Claude's behavior.
    ("_templates/claude/settings.json", ".claude/settings.json", {("$schema",)}),
)
MISSING = object()


def reject_constant(value: str):
    raise ValueError(f"Non-JSON constant: {value}")


def load(path: Path) -> dict:
    format_name = "JSON" if path.suffix == ".json" else "TOML"
    try:
        with path.open("rb") as stream:
            data = (json.load(stream, parse_constant=reject_constant)
                    if format_name == "JSON" else tomllib.load(stream))
    except FileNotFoundError:
        raise ValueError(f"Missing file: {path}") from None
    except UnicodeError:
        raise ValueError(f"Invalid text encoding in {path}") from None
    except ValueError as exc:
        raise ValueError(f"Invalid {format_name} in {path}: {exc}") from None
    except OSError as exc:
        raise ValueError(f"Cannot read {path}: {exc.strerror}") from None
    if not isinstance(data, dict):
        raise ValueError(f"Expected a settings object in {path}")
    return data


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


def compared(seed: dict, ignored: set):
    return [(path, value) for path, value in leaves(seed) if path not in ignored]


def drift(seed: dict, live: dict, ignored: set):
    """Yield (key, seed value, live value) for each missing or changed setting."""
    for path, expected in compared(seed, ignored):
        actual = lookup(live, path)
        if type(actual) is not type(expected) or actual != expected:
            yield dotted(path), expected, actual


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--target", type=Path, default=Path.home(),
                        help="home directory holding the installed configs")
    parser.add_argument("--show-values", action="store_true",
                        help="print seed and live values; omitted by default to keep output private")
    args = parser.parse_args()
    result = 0
    for seed_relative, config_relative, ignored in CONFIGS:
        live_path = args.target.expanduser() / config_relative
        try:
            seed = load(ROOT / seed_relative)
            live = load(live_path)
        except ValueError as exc:
            print(f"Drift check failed: {exc}", file=sys.stderr)
            result = 2
            continue

        differences = list(drift(seed, live, ignored))
        for key, expected, actual in differences:
            status = "missing" if actual is MISSING else "differs"
            line = f"{status:8} {config_relative}: {key}"
            if args.show_values:
                line += f"\n         seed: {expected!r}"
                line += "\n         live: " + ("(absent)" if actual is MISSING else repr(actual))
            print(line)
        checked = len(compared(seed, ignored))
        if differences:
            print(f"{len(differences)} of {checked} seed settings drifted in {live_path}")
            result = max(result, 1)
        else:
            print(f"All {checked} seed settings match {live_path}")
    return result


if __name__ == "__main__":
    raise SystemExit(main())
