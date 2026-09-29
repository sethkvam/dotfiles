#!/usr/bin/env python3
"""Verify the Codex drift check compares only seed settings and never writes."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SEED = '''model = "chosen-model"
model_reasoning_effort = "high"
approvals_reviewer = "user"
sandbox_mode = "workspace-write"

[shell_environment_policy]
inherit = "core"

[tui]
terminal_title = []
'''


class DriftCheckTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='dotfiles-drift-check-')
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.repo = root / 'checkout with spaces'
        (self.repo / '_scripts').mkdir(parents=True)
        (self.repo / '_templates/codex').mkdir(parents=True)
        shutil.copy2(ROOT / '_scripts/local-config-drift-check.py', self.repo / '_scripts')
        (self.repo / '_templates/codex/config.toml').write_text(SEED)
        self.target = root / 'home'
        self.config = self.target / '.codex/config.toml'
        self.config.parent.mkdir(parents=True)

    def run_check(self, *args):
        return subprocess.run(['python3', '-B', str(self.repo / '_scripts/local-config-drift-check.py'),
                               '--target', str(self.target), *args], capture_output=True, text=True)

    def test_app_owned_keys_do_not_count_as_drift(self):
        self.config.write_text(SEED + '[projects."/private/project"]\ntrust_level = "trusted"\n'
                               '[hooks.state."/x:stop:0:0"]\ntrusted_hash = "sha256:secret"\n')
        before = self.config.read_bytes()
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('All 5 seed settings match', result.stdout)
        self.assertEqual(self.config.read_bytes(), before)

    def test_reports_changed_and_missing_keys_without_values_by_default(self):
        self.config.write_text('model = "chosen-model"\napprovals_reviewer = "guardian_subagent"\n'
                               '[tui]\nterminal_title = []\n[shell_environment_policy]\n')
        result = self.run_check()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout.splitlines()[:3], [
            'differs  approvals_reviewer',
            'missing  sandbox_mode',
            'missing  shell_environment_policy.inherit',
        ])
        self.assertIn('3 of 5 seed settings drifted', result.stdout)
        self.assertNotIn('guardian_subagent', result.stdout)

    def test_reasoning_effort_changes_are_expected(self):
        self.config.write_text(SEED.replace('"high"', '"low"'))
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('All 5 seed settings match', result.stdout)

    def test_show_values_prints_both_sides(self):
        self.config.write_text(SEED.replace('"user"', '"guardian_subagent"'))
        result = self.run_check('--show-values')
        self.assertEqual(result.returncode, 1)
        self.assertIn("seed: 'user'", result.stdout)
        self.assertIn("live: 'guardian_subagent'", result.stdout)

    def test_linked_config_is_read_through_the_link(self):
        source = self.repo / 'linked-config.toml'
        source.write_text(SEED)
        self.config.symlink_to(source)
        self.assertEqual(self.run_check().returncode, 0)

    def test_missing_or_invalid_config_is_an_error(self):
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn('Missing file', result.stderr)
        self.config.write_text('model = \n')
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn('Invalid TOML', result.stderr)


if __name__ == '__main__':
    unittest.main()
