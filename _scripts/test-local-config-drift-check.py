#!/usr/bin/env python3
"""Verify both drift checks compare only seed settings and never write."""
import json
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
CLAUDE_SEED = {
    '$schema': 'https://json.schemastore.org/claude-code-settings.json',
    'env': {'CLAUDE_CODE_DISABLE_TERMINAL_TITLE': '1'},
    'sandbox': {'enabled': True, 'allowUnsandboxedCommands': False},
}


class DriftCheckTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='dotfiles-drift-check-')
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name).resolve()
        self.repo = root / 'checkout with spaces'
        (self.repo / '_scripts').mkdir(parents=True)
        (self.repo / '_templates/codex').mkdir(parents=True)
        shutil.copy2(ROOT / '_scripts/local-config-drift-check.py', self.repo / '_scripts')
        (self.repo / '_templates/codex/config.toml').write_text(SEED)
        self.claude_seed = self.repo / '_templates/claude/settings.json'
        self.claude_seed.parent.mkdir(parents=True)
        self.claude_seed.write_text(json.dumps(CLAUDE_SEED))
        self.target = root / 'home'
        self.config = self.target / '.codex/config.toml'
        self.config.parent.mkdir(parents=True)
        self.claude = self.target / '.claude/settings.json'
        self.claude.parent.mkdir(parents=True)
        self.claude.write_text(json.dumps(CLAUDE_SEED))

    def run_check(self, *args):
        return subprocess.run(['python3', '-B', str(self.repo / '_scripts/local-config-drift-check.py'),
                               '--target', str(self.target), *args], capture_output=True, text=True)

    def test_app_owned_keys_do_not_count_as_drift(self):
        self.config.write_text(SEED + '[projects."/private/project"]\ntrust_level = "trusted"\n'
                               '[hooks.state."/x:stop:0:0"]\ntrusted_hash = "sha256:secret"\n')
        claude = json.loads(self.claude.read_text())
        claude['env']['PRIVATE_HOST_VALUE'] = 'private-sentinel'
        claude['sandbox']['excludedCommands'] = ['private-command']
        claude['permissions'] = {'allow': ['private-rule']}
        claude['enabledPlugins'] = {'private-plugin': True}
        self.claude.write_text(json.dumps(claude))
        before = {path: path.read_bytes() for path in self.target.rglob('*') if path.is_file()}
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('All 5 seed settings match', result.stdout)
        self.assertIn(f'All 3 seed settings match {self.claude}', result.stdout)
        self.assertNotIn('private-', result.stdout + result.stderr)
        after = {path: path.read_bytes() for path in self.target.rglob('*') if path.is_file()}
        self.assertEqual(after, before)

    def test_reports_changed_and_missing_keys_without_values_by_default(self):
        self.config.write_text('model = "chosen-model"\napprovals_reviewer = "guardian_subagent"\n'
                               '[tui]\nterminal_title = []\n[shell_environment_policy]\n')
        result = self.run_check()
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout.splitlines()[:3], [
            'differs  .codex/config.toml: approvals_reviewer',
            'missing  .codex/config.toml: sandbox_mode',
            'missing  .codex/config.toml: shell_environment_policy.inherit',
        ])
        self.assertIn('3 of 5 seed settings drifted', result.stdout)
        self.assertNotIn('guardian_subagent', result.stdout)

    def test_claude_reports_changed_and_missing_keys_without_values(self):
        self.config.write_text(SEED)
        self.claude.write_text(json.dumps({
            'env': {'CLAUDE_CODE_DISABLE_TERMINAL_TITLE': 'private-sentinel'},
            'sandbox': {'enabled': False},
        }))
        before = self.claude.read_bytes()
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('differs  .claude/settings.json: env.CLAUDE_CODE_DISABLE_TERMINAL_TITLE',
                      result.stdout)
        self.assertIn('differs  .claude/settings.json: sandbox.enabled', result.stdout)
        self.assertIn('missing  .claude/settings.json: sandbox.allowUnsandboxedCommands',
                      result.stdout)
        self.assertIn(f'3 of 3 seed settings drifted in {self.claude}', result.stdout)
        self.assertNotIn('private-sentinel', result.stdout + result.stderr)
        self.assertNotIn('seed:', result.stdout)
        self.assertEqual(self.claude.read_bytes(), before)

    def test_claude_schema_metadata_is_ignored(self):
        self.config.write_text(SEED)
        for schema in (None, 'https://example.test/other-schema.json'):
            with self.subTest(schema=schema):
                claude = json.loads(self.claude.read_text())
                claude.pop('$schema', None)
                if schema is not None:
                    claude['$schema'] = schema
                self.claude.write_text(json.dumps(claude))
                result = self.run_check()
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('All 3 seed settings match', result.stdout)

    def test_claude_missing_or_non_object_parent_reports_missing_keys(self):
        self.config.write_text(SEED)
        for parent in ({}, None, [], 'private-sentinel'):
            with self.subTest(parent=parent):
                self.claude.write_text(json.dumps({
                    'env': CLAUDE_SEED['env'], 'sandbox': parent,
                }))
                result = self.run_check()
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertIn('missing  .claude/settings.json: sandbox.enabled', result.stdout)
                self.assertIn('missing  .claude/settings.json: sandbox.allowUnsandboxedCommands',
                              result.stdout)
                self.assertIn('2 of 3 seed settings drifted', result.stdout)
                self.assertNotIn('private-sentinel', result.stdout + result.stderr)

    def test_claude_booleans_are_distinct_from_numbers(self):
        self.config.write_text(SEED)
        claude = json.loads(self.claude.read_text())
        claude['sandbox'] = {'enabled': 1, 'allowUnsandboxedCommands': 0}
        self.claude.write_text(json.dumps(claude))
        result = self.run_check()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('2 of 3 seed settings drifted', result.stdout)

    def test_reasoning_effort_changes_are_expected(self):
        self.config.write_text(SEED.replace('"high"', '"low"'))
        result = self.run_check()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('All 5 seed settings match', result.stdout)

    def test_show_values_prints_both_sides(self):
        self.config.write_text(SEED.replace('"user"', '"guardian_subagent"'))
        self.claude.write_text(json.dumps({
            'env': {'CLAUDE_CODE_DISABLE_TERMINAL_TITLE': '0'},
            'sandbox': {'enabled': False},
        }))
        result = self.run_check('--show-values')
        self.assertEqual(result.returncode, 1)
        self.assertIn("seed: 'user'", result.stdout)
        self.assertIn("live: 'guardian_subagent'", result.stdout)
        self.assertIn("seed: '1'", result.stdout)
        self.assertIn("live: '0'", result.stdout)
        self.assertIn('seed: True', result.stdout)
        self.assertIn('live: False', result.stdout)
        self.assertIn('live: (absent)', result.stdout)

    def test_linked_config_is_read_through_the_link(self):
        source = self.repo / 'linked-config.toml'
        source.write_text(SEED)
        self.config.symlink_to(source)
        claude_source = self.repo / 'linked-settings.json'
        claude_source.write_text(json.dumps(CLAUDE_SEED))
        self.claude.unlink()
        self.claude.symlink_to(claude_source)
        self.assertEqual(self.run_check().returncode, 0)
        self.assertTrue(self.config.is_symlink())
        self.assertTrue(self.claude.is_symlink())
        self.assertEqual(source.read_text(), SEED)
        self.assertEqual(json.loads(claude_source.read_text()), CLAUDE_SEED)

    def test_missing_or_invalid_config_is_an_error(self):
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn('Missing file', result.stderr)
        self.config.write_text('model = \n')
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn('Invalid TOML', result.stderr)

    def test_missing_or_invalid_claude_config_is_an_error(self):
        self.config.write_text(SEED)
        self.claude.unlink()
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn(f'Missing file: {self.claude}', result.stderr)
        for content, message in (
            (b'{"sandbox":', 'Invalid JSON'),
            (b'{"extra": NaN}', 'Invalid JSON'),
            (b'{"extra": Infinity}', 'Invalid JSON'),
            (b'{"extra": -Infinity}', 'Invalid JSON'),
            (b'[]', 'Expected a settings object'),
            (b'null', 'Expected a settings object'),
            (b'"private-sentinel"', 'Expected a settings object'),
            (b'\xff', 'Invalid text encoding'),
        ):
            with self.subTest(content=content):
                self.claude.write_bytes(content)
                result = self.run_check()
                self.assertEqual(result.returncode, 2)
                self.assertIn(message, result.stderr)
                self.assertNotIn('private-sentinel', result.stdout + result.stderr)
                self.assertIn(f'All 5 seed settings match {self.config}', result.stdout)
                self.assertEqual(self.claude.read_bytes(), content)
        self.claude.unlink()
        self.claude.mkdir()
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn(f'Cannot read {self.claude}', result.stderr)

    def test_missing_or_invalid_claude_seed_is_an_error(self):
        self.config.write_text(SEED)
        self.claude_seed.unlink()
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn(f'Missing file: {self.claude_seed}', result.stderr)
        for content in ('{', '[]'):
            with self.subTest(content=content):
                self.claude_seed.write_text(content)
                result = self.run_check()
                self.assertEqual(result.returncode, 2)
                self.assertIn(str(self.claude_seed), result.stderr)

    def test_errors_take_precedence_over_drift_and_both_files_are_checked(self):
        self.config.write_text(SEED.replace('"user"', '"guardian_subagent"'))
        self.claude.write_text('{')
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn('1 of 5 seed settings drifted', result.stdout)
        self.assertIn('Invalid JSON', result.stderr)

        self.config.write_text('model = \n')
        self.claude.write_text(json.dumps({'sandbox': CLAUDE_SEED['sandbox']}))
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn('Invalid TOML', result.stderr)
        self.assertIn('1 of 3 seed settings drifted', result.stdout)

        self.claude.write_text('{')
        result = self.run_check()
        self.assertEqual(result.returncode, 2)
        self.assertIn('Invalid TOML', result.stderr)
        self.assertIn('Invalid JSON', result.stderr)


if __name__ == '__main__':
    unittest.main()
