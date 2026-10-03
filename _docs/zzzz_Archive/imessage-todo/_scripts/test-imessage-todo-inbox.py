#!/usr/bin/env python3
"""Real temporary SQLite tests. Never reads personal state."""
import concurrent.futures
import contextlib
import json
import subprocess
import os
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'STOWED/agents/.local/share/imessage-todo'))
from inbox import Inbox, InboxError, Conflict, NotFound


def interrupted_backup(path, directory):
    box = Inbox(Path(path))
    box._copy = lambda *args: os._exit(17)
    box.backup(Path(directory))


def interrupted_restore(path, backup):
    original_replace = os.replace
    def replace_and_exit(source, destination):
        original_replace(source, destination)
        os._exit(19)
    os.replace = replace_and_exit
    Inbox(Path(path)).restore(Path(backup))


def interrupted_before_restore_replace(path, backup):
    os.replace = lambda *args: os._exit(21)
    Inbox(Path(path)).restore(Path(backup))


class InboxTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name).resolve()
        self.inbox = Inbox(self.root / 'private/inbox.sqlite3')

    def tearDown(self):
        self.temp.cleanup()

    def add(self, title='Synthetic task', **kwargs):
        return self.inbox.add(title, request_id=str(uuid.uuid4()), **kwargs)

    def test_edit_receipt_survives_response_loss_restart_and_later_edits(self):
        item = self.add()
        request_id = str(uuid.uuid4())
        changes = {'state': 'done'}
        committed = self.inbox.edit(item['id'], item['revision'], changes, request_id=request_id)
        later = self.inbox.edit(item['id'], committed['revision'], {'title': 'Later edit'})
        restarted = Inbox(self.inbox.path)
        self.assertEqual(restarted.edit(item['id'], item['revision'], changes, request_id=request_id), committed)
        self.assertEqual(restarted.get(item['id']), later)
        with self.assertRaises(Conflict):
            restarted.edit(item['id'], item['revision'], {'state': 'archived'}, request_id=request_id)

    def test_edit_receipt_is_atomic_and_preserved_by_backup_restore(self):
        item = self.add()
        request_id = str(uuid.uuid4())
        with self.assertRaises(InboxError):
            self.inbox.edit(item['id'], item['revision'], {'title': ''}, request_id=request_id)
        committed = self.inbox.edit(item['id'], item['revision'], {'state': 'done'}, request_id=request_id)
        backup = self.inbox.backup(self.root / 'backups')
        self.inbox.restore(backup)
        self.assertEqual(self.inbox.edit(item['id'], item['revision'], {'state': 'done'}, request_id=request_id), committed)

    def test_concurrent_native_edit_retries_increment_revision_once(self):
        item = self.add()
        request_id = str(uuid.uuid4())
        def retry(_):
            return self.inbox.edit(item['id'], item['revision'], {'state': 'done'}, request_id=request_id)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as workers:
            results = list(workers.map(retry, range(8)))
        self.assertTrue(all(result == results[0] for result in results))
        self.assertEqual(self.inbox.get(item['id'])['revision'], item['revision'] + 1)

    def test_missing_reads_never_create(self):
        self.assertEqual(self.inbox.list_items(), [])
        self.assertEqual(self.inbox.receipts(), [])
        with self.assertRaises(NotFound):
            self.inbox.get('missing')
        self.assertFalse(self.inbox.path.parent.exists())

    def test_atomic_rollback(self):
        captures = [dict(title='First', sources=[dict(source_key='messages:a')]), dict(title='', sources=[dict(source_key='messages:b')])]
        with self.assertRaises(InboxError):
            self.inbox.capture_batch(captures)
        self.assertEqual(self.inbox.counts()['items'], 0)
        self.assertEqual(self.inbox.receipts(), [])
        with self.assertRaises(RuntimeError), self.inbox.transaction() as con:
            con.execute("INSERT INTO metadata VALUES ('rollback','yes')")
            raise RuntimeError('fixture interruption')
        with self.inbox.read() as con:
            self.assertIsNone(con.execute("SELECT value FROM metadata WHERE key='rollback'").fetchone())

    def test_duplicate_concurrent_request_and_restart(self):
        request = str(uuid.uuid4())
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            results = list(pool.map(lambda _: Inbox(self.inbox.path).add('Task', request_id=request), range(16)))
        self.assertEqual(len({item['id'] for item in results}), 1)
        self.assertEqual(Inbox(self.inbox.path).counts()['items'], 1)
        changed = self.inbox.edit(results[0]['id'], 1, {'title':'Edited'})
        self.assertEqual(self.inbox.add('Original retry', request_id=request), changed)

    def test_receipt_conflicts_rollback_all(self):
        one = self.inbox.capture_batch([dict(title='One', sources=[dict(source_key='messages:a')])])[0]
        self.inbox.capture_batch([dict(title='Two', sources=[dict(source_key='messages:b')])])
        with self.assertRaises(Conflict):
            self.inbox.capture_batch([dict(title='Merged', sources=[dict(source_key='messages:a'), dict(source_key='messages:b')])], [dict(source_key='messages:c')])
        self.assertEqual(len(self.inbox.receipts()), 2)
        self.assertEqual(self.inbox.get(one['id'])['title'], 'One')

    def test_stale_edit_and_states(self):
        item = self.add()
        updated = self.inbox.edit(item['id'], 1, {'state':'done'})
        with self.assertRaises(Conflict):
            self.inbox.edit(item['id'], 1, {'title':'stale'})
        self.assertEqual(self.inbox.edit(item['id'], updated['revision'], {'state':'active'})['state'], 'active')
        with self.inbox.transaction() as con:
            con.execute("UPDATE items SET state='promoted' WHERE id=?", (item['id'],))
        with self.assertRaises(Conflict):
            self.inbox.edit(item['id'], 3, {'state':'active'})

    def test_approved_transitions(self):
        with self.inbox.transaction() as con:
            self.inbox._receipt(con, dict(source_key='messages:a'), 'approved')
            self.inbox._receipt(con, dict(source_key='messages:b'), 'approved')
        self.inbox.capture_batch([dict(title='Approved again', sources=[dict(source_key='messages:a')])], [dict(source_key='messages:b')])
        self.assertEqual([r['decision'] for r in self.inbox.receipts()], ['captured', 'dismissed'])

    def test_backup_restore_export_parity(self):
        item = self.add(notes='Approved fixture', labels=['test'], urls=['https://example.com'])
        self.inbox.capture_batch([], [dict(source_key='messages:declined')])
        backup = self.inbox.backup(self.root / 'backups')
        expected = self.inbox.get(item['id'])
        self.inbox.edit(item['id'], 1, {'notes':'Later local edit'})
        restored = self.inbox.restore(backup)
        self.assertTrue(restored['verified'])
        self.assertEqual(self.inbox.get(item['id']), expected)
        self.assertEqual(Inbox(Path(restored['preserved_path'])).get(item['id'])['notes'], 'Later local edit')
        output = self.inbox.export_json(self.root / 'export/items.json')
        data = json.loads(output.read_text())
        self.assertEqual(len(data['items']), 1)
        self.assertEqual(len(data['source_receipts']), 2)
        self.assertEqual(self.inbox.last_backup(), str(backup))
        self.assertEqual(output.stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.inbox.path.parent.stat().st_mode & 0o777, 0o700)
        with self.assertRaises(InboxError):
            self.inbox.export_json(output)

    def test_restore_holds_publication_and_quarantines_unsent(self):
        item = self.add()
        with self.inbox.transaction() as con:
            con.execute("INSERT INTO deliveries VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)", ('op',item['id'],'test/repo',1,'Draft','Body','[]','queued',0,None,None,'2026-01-01','2026-01-01'))
        backup = self.inbox.backup(self.root / 'backups')
        restored = self.inbox.restore(backup)
        self.assertTrue(restored['publication_hold'])
        with self.inbox.read() as con:
            self.assertEqual(con.execute("SELECT value FROM metadata WHERE key='restore_publication_hold'").fetchone()[0], '1')
            self.assertEqual(con.execute("SELECT status FROM deliveries WHERE operation_id='op'").fetchone()[0], 'needs-reconciliation')

    def test_interrupted_backup_keeps_last_successful_receipt(self):
        self.add()
        first = self.inbox.backup(self.root / 'backups')
        process = subprocess.run([sys.executable, '-B', __file__, '--interrupt', 'interrupted_backup', str(self.inbox.path), str(self.root/'backups')], timeout=10)
        self.assertEqual(process.returncode,17)
        self.assertEqual(self.inbox.last_backup(),str(first))
        self.assertTrue(first.exists())

    def test_interrupted_restore_keeps_publication_hold(self):
        item = self.add()
        backup = self.inbox.backup(self.root / 'backups')
        self.inbox.edit(item['id'], 1, {'notes':'Post-backup work'})
        process = subprocess.run([sys.executable, '-B', __file__, '--interrupt', 'interrupted_restore', str(self.inbox.path), str(backup)], timeout=10)
        self.assertEqual(process.returncode,19)
        with self.inbox.read() as con:
            self.assertEqual(con.execute("SELECT value FROM metadata WHERE key='restore_publication_hold'").fetchone()[0],'1')
        preserved = list(self.inbox.path.parent.glob('inbox.sqlite3.pre-restore-*'))
        self.assertEqual(len(preserved),1)
        self.assertEqual(Inbox(preserved[0]).get(item['id'])['notes'],'Post-backup work')

    def test_preserved_file_independent_after_pre_replace_interruption(self):
        item = self.add()
        backup = self.inbox.backup(self.root / 'backups')
        changed = self.inbox.edit(item['id'], 1, {'notes':'Preserve this'})
        process = subprocess.run([sys.executable, '-B', __file__, '--interrupt', 'interrupted_before_restore_replace', str(self.inbox.path), str(backup)], timeout=10)
        self.assertEqual(process.returncode,21)
        self.inbox.edit(item['id'],changed['revision'],{'notes':'A later change'})
        preserved = list(self.inbox.path.parent.glob('inbox.sqlite3.pre-restore-*'))
        self.assertEqual(Inbox(preserved[0]).get(item['id'])['notes'],'Preserve this')

    def test_retention(self):
        self.add()
        for _ in range(3):
            self.inbox.backup(self.root / 'backups', keep=2)
        self.assertEqual(len(list((self.root / 'backups').glob('inbox-*.sqlite3'))), 2)

    def test_corrupt_newer_unknown_and_permissions_rejected(self):
        self.inbox.initialize()
        with contextlib.closing(sqlite3.connect(self.inbox.path)) as con:
            con.execute("UPDATE metadata SET value='999' WHERE key='schema_version'")
            con.commit()
        with self.assertRaises(InboxError):
            self.inbox.list_items()
        with self.assertRaises(InboxError):
            self.add()
        self.inbox.path.write_bytes(b'corrupt fixture')
        with self.assertRaises(InboxError):
            self.inbox.initialize()
        self.inbox.path.unlink()
        with contextlib.closing(sqlite3.connect(self.inbox.path)) as con:
            con.execute('CREATE TABLE unknown (id TEXT)')
        os.chmod(self.inbox.path, 0o600)
        with self.assertRaises(InboxError):
            self.inbox.initialize()
        self.inbox.path.unlink()
        self.inbox.initialize()
        os.chmod(self.inbox.path, 0o644)
        with self.assertRaises(InboxError):
            self.inbox.list_items()

    def test_restore_bad_backup_preserves_live(self):
        item = self.add()
        bad = self.root / 'bad.sqlite3'
        bad.write_bytes(b'bad backup')
        bad.chmod(0o600)
        with self.assertRaises(InboxError):
            self.inbox.restore(bad)
        self.assertEqual(self.inbox.get(item['id']), item)

    def test_literal_search_and_validation(self):
        item = self.add(title="100% 'literal'", urls=['https://example.com/a'])
        self.assertEqual(len(self.inbox.list_items(q="% '")), 1)
        self.assertEqual(len(self.inbox.list_items(q="' OR 1=1 --")), 0)
        for changes in ({'urls':['javascript:alert(1)']}, {'labels':['x'*81]}, {'notes':'x'*32001}, {'arbitrary':'x'}):
            with self.assertRaises(InboxError):
                self.inbox.edit(item['id'], 1, changes)


if __name__ == '__main__':
    if sys.argv[1:2] == ['--interrupt']:
        {'interrupted_backup': interrupted_backup, 'interrupted_restore': interrupted_restore,
         'interrupted_before_restore_replace': interrupted_before_restore_replace}[sys.argv[2]](*sys.argv[3:])
    else:
        unittest.main()
