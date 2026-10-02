#!/usr/bin/env python3
"""Exercise the Stow runner against disposable targets, never the real home."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class StowRunnerTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="dotfiles-stow-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / "checkout with spaces"
        (self.repo / "_scripts").mkdir(parents=True)
        shutil.copy2(ROOT / "_scripts/stowfile.sh", self.repo / "_scripts/stowfile.sh")
        for package in (ROOT / "STOWED").iterdir():
            if package.is_dir():
                (self.repo / "STOWED" / package.name).mkdir(parents=True)
        source = self.repo / "STOWED/agents/.codex"
        source.mkdir()
        (source / "fixture.toml").write_text("fixture = true\n")
        self.target = self.root / "target with spaces"
        self.target.mkdir()
        self.env = dict(os.environ, STOW_DIR="/unused-ambient-stow-directory")

    def run_stow(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["bash", str(self.repo / "_scripts/stowfile.sh"),
             "--target", str(self.target), *args],
            cwd=self.root, env=self.env, capture_output=True, text=True,
        )

    def test_simulation_leaves_target_empty(self) -> None:
        result = self.run_stow("--simulate")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_restow_keeps_runtime_directories_real_and_preserves_local_files(self) -> None:
        result = self.run_stow()
        self.assertEqual(result.returncode, 0, result.stderr)
        runtime = self.target / ".codex"
        self.assertFalse(runtime.is_symlink())
        link = runtime / "fixture.toml"
        self.assertTrue(link.is_symlink())
        local = runtime / "local-state.json"
        local.write_text("machine-local\n")
        result = self.run_stow("-R")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(link.is_symlink())
        self.assertEqual(local.read_text(), "machine-local\n")
        self.assertFalse((self.repo / "STOWED/agents/.codex/local-state.json").exists())

    def test_delete_simulation_preserves_links_and_delete_removes_only_links(self) -> None:
        result = self.run_stow("-S")
        self.assertEqual(result.returncode, 0, result.stderr)
        link = self.target / ".codex/fixture.toml"
        local = self.target / ".codex/local-state.json"
        local.write_text("keep me\n")
        result = self.run_stow("-D", "--simulate")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(link.is_symlink())
        result = self.run_stow("-D")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(link.is_symlink())
        self.assertEqual(local.read_text(), "keep me\n")

    def test_conflict_fails_without_replacing_file(self) -> None:
        local = self.target / ".codex/fixture.toml"
        local.parent.mkdir()
        local.write_text("owned by this host\n")
        result = self.run_stow()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(local.read_text(), "owned by this host\n")
        self.assertFalse(local.is_symlink())

    def test_separately_installed_watcher_is_preserved(self) -> None:
        paths = (
            ".local/bin/codex-limit-watch",
            ".local/lib/codex-limit-watch/codex_limit_watch.py",
            "Library/LaunchAgents/com.kvams.codex-limit-watch.plist",
        )
        for path in paths:
            source = self.repo / "STOWED/codex-limit-watch" / path
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_text("tracked watcher source\n")
            installed = self.target / path
            installed.parent.mkdir(parents=True, exist_ok=True)
            installed.write_text("separately installed watcher\n")

        for args in (("--simulate",), (), ("-S",), ("-D",)):
            with self.subTest(args=args):
                result = self.run_stow(*args)
                self.assertEqual(result.returncode, 0, result.stderr)
                for path in paths:
                    installed = self.target / path
                    self.assertFalse(installed.is_symlink())
                    self.assertEqual(
                        installed.read_text(), "separately installed watcher\n"
                    )
                    source = self.repo / "STOWED/codex-limit-watch" / path
                    self.assertEqual(source.read_text(), "tracked watcher source\n")

    def test_unknown_argument_fails_before_changes(self) -> None:
        result = self.run_stow("--adopt")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Unsupported argument", result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_missing_target_fails_without_creating_directory(self) -> None:
        target = self.target / "missing"
        result = self.run_stow("--target", str(target))
        self.assertEqual(result.returncode, 2)
        self.assertFalse(target.exists())

    def test_generated_python_cache_is_not_stowed(self) -> None:
        source = self.repo / "STOWED/agents/.codex"
        cache = source / "__pycache__"
        cache.mkdir()
        (cache / "fixture.cpython-314.pyc").write_bytes(b"generated")
        (source / "fixture.pyc").write_bytes(b"generated")
        result = self.run_stow()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.target / ".codex/__pycache__").exists())
        self.assertFalse((self.target / ".codex/fixture.pyc").exists())


if __name__ == "__main__":
    unittest.main()
