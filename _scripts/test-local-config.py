#!/usr/bin/env python3
"""Exercise local configuration ownership against disposable homes/checkouts."""

from pathlib import Path
import json
import shutil
import subprocess
import tempfile
import tomllib
import unittest


ROOT = Path(__file__).resolve().parents[1]
LAUNCH_AGENT = "Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
LEGACY = {
    ".codex/config.toml": "STOWED/agents/.codex/config.toml",
    ".codex/hooks.json": "STOWED/agents/.codex/hooks.json",
    ".gitconfig.local": "STOWED/git/.gitconfig.local",
    ".gitconfig.personal": "STOWED/git/.gitconfig.personal",
    ".gitconfig.work": "STOWED/git/.gitconfig.work",
    ".zshrc.local": "STOWED/zsh/.zshrc.local",
    LAUNCH_AGENT: f"STOWED/codex-limit-watch/{LAUNCH_AGENT}",
}


class LocalConfigTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="dotfiles-local-config-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.repo = self.root / "checkout with spaces"
        self.target = self.root / "home with spaces & symbols"
        self.target.mkdir()
        (self.repo / "_scripts").mkdir(parents=True)
        shutil.copy2(ROOT / "_scripts/local-config.py", self.repo / "_scripts/local-config.py")
        shutil.copytree(ROOT / "_templates", self.repo / "_templates")
        for package in (ROOT / "STOWED").iterdir():
            if not package.is_dir():
                continue
            copy = self.repo / "STOWED" / package.name
            copy.mkdir(parents=True)
            ignore = package / ".stow-local-ignore"
            if ignore.exists():
                shutil.copy2(ignore, copy / ignore.name)
        shutil.copy2(ROOT / "STOWED/git/.gitconfig.local.example",
                     self.repo / "STOWED/git/.gitconfig.local.example")
        shutil.copy2(ROOT / "_scripts/stowfile.sh", self.repo / "_scripts/stowfile.sh")

    def run_config(self, *args):
        return subprocess.run(["python3", "-B", str(self.repo / "_scripts/local-config.py"),
                               "--target", str(self.target), *args],
                              capture_output=True, text=True)

    def make_legacy(self):
        for relative, source in LEGACY.items():
            old = self.repo / source
            old.parent.mkdir(parents=True, exist_ok=True)
            old.write_bytes(f"host edits for {relative}\n".encode())
            destination = self.target / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.symlink_to(old)

    def test_simulation_creates_nothing(self):
        result = self.run_config("--simulate", "--with-limit-watch")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_fresh_seed_parses_and_rerun_preserves_edits(self):
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        config = self.target / ".codex/config.toml"
        data = tomllib.loads(config.read_text())
        self.assertNotIn("projects", data)
        self.assertNotIn("notify", data)
        self.assertNotIn("set", data["shell_environment_policy"])
        json.loads((self.target / ".codex/hooks.json").read_text())
        self.assertFalse((self.target / LAUNCH_AGENT).exists())
        config.write_text('host_setting = "keep"\n')
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(config.read_text(), 'host_setting = "keep"\n')
        self.assertFalse(config.is_symlink())
        self.assertEqual(config.stat().st_mode & 0o777, 0o600)

    def test_launch_agent_renders_target_as_data(self):
        import plistlib
        result = self.run_config("--with-limit-watch")
        self.assertEqual(result.returncode, 0, result.stderr)
        path = self.target / LAUNCH_AGENT
        data = plistlib.loads(path.read_bytes())
        self.assertEqual(data["ProgramArguments"][0], str(self.target / ".local/bin/codex-limit-watch"))
        self.assertFalse(path.is_symlink())

    def test_migration_preserves_all_content_and_backups(self):
        self.make_legacy()
        result = self.run_config("--simulate")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(all((self.target / p).is_symlink() for p in LEGACY))
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        backups = list((self.target / ".local/state/dotfiles/backups").iterdir())
        self.assertEqual(len(backups), 1)
        for relative, source in LEGACY.items():
            path = self.target / relative
            self.assertFalse(path.is_symlink())
            self.assertEqual(path.read_bytes(), (self.repo / source).read_bytes())
            self.assertEqual((backups[0] / relative).read_bytes(), path.read_bytes())
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(backups[0].parent.iterdir()), backups)

    def test_upgrade_recovers_sources_removed_by_checkout(self):
        self.make_legacy()
        expected = {p: (self.target / p).read_bytes() for p in LEGACY}
        def git(*args):
            return subprocess.run(["git", "-C", str(self.repo),
                                   "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                                   *args], check=True, capture_output=True, text=True).stdout.strip()
        git("init")
        git("add", ".")
        git("commit", "-m", "Legacy settings")
        legacy_commit = git("rev-parse", "HEAD")
        for source in LEGACY.values():
            (self.repo / source).unlink()
        git("add", "-u")
        git("commit", "-m", "Detach host configuration")
        upgrade_commit = git("rev-parse", "HEAD")
        git("checkout", legacy_commit)
        git("checkout", upgrade_commit)
        self.assertTrue(all((self.target / p).is_symlink() for p in LEGACY))
        result = self.run_config("--simulate")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.target / ".local").exists())
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        backup, = (self.target / ".local/state/dotfiles/backups").iterdir()
        for relative, content in expected.items():
            self.assertFalse((self.target / relative).is_symlink())
            self.assertEqual((self.target / relative).read_bytes(), content)
            self.assertEqual((backup / relative).read_bytes(), content)

    def test_stow_preserves_host_files_and_ignores_legacy_sources(self):
        self.make_legacy()
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        expected = {p: (self.target / p).read_bytes() for p in LEGACY}
        # A portable profile still needs to be linked alongside local config.
        profile = self.repo / "STOWED/agents/.codex/quick.config.toml"
        profile.write_text('model = "test-model"\n')
        (profile.parent / "config.toml.bak").write_text("private backup")
        (profile.parent / "hooks.json.bak").write_text("private backup")
        for action in ("--restow", "--restow", "--delete"):
            result = subprocess.run(["bash", str(self.repo / "_scripts/stowfile.sh"),
                                     "--target", str(self.target), action],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            for relative, content in expected.items():
                self.assertEqual((self.target / relative).read_bytes(), content)
                self.assertFalse((self.target / relative).is_symlink())
            self.assertFalse((self.target / ".codex/config.toml.bak").exists())
            self.assertFalse((self.target / ".codex/hooks.json.bak").exists())
            self.assertEqual((self.target / ".codex/quick.config.toml").is_symlink(),
                             action == "--restow")

    def test_foreign_or_broken_link_fails_before_any_writes(self):
        parent = self.target / ".codex"
        parent.mkdir()
        link = parent / "hooks.json"
        link.symlink_to(self.root / "missing-foreign-file")
        result = self.run_config()
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(link.is_symlink())
        self.assertFalse((parent / "config.toml").exists())
        link.unlink()
        link.symlink_to(self.repo / LEGACY[".codex/hooks.json"])
        result = self.run_config()
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((parent / "config.toml").exists())

    def test_folded_parent_is_rejected_without_writing_through_it(self):
        directory = self.repo / "STOWED/agents/.codex"
        directory.mkdir()
        (self.target / ".codex").symlink_to(directory)
        result = self.run_config()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(list(directory.iterdir()), [])

    def test_existing_backup_link_is_detached_but_not_seeded(self):
        old = self.repo / "STOWED/agents/.codex/hooks.json.bak"
        old.parent.mkdir()
        old.write_text("existing private backup\n")
        destination = self.target / ".codex/hooks.json.bak"
        destination.parent.mkdir()
        destination.symlink_to(old)
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(destination.is_symlink())
        self.assertEqual(destination.read_bytes(), old.read_bytes())
        self.assertFalse((self.target / ".codex/config.toml.bak").exists())


if __name__ == "__main__":
    unittest.main()
