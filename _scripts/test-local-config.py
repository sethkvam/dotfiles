#!/usr/bin/env python3
"""Verify local overrides stay local and tracked configuration stays linked."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
TRACKED = {
    '.codex/config.toml': 'STOWED/agents/.codex/config.toml',
    '.codex/hooks.json': 'STOWED/agents/.codex/hooks.json',
    '.codex/hooks.json.bak': 'STOWED/agents/.codex/hooks.json.bak',
    'Library/LaunchAgents/com.kvams.codex-limit-watch.plist':
        'STOWED/codex-limit-watch/Library/LaunchAgents/com.kvams.codex-limit-watch.plist',
}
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

    def test_seeds_only_local_overrides_and_preserves_edits(self):
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        for relative in TRACKED:
            self.assertFalse((self.target / relative).exists())
        local = self.target / '.gitconfig.local'
        local.write_text('host edit\n')
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(local.read_text(), 'host edit\n')
        self.assertFalse(local.is_symlink())
        self.assertEqual(local.stat().st_mode & 0o777, 0o600)

    def test_stow_and_local_helper_preserve_live_git_links(self):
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
        self.assertFalse((self.target / '.local/state/dotfiles/backups').exists())

    def test_migrates_only_untracked_overrides_with_backups(self):
        for relative, source in LOCAL.items():
            path = self.repo / source
            path.write_text(f'host edits for {relative}\n')
            (self.target / relative).symlink_to(path)
        result = self.run_config()
        self.assertEqual(result.returncode, 0, result.stderr)
        backup, = (self.target / '.local/state/dotfiles/backups').iterdir()
        for relative, source in LOCAL.items():
            path = self.target / relative
            self.assertFalse(path.is_symlink())
            self.assertEqual(path.read_bytes(), (self.repo / source).read_bytes())
            self.assertEqual((backup / relative).read_bytes(), path.read_bytes())
        self.run_stow()

    def test_broken_or_foreign_local_link_fails_before_writes(self):
        link = self.target / '.gitconfig.local'
        for destination in (self.root / 'foreign', self.repo / LOCAL['.gitconfig.local']):
            link.symlink_to(destination)
            result = self.run_config()
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(link.is_symlink())
            self.assertFalse((self.target / '.zshrc.local').exists())
            link.unlink()

    def test_stow_keeps_previously_untracked_backups_local(self):
        source = self.repo / 'STOWED/agents/.codex/config.toml.bak'
        source.write_text('untracked backup\n')
        self.run_stow()
        self.assertFalse((self.target / '.codex/config.toml.bak').exists())
        self.assertTrue((self.target / '.codex/hooks.json.bak').is_symlink())


if __name__ == '__main__':
    unittest.main()
