#!/usr/bin/env python3
"""CLI and activation tests use only temporary synthetic data."""
import contextlib
import io
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import uuid

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'STOWED/agents/.local/share/imessage-todo'
sys.path.insert(0, str(SOURCE))
import inbox_cli
from inbox import Inbox


class CliTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.db = self.root / 'state/inbox.sqlite3'
        self.activation = self.root / 'config/capture-mode.json'
        self.env = patch.dict(os.environ, {'IMESSAGE_TODO_INBOX': str(self.db)})
        self.env.start()
        self.addCleanup(self.env.stop)
        self.marker = patch.object(inbox_cli, 'ACTIVATION', self.activation)
        self.marker.start()
        self.addCleanup(self.marker.stop)

    def run_cli(self, args, payload=None):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err), patch('sys.stdin', io.StringIO(json.dumps(payload) if payload else '')):
            code = inbox_cli.main(args)
        return code, out.getvalue(), err.getvalue()

    def test_capture_requires_host_activation_and_returns_durable_uuid(self):
        payload = dict(title='Fixture task', request_id=str(uuid.uuid4()))
        code, output, error = self.run_cli(['capture', '--json-stdin'], payload)
        self.assertEqual(code, 2)
        self.assertIn('NOT CAPTURED', error)
        self.assertFalse(self.db.exists())
        self.assertEqual(self.run_cli(['add', '--json-stdin'], payload)[0], 0)
        self.assertEqual(self.run_cli(['cutover', '--migration-reviewed', '--devices-reviewed'])[0], 0)
        code, output, error = self.run_cli(['capture', '--json-stdin'], payload)
        self.assertEqual(code, 0, error)
        item = json.loads(output)
        self.assertEqual(Inbox(self.db).get(item['id'])['title'], 'Fixture task')
        self.assertEqual(len(Inbox(self.db).list_items()), 1)
        marker = json.loads(self.activation.read_text())
        marker['host'] = 'another-host'
        self.activation.write_text(json.dumps(marker))
        self.assertEqual(self.run_cli(['capture', '--json-stdin'], payload)[0], 2)

    def test_backup_restore_release_and_export(self):
        self.run_cli(['add', 'Fixture'])
        code, output, error = self.run_cli(['backup', str(self.root / 'backups')])
        self.assertEqual(code, 0, error)
        code, restored, error = self.run_cli(['restore', output.strip(), '--writers-stopped'])
        self.assertEqual(code, 0, error)
        self.assertTrue(json.loads(restored)['publication_hold'])
        self.assertEqual(self.run_cli(['recovery-release', '--history-reconciled', '--writers-stopped'])[0], 0)
        self.assertEqual(self.run_cli(['export', str(self.root / 'export/tasks.json')])[0], 0)
        self.assertEqual(len(json.loads((self.root/'export/tasks.json').read_text())['items']), 1)

    def test_app_config_and_reviewable_launchagent_no_activation(self):
        config = self.root / 'config/app.json'
        code, output, error = self.run_cli(['app-config', '--config', str(config), '--origin', 'https://inbox.example.ts.net', '--owner-login', 'fixture@example.test'])
        self.assertEqual(code, 0, error)
        self.assertFalse(json.loads(config.read_text())['promotion_enabled'])
        venv = self.root / 'venv'
        (venv/'bin').mkdir(parents=True)
        (venv/'bin/python').touch()
        plist = self.root/'generated/inbox.plist'
        with patch.object(subprocess, 'run') as run:
            self.assertEqual(self.run_cli(['app-login', '--config', str(config), '--venv', str(venv), '--output', str(plist)])[0], 0)
            run.assert_not_called()
        data = plistlib.loads(plist.read_bytes())
        self.assertTrue(data['RunAtLoad'])
        self.assertEqual(data['ProgramArguments'][0], str(venv/'bin/python'))
        self.assertNotIn('OPENAI_API_KEY', data['EnvironmentVariables'])

    def test_killed_capture_batch_rolls_back_on_restart(self):
        Inbox(self.db).initialize()
        script = '''import os,sys
from pathlib import Path
sys.path.insert(0,sys.argv[1])
from inbox import Inbox
store=Inbox(Path(sys.argv[2]))
original=store._receipt
def crash(*args,**kwargs):
 original(*args,**kwargs)
 os._exit(73)
store._receipt=crash
store.add('Interrupted fixture',request_id='00000000-0000-4000-8000-000000000001')
'''
        result = subprocess.run([sys.executable, '-B', '-c', script, str(SOURCE), str(self.db)], capture_output=True)
        self.assertEqual(result.returncode, 73, result.stderr)
        # A read-write open lets SQLite recover the hot journal before readonly readers.
        Inbox(self.db).initialize()
        self.assertEqual(Inbox(self.db).counts()['items'], 0)
        self.assertEqual(Inbox(self.db).counts()['source_receipts'], 0)


if __name__ == '__main__':
    unittest.main()
