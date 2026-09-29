#!/usr/bin/env python3
"""Verify host settings survive migration, app writes, and repeated setup."""
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
TRACKED = {
    '.codex/hooks.json': 'STOWED/agents/.codex/hooks.json',
    '.codex/hooks.json.bak': 'STOWED/agents/.codex/hooks.json.bak',
    '.codex/deep.config.toml': 'STOWED/agents/.codex/deep.config.toml',
    'Library/LaunchAgents/com.kvams.codex-limit-watch.plist':
        'STOWED/codex-limit-watch/Library/LaunchAgents/com.kvams.codex-limit-watch.plist',
}
CONFIG = '.codex/config.toml'
CLAUDE = '.claude/settings.json'
HOST = {CONFIG: 'STOWED/agents/.codex/config.toml'}
LOCAL = {
    '.gitconfig.local': 'STOWED/git/.gitconfig.local',
    '.gitconfig.personal': 'STOWED/git/.gitconfig.personal',
    '.gitconfig.work': 'STOWED/git/.gitconfig.work',
    '.zshrc.local': 'STOWED/zsh/.zshrc.local',
}


class LocalConfigTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='dotfiles-local-config-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.repo = self.root / 'checkout with spaces'
        self.target = self.root / 'home with spaces & symbols'
        self.target.mkdir()
        (self.repo / '_scripts').mkdir(parents=True)
        for name in ('local-config.py', 'stowfile.sh'):
            shutil.copy2(ROOT / '_scripts' / name, self.repo / '_scripts' / name)
        shutil.copytree(ROOT / '_templates', self.repo / '_templates')
        for package in (ROOT / 'STOWED').iterdir():
            if package.is_dir():
                copy = self.repo / 'STOWED' / package.name
                copy.mkdir(parents=True)
                ignore = package / '.stow-local-ignore'
                if ignore.exists():
                    shutil.copy2(ignore, copy / ignore.name)
        shutil.copy2(ROOT / 'STOWED/git/.gitconfig.local.example',
                     self.repo / 'STOWED/git/.gitconfig.local.example')
        for relative, source in TRACKED.items():
            path = self.repo / source
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f'Synthetic tracked settings for {relative}\n')
        config = self.repo / HOST[CONFIG]
        config.write_text('model = "host-model"\n[desktop]\nlocaleOverride = "en-US"\n'
                          '[projects."/host/project"]\ntrust_level = "trusted"\n'
                          '[hooks.state.fixture]\ntrusted_hash = "synthetic"\n')

    def run_config(self, *args):
        return subprocess.run(['python3', '-B', str(self.repo / '_scripts/local-config.py'),
                               '--target', str(self.target), *args], capture_output=True, text=True)

    def run_stow(self):
        result = subprocess.run(['bash', str(self.repo / '_scripts/stowfile.sh'),
                                 '--target', str(self.target)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_simulation_creates_nothing(self):
        result = self.run_config('--simulate')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_seeds_host_settings_and_preserves_regular_files(self):
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        for relative in TRACKED:
            self.assertFalse((self.target / relative).exists())
        config = self.target / CONFIG
        self.assertEqual(config.read_bytes(), (self.repo / '_templates/codex/config.toml').read_bytes())
        config.write_text('model = "app-chosen-model"\n[desktop]\ncustom = true\n')
        edited = {relative: (self.target / relative).read_bytes() for relative in HOST}
        local = self.target / '.gitconfig.local'
        local.write_text('host edit\n')
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(local.read_text(), 'host edit\n')
        self.assertFalse(local.is_symlink())
        self.assertEqual(local.stat().st_mode & 0o777, 0o600)
        for relative in HOST:
            path = self.target / relative
            self.assertEqual(path.read_bytes(), edited[relative])
            self.assertFalse(path.is_symlink())
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)

    def test_seeds_claude_settings_once_and_keeps_host_entries(self):
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        settings = self.target / CLAUDE
        seed = self.repo / '_templates/claude/settings.json'
        self.assertEqual(settings.read_bytes(), seed.read_bytes())
        self.assertEqual(json.loads(settings.read_text())['sandbox']['enabled'], True)
        self.assertFalse(settings.is_symlink())
        self.assertEqual(settings.stat().st_mode & 0o777, 0o600)
        host = '{"model": "host-choice", "permissions": {"allow": ["Bash(ls)"]}}\n'
        settings.write_text(host)
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(settings.read_text(), host)
        settings.unlink()
        elsewhere = self.root / 'host-managed settings.json'
        elsewhere.write_text(host)
        settings.symlink_to(elsewhere)
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(os.readlink(settings), str(elsewhere))
        self.assertEqual(elsewhere.read_text(), host)
        self.assertFalse((self.target / '.local/state/dotfiles/backups').exists())

    def test_stow_links_shared_files_and_app_writes_stay_local(self):
        sources = {relative: (self.repo / source).read_bytes() for relative, source in HOST.items()}
        local_edits = {relative: b'app-written local settings\n' for relative in HOST}
        for _ in range(2):
            result = self.run_config()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.run_stow()
            for relative, source in TRACKED.items():
                path = self.target / relative
                self.assertTrue(path.is_symlink())
                self.assertEqual(path.resolve(), self.repo / source)
                path.write_text('edit through the live link\n')
                self.assertEqual((self.repo / source).read_text(), path.read_text())
            for relative, source in HOST.items():
                path = self.target / relative
                self.assertFalse(path.is_symlink())
                path.write_bytes(local_edits[relative])
                self.assertEqual((self.repo / source).read_bytes(), sources[relative])
        self.assertFalse((self.target / '.local/state/dotfiles/backups').exists())

    def test_migrates_legacy_links_with_complete_local_backups(self):
        for relative, source in LOCAL.items():
            path = self.repo / source
            path.write_text(f'host edits for {relative}\n')
        legacy = {**LOCAL, **HOST}
        originals = {relative: (self.repo / source).read_bytes() for relative, source in legacy.items()}
        for relative, source in legacy.items():
            destination = self.target / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.symlink_to(self.repo / source)
        for relative, source in TRACKED.items():  # Relative links, as Stow creates them.
            destination = self.target / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.symlink_to(os.path.relpath(self.repo / source, destination.parent))
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        backup, = (self.target / '.local/state/dotfiles/backups').iterdir()
        self.assertEqual(backup.stat().st_mode & 0o777, 0o700)
        for relative, source in legacy.items():
            path = self.target / relative
            self.assertFalse(path.is_symlink())
            self.assertEqual(path.read_bytes(), originals[relative])
            self.assertEqual((backup / relative).read_bytes(), originals[relative])
            self.assertEqual((self.repo / source).read_bytes(), originals[relative])
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        for relative, source in TRACKED.items():
            self.assertEqual((self.target / relative).resolve(), self.repo / source)
        self.run_stow()
        for relative in HOST:
            self.assertFalse((self.target / relative).is_symlink())

    def test_broken_or_foreign_local_link_fails_before_writes(self):
        for relative in ('.gitconfig.local', CONFIG):
            source = {**LOCAL, **HOST}[relative]
            legacy = self.repo / source
            legacy.unlink(missing_ok=True)
            link = self.target / relative
            link.parent.mkdir(parents=True, exist_ok=True)
            for destination in (self.root / 'foreign', legacy):
                with self.subTest(relative=relative, destination=destination):
                    link.symlink_to(destination)
                    result = self.run_config()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertTrue(link.is_symlink())
                    self.assertFalse((self.target / '.zshrc.local').exists())
                    link.unlink()

    def test_config_changed_after_preview_is_preserved(self):
        spec = importlib.util.spec_from_file_location('local_config', self.repo / '_scripts/local-config.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        config = self.target / CONFIG
        config.parent.mkdir()
        config.symlink_to(self.repo / HOST[CONFIG])
        changes = module.plan(self.target)
        original = config.read_bytes()
        config.write_bytes(original + b'# Concurrent app edit\n')
        with self.assertRaisesRegex(ValueError, 'Settings changed during migration'):
            module.install(self.target, changes)
        self.assertTrue(config.is_symlink())
        self.assertEqual(config.read_bytes(), original + b'# Concurrent app edit\n')
        backup, = (self.target / '.local/state/dotfiles/backups').iterdir()
        self.assertEqual((backup / CONFIG).read_bytes(), original)

    def test_stow_keeps_previously_untracked_backups_local(self):
        source = self.repo / 'STOWED/agents/.codex/config.toml.bak'
        source.write_text('untracked backup\n')
        self.run_stow()
        self.assertFalse((self.target / '.codex/config.toml.bak').exists())
        self.assertTrue((self.target / '.codex/hooks.json.bak').is_symlink())


if __name__ == '__main__':
    unittest.main()
