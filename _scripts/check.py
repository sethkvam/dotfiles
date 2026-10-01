#!/usr/bin/env python3
"""Read-only Dotfiles validation; fixtures write only to temporary directories."""

from pathlib import Path
import importlib.util
import os
import shutil
import subprocess
import sys
import time
import unittest


ROOT = Path(__file__).resolve().parents[1]
AI_SOURCES = (
    "STOWED/ai-credits/.local/bin/ai-credits",
    "STOWED/ai-credits/.local/lib/ai-credits/ai_credits.py",
    "STOWED/ai-credits/.local/share/ai-credits/swiftbar/ai-credits.30s.sh",
)
SHELLCHECK_SOURCES = (
    "_scripts/bupd-updates.sh",
    "_scripts/stowfile.sh",
    "_scripts/brewfile-install.sh",
    "_scripts/brewfile-update.sh",
    "_scripts/test-bash-guard.sh",
    "STOWED/agents/.local/share/bash-guard/bash-guard.sh",
    AI_SOURCES[0],
    AI_SOURCES[2],
)


def run(*args: str) -> None:
    subprocess.run(args, cwd=ROOT, check=True)


def main() -> int:
    started = time.monotonic()
    missing = [tool for tool in ("git", "bash", "jq", "shellcheck", "stow")
               if shutil.which(tool) is None]
    if missing:
        print("Missing validation tools: " + ", ".join(missing), file=sys.stderr)
        return 1
    if sys.version_info < (3, 11):
        print("Python 3.11 or newer is required.", file=sys.stderr)
        return 1
    sys.dont_write_bytecode = True
    os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
    try:
        print("Checking tracked application source and submodule metadata...", flush=True)
        run("git", "ls-files", "--error-unmatch", "--", *AI_SOURCES)
        run("git", "submodule", "status")
        for path in AI_SOURCES:
            if not (ROOT / path).is_file():
                raise RuntimeError(f"Required application source is missing: {path}")

        print("Checking shell syntax and maintained shell entry points...", flush=True)
        shell_sources = sorted((ROOT / "_scripts").rglob("*.sh"))
        for path in dict.fromkeys([*shell_sources, *(ROOT / p for p in SHELLCHECK_SOURCES)]):
            run("bash", "-n", str(path))
        run("shellcheck", *SHELLCHECK_SOURCES)
        run("bash", "_scripts/test-bash-guard.sh")

        app_python = Path(os.environ.get("IMESSAGE_TODO_APP_PYTHON",
            Path.home() / "Library/Application Support/imessage-todo/app-venv/bin/python"))
        if not app_python.is_file():
            raise RuntimeError("Inbox web tests require explicit setup: run imessage-todo app-setup, "
                               "or set IMESSAGE_TODO_APP_PYTHON to the locked test runtime Python.")
        run(str(app_python), "-B", "_scripts/test-imessage-todo-app.py")
        suite = unittest.TestSuite()
        for path in sorted((ROOT / "_scripts").glob("test-*.py")):
            if path.name == "test-imessage-todo-app.py":
                continue  # Runs in its explicitly installed web runtime above.
            spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
            if spec is None or spec.loader is None:
                raise RuntimeError(f"Cannot load test module: {path}")
            module = importlib.util.module_from_spec(spec)
            sys.modules[spec.name] = module
            spec.loader.exec_module(module)
            suite.addTests(unittest.defaultTestLoader.loadTestsFromModule(module))
        result = unittest.TextTestRunner(verbosity=1).run(suite)
        if not result.wasSuccessful() or result.skipped:
            if result.skipped:
                print("Validation incomplete: required tests were skipped. "
                      "Rerun with local loopback access.", file=sys.stderr)
            return 1
    except (OSError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(f"Validation failed: {exc}", file=sys.stderr)
        return 1
    print(f"Dotfiles validation passed in {time.monotonic() - started:.1f}s. "
          "Blender and host integration checks are separate.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
