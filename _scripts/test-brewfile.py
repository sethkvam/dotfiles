#!/usr/bin/env python3
"""Check export failure paths without changing installed Homebrew packages."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class BrewfileTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="dotfiles-brew-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "checkout with spaces"
        (self.root / "_scripts").mkdir(parents=True)
        (self.root / "homebrew").mkdir()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for name in ("brewfile-update.sh", "brewfile-install.sh"):
            shutil.copy2(ROOT / "_scripts" / name, self.root / "_scripts" / name)
        self.brewfile = self.root / "homebrew/Brewfile"
        self.brewfile.write_text('brew "original"\n')
        self.brewfile.chmod(0o640)
        self.log = self.root / "calls"
        mock = self.bin / "brew"
        mock.write_text('''#!/bin/bash
set -eu
printf '%s\\n' "$@" >> "$CALL_LOG"
file=''
for arg in "$@"; do
  case "$arg" in --file=*) file=${arg#--file=} ;; esac
done
case "$2" in
  dump)
    printf 'brew "exported"\\n' > "$file"
    case "$EXPORT_MODE" in
      fail) exit 42 ;;
      empty) : > "$file" ;;
      signal) kill -TERM "$PPID"; exit 1 ;;
    esac ;;
  list) if [[ "$EXPORT_MODE" == invalid ]]; then exit 43; fi ;;
  install) [[ -f "$file" ]] ;;
esac
''')
        mock.chmod(0o755)
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                        CALL_LOG=str(self.log), EXPORT_MODE="success",
                        BREW_DIR="/unused-ambient-brew-directory")

    def run_script(self, name="brewfile-update.sh", *args):
        return subprocess.run(["bash", str(self.root / "_scripts" / name), *args],
                              cwd=self.root.parent, env=self.env,
                              capture_output=True, text=True)

    def test_failure_empty_invalid_and_signal_preserve_original(self):
        for mode in ("fail", "empty", "invalid", "signal"):
            with self.subTest(mode=mode):
                self.env["EXPORT_MODE"] = mode
                result = self.run_script()
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.brewfile.read_text(), 'brew "original"\n')
                self.assertEqual(self.brewfile.stat().st_mode & 0o777, 0o640)
                self.assertEqual(list(self.brewfile.parent.glob("Brewfile.tmp.*")), [])

    def test_success_promotes_export_and_preserves_mode(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.brewfile.read_text(), 'brew "exported"\n')
        self.assertEqual(self.brewfile.stat().st_mode & 0o777, 0o640)
        self.assertEqual(list(self.brewfile.parent.glob("Brewfile.tmp.*")), [])

    def test_explicit_file_and_symlink_rejection(self):
        other = self.root / "another Brewfile"
        other.write_text('brew "other"\n')
        result = self.run_script("brewfile-update.sh", str(other))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(other.read_text(), 'brew "exported"\n')
        self.assertEqual(self.brewfile.read_text(), 'brew "original"\n')
        link = self.root / "linked Brewfile"
        link.symlink_to(other)
        result = self.run_script("brewfile-update.sh", str(link))
        self.assertEqual(result.returncode, 2)
        self.assertTrue(link.is_symlink())

    def test_install_uses_repo_file_without_upgrading(self):
        result = self.run_script("brewfile-install.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.log.read_text().splitlines(), [
            "bundle", "install", "--no-upgrade", f"--file={self.brewfile}"])


if __name__ == "__main__":
    unittest.main()
