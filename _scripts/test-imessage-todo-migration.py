#!/usr/bin/env python3
"""Migration uses only synthetic exports and temporary SQLite files."""
import contextlib
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'STOWED/agents/.local/share/imessage-todo'))
from inbox import Inbox, InboxError, Conflict
from migration import migrate


class MigrationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name).resolve()
        self.legacy = self.root / 'legacy.sqlite3'
        with contextlib.closing(sqlite3.connect(self.legacy)) as con:
            con.executescript("CREATE TABLE metadata(key TEXT PRIMARY KEY,value TEXT); INSERT INTO metadata VALUES ('schema_version','2'); CREATE TABLE occurrence_decisions(occurrence_hash TEXT PRIMARY KEY,candidate_hash TEXT,source_hash TEXT,decision TEXT,decided_at TEXT,issue_url TEXT);")
            con.executemany('INSERT INTO occurrence_decisions VALUES (?,?,?,?,?,?)', [('a','ca','sa','captured','2026-01-01T00:00:00Z','https://github.com/test/intake/issues/1'), ('b','cb','sb','captured','2026-01-01T00:00:00Z','https://github.com/test/intake/issues/2'), ('c','cc','sc','dismissed','2026-01-01T00:00:00Z',None), ('d','cd','sd','approved','2026-01-01T00:00:00Z',None)])
            con.commit()
        self.legacy.chmod(0o600)
        self.issues = [dict(url=f'https://github.com/test/intake/issues/{i}',title=f'Fixture {i}',body='Approved content https://x.com/fixture/status/123\n- iMessage-Todo-Source: `sha256:' + str(i)*64 + '`',labels=['explore','unknown-label'],createdAt='2026-01-01T00:00:00Z',updatedAt='2026-01-02T00:00:00Z',state='OPEN',stateReason=None) for i in (1,2)]
        self.export = self.root / 'github.json'
        self.envelope = dict(complete=True,repository='test/intake',pages=[dict(issues=self.issues,has_next_page=False,end_cursor=None)])
        self.save()
        self.inbox = Inbox(self.root/'private/inbox.sqlite3')

    def save(self):
        self.export.write_text(json.dumps(self.envelope))

    def run_migration(self, **kwargs):
        return migrate(self.inbox,self.legacy,self.export,[self.issues[0]['url']],**kwargs)

    def tearDown(self):
        self.temp.cleanup()

    def test_dry_run_no_write_and_unresolved(self):
        before = self.legacy.read_bytes()
        result = self.run_migration()
        self.assertFalse(result['applied'])
        self.assertEqual(result['new_items'],1)
        self.assertEqual(result['legacy_receipts'],4)
        self.assertEqual(result['unresolved_approved'],['d'])
        self.assertEqual(result['source_marker_receipts'],2)
        self.assertFalse(self.inbox.path.parent.exists())
        self.assertEqual(self.legacy.read_bytes(),before)

    def test_apply_all_receipts_selected_content_and_rerun(self):
        result = self.run_migration(apply=True,backup_directory=self.root/'backups')
        self.assertEqual(result['receipt_coverage'],4)
        self.assertEqual(result['verified_github_receipts'],2)
        self.assertEqual(result['verified_marker_receipts'],2)
        self.assertTrue(Path(result['legacy_backup']).is_file())
        self.assertEqual(self.inbox.counts()['items'],1)
        self.assertEqual(self.inbox.counts()['source_receipts'],8)
        imported = self.inbox.list_items()[0]
        self.assertEqual(imported['source_date'],self.issues[0]['createdAt'])
        self.assertEqual(imported['urls'], ['https://x.com/fixture/status/123'])
        self.assertEqual(imported['updated_at'],self.issues[0]['updatedAt'])
        changed = self.inbox.edit(imported['id'],1,{'title':'Local edit'})
        self.issues[0]['title']='Remote drift'
        self.save()
        rerun = self.run_migration(apply=True,backup_directory=self.root/'backups')
        self.assertEqual(rerun['source_drift'],[self.issues[0]['url']])
        self.assertEqual(self.inbox.get(imported['id']),changed)
        self.assertEqual(self.inbox.counts()['source_receipts'],8)
        # Later selection attaches all retained receipt-only references.
        migrate(self.inbox,self.legacy,self.export,[i['url'] for i in self.issues],apply=True,backup_directory=self.root/'backups')
        self.assertEqual(self.inbox.counts()['items'],2)
        for receipt in self.inbox.receipts():
            if receipt['legacy_url'] == self.issues[1]['url']:
                self.assertIsNotNone(receipt['item_id'])

    def test_incomplete_scan_blocks_even_dry_run(self):
        for changes in ({'complete':False}, {'pages':[]}, {'pages':[dict(issues=self.issues,has_next_page=True,end_cursor='cursor')]}):
            original=self.envelope
            self.envelope=original|changes
            self.save()
            with self.assertRaises(InboxError):
                self.run_migration(apply=True,backup_directory=self.root/'backups')
            self.assertFalse((self.root/'backups').exists())
            self.envelope=original

    def test_native_paginated_graphql(self):
        self.envelope=[{'data':{'repository':{'nameWithOwner':'test/intake','issues':{'nodes':[issue], 'pageInfo':{'hasNextPage':index==0,'endCursor':f'cursor{index}'}}}}} for index,issue in enumerate(self.issues)]
        self.save()
        self.assertEqual(self.run_migration()['scanned_issues'],2)
        self.envelope[1]['data']['repository']['nameWithOwner']='other/repo'
        self.save()
        with self.assertRaises(InboxError):
            self.run_migration()

    def test_ambiguous_closure_labels_and_conflicting_markers(self):
        self.issues[0]['state']='CLOSED'
        self.issues[0]['labels']=['explore','implement','extra']
        self.save()
        report=self.run_migration()
        self.assertEqual(report['ambiguous_closures'],[self.issues[0]['url']])
        self.assertEqual(report['ambiguous_workflows'],[self.issues[0]['url']])
        self.issues[1]['body']=self.issues[0]['body']
        self.save()
        with self.assertRaises(Conflict):
            self.run_migration()

    def test_existing_decision_conflict_aborts_whole_import(self):
        self.inbox.capture_batch([], [dict(source_key='messages:a',candidate_hash='ca',source_hash='sa')])
        self.assertEqual(self.run_migration()['receipt_conflicts'],['messages:a'])
        with self.assertRaises(Conflict):
            self.run_migration(apply=True,backup_directory=self.root/'backups')
        self.assertEqual(self.inbox.counts()['items'],0)
        self.assertEqual(self.inbox.counts()['source_receipts'],1)

    def test_case_normalization_and_graphql_label_completeness(self):
        self.run_migration(apply=True,backup_directory=self.root/'backups')
        self.envelope['repository'] = 'TEST/Intake'
        self.issues[0]['url'] = self.issues[0]['url'].replace('test/intake','TEST/Intake')
        self.issues[0]['labels'] = {'nodes':[{'name':'explore'}], 'pageInfo':{'hasNextPage':False}}
        self.save()
        self.run_migration(apply=True,backup_directory=self.root/'backups')
        self.assertEqual(self.inbox.counts()['items'],1)
        self.issues[0]['labels']['pageInfo']['hasNextPage'] = True
        self.save()
        with self.assertRaises(InboxError):
            self.run_migration()

    def test_changed_legacy_receipt_url_conflicts_on_rerun(self):
        self.run_migration(apply=True,backup_directory=self.root/'backups')
        with contextlib.closing(sqlite3.connect(self.legacy)) as con:
            con.execute("UPDATE occurrence_decisions SET issue_url=? WHERE occurrence_hash='a'", (self.issues[1]['url'],))
            con.commit()
        report = migrate(self.inbox,self.legacy,self.export,[])
        self.assertEqual(report['receipt_conflicts'],['messages:a'])
        with self.assertRaises(Conflict):
            migrate(self.inbox,self.legacy,self.export,[],apply=True,backup_directory=self.root/'backups')
        receipt = next(r for r in self.inbox.receipts() if r['source_key']=='messages:a')
        self.assertEqual(receipt['legacy_url'],self.issues[0]['url'])

    def test_apply_requires_backup_directory(self):
        with self.assertRaises(InboxError):
            self.run_migration(apply=True)
        self.assertFalse(self.inbox.path.parent.exists())


if __name__ == '__main__':
    unittest.main()
