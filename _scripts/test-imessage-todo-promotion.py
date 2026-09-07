#!/usr/bin/env python3
"""Synthetic publication recovery tests. Never invokes a real GitHub client."""
from __future__ import annotations

import concurrent.futures
import contextlib
import copy
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest import mock
import uuid

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "STOWED/agents/.local/share/imessage-todo"))
from inbox import Inbox, Conflict, InboxError, NotFound
from promotion import Publisher, PromotionGitHubClient, PreSendFailure

REPO = "fixture/work"
URL = "https://github.com/fixture/work/issues/42"


class FakeClient:
    def __init__(self):
        self.created = []
        self.matches = []
        self.preflight_error = None
        self.create_error = None
        self.scan_error = None
        self.receipt = URL
        self.scans = 0
        self.on_create = None

    def preflight(self):
        if self.preflight_error:
            raise self.preflight_error

    def create_issue(self, draft):
        self.created.append(draft)
        if self.on_create:
            self.on_create()
        if self.create_error:
            raise self.create_error
        return self.receipt

    def find_marker(self, marker):
        self.scans += 1
        assert marker.startswith("<!-- imessage-todo-promotion:")
        if self.scan_error:
            raise self.scan_error
        return self.matches


class PromotionTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.inbox = Inbox(Path(self.tmp.name).resolve() / "inbox" / "inbox.sqlite3")
        self.item = self.inbox.add(
            "Implement fixture", "Approved notes", workflow="implement", labels=["test"],
            urls=["https://example.test/reference"], request_id=str(uuid.uuid4()),
        )
        self.client = FakeClient()
        self.publisher = Publisher(self.inbox, [REPO], lambda repo: self.client)
        self.preview = self.publisher.preview(self.item["id"], self.item["revision"], REPO)

    def ambiguous(self):
        self.client.create_error = TimeoutError("private response body")
        result = self.publisher.confirm(self.preview)
        self.assertEqual(result["status"], "needs-reconciliation")
        self.client.create_error = None
        return result

    def test_restore_before_publication_holds_new_delivery(self):
        backup = self.inbox.backup(self.inbox.path.parent / "backups")
        self.publisher.confirm(self.preview)
        self.inbox.restore(backup)
        with self.assertRaisesRegex(Conflict, "Restored inbox"):
            self.publisher.confirm(self.preview)
        self.assertEqual(len(self.client.created), 1)

    def test_restore_queued_delivery_reconciles_instead_of_recreating(self):
        self.client.preflight_error = RuntimeError()
        delivery = self.publisher.confirm(self.preview)
        backup = self.inbox.backup(self.inbox.path.parent / "backups")
        self.client.preflight_error = None
        self.publisher.retry(delivery["operation_id"])
        self.inbox.restore(backup)
        self.client.matches = [URL]
        self.assertEqual(self.publisher.retry(delivery["operation_id"])["status"], "succeeded")
        self.assertEqual(len(self.client.created), 1)
        self.assertEqual(self.client.scans, 1)

    def test_preview_is_exact_and_does_not_write_delivery(self):
        with self.inbox.read() as connection:
            self.assertEqual(connection.execute("SELECT COUNT(*) FROM deliveries").fetchone()[0], 0)
        self.assertEqual(self.preview["labels"], ["implement", "test"])
        self.assertIn(self.preview["operation_id"], self.preview["body"])
        self.assertIn("Approved notes", self.preview["body"])
        self.assertEqual(self.client.created, [])
        self.assertEqual(self.preview, self.publisher.preview(self.item["id"], 1, REPO))

    def test_success_and_duplicate_confirmation(self):
        result = self.publisher.confirm(self.preview)
        self.assertEqual(result["status"], "succeeded")
        self.assertEqual(result["attempts"], 1)
        item = self.inbox.get(self.item["id"])
        self.assertEqual((item["state"], item["external_url"]), ("promoted", URL))
        self.assertEqual(self.publisher.confirm(self.preview), result)
        self.assertEqual(len(self.client.created), 1)
        self.assertEqual(self.client.created[0].body, self.preview["body"])

    def test_preflight_failure_can_retry_create(self):
        self.client.preflight_error = RuntimeError("private subprocess output")
        result = self.publisher.confirm(self.preview)
        self.assertEqual((result["status"], result["attempts"]), ("failed", 0))
        self.assertEqual(self.client.created, [])
        self.assertNotIn("private", json.dumps(result))
        self.client.preflight_error = None
        self.assertEqual(self.publisher.retry(result["operation_id"])["status"], "succeeded")

    def test_demonstrable_pre_send_failure_can_retry(self):
        self.client.create_error = PreSendFailure("request not started")
        result = self.publisher.confirm(self.preview)
        self.assertEqual(result["status"], "failed")
        self.client.create_error = None
        self.assertEqual(self.publisher.retry(result["operation_id"])["status"], "succeeded")

    def test_timeout_zero_matches_never_creates_again(self):
        result = self.ambiguous()
        for _ in range(2):
            result = self.publisher.retry(result["operation_id"])
            self.assertEqual(result["status"], "needs-reconciliation")
            self.assertEqual(result["error_category"], "no-marker-match")
        self.assertEqual(len(self.client.created), 1)
        self.assertEqual(self.client.scans, 2)

    def test_timeout_one_match_resolves_and_multiple_matches_stop(self):
        result = self.ambiguous()
        self.client.matches = [URL, "https://github.com/fixture/work/issues/43"]
        result = self.publisher.retry(result["operation_id"])
        self.assertEqual(result["error_category"], "multiple-marker-matches")
        self.client.matches = [URL]
        self.assertEqual(self.publisher.retry(result["operation_id"])["status"], "succeeded")
        self.assertEqual(len(self.client.created), 1)

    def test_interrupted_sending_reconciles_after_restart(self):
        self.client.create_error = KeyboardInterrupt()
        with self.assertRaises(KeyboardInterrupt):
            self.publisher.confirm(self.preview)
        self.assertEqual(self.publisher.get(self.preview["operation_id"])["status"], "sending")
        self.client.matches = [URL]
        restarted = Publisher(Inbox(self.inbox.path), [REPO], lambda repo: self.client)
        self.assertEqual(restarted.retry(self.preview["operation_id"])["status"], "succeeded")
        self.assertEqual(len(self.client.created), 1)

    def test_receipt_commit_failure_preserves_reconciliation(self):
        transaction = self.inbox.transaction
        @contextlib.contextmanager
        def fail_receipt_transaction():
            with transaction() as connection:
                yield connection
                if connection.execute("SELECT COUNT(*) FROM deliveries WHERE status='succeeded'").fetchone()[0]:
                    raise sqlite3.OperationalError("fixture commit failure")
        with mock.patch.object(self.inbox, "transaction", fail_receipt_transaction):
            result = self.publisher.confirm(self.preview)
        self.assertEqual(result["error_category"], "receipt-persistence-failed")
        self.assertEqual(self.inbox.get(self.item["id"])["state"], "active")
        self.assertIsNone(result["external_url"])
        self.client.matches = [URL]
        self.assertEqual(self.publisher.retry(result["operation_id"])["status"], "succeeded")
        self.assertEqual(len(self.client.created), 1)

    def test_storage_unavailable_after_create_leaves_sending_durable(self):
        original = self.inbox.transaction
        self.client.on_create = lambda: setattr(self.inbox, "transaction", mock.Mock(side_effect=InboxError("unavailable")))
        with self.assertRaisesRegex(InboxError, "reconciliation is required"):
            self.publisher.confirm(self.preview)
        self.inbox.transaction = original
        self.assertEqual(self.publisher.get(self.preview["operation_id"])["status"], "sending")
        self.client.matches = [URL]
        self.assertEqual(self.publisher.retry(self.preview["operation_id"])["status"], "succeeded")

    def test_changed_preview_and_stale_revision_cannot_publish(self):
        for key, value in (("title", "other"), ("body", "other"), ("labels", []), ("revision", True), ("operation_id", str(uuid.uuid4()))):
            changed = copy.deepcopy(self.preview)
            changed[key] = value
            with self.assertRaises(InboxError):
                self.publisher.confirm(changed)
        self.inbox.edit(self.item["id"], 1, {"notes": "edited"})
        with self.assertRaises(Conflict):
            self.publisher.confirm(self.preview)
        self.assertEqual(self.client.created, [])

    def test_frozen_draft_survives_item_edits(self):
        self.client.preflight_error = RuntimeError()
        result = self.publisher.confirm(self.preview)
        self.inbox.edit(self.item["id"], 1, {"notes": "new local text"})
        newer = self.publisher.preview(self.item["id"], 2, REPO)
        with self.assertRaises(Conflict):
            self.publisher.confirm(newer)
        self.client.preflight_error = None
        self.assertEqual(self.publisher.confirm(self.preview)["status"], "succeeded")
        self.assertNotIn("new local text", self.client.created[0].body)
        self.assertEqual(self.inbox.get(self.item["id"])["notes"], "new local text")

    def test_wrong_repository_receipts_require_reconciliation(self):
        self.client.receipt = "https://github.com/fixture/wrong/issues/42"
        result = self.publisher.confirm(self.preview)
        self.assertEqual(result["error_category"], "invalid-receipt")
        self.client.matches = [self.client.receipt]
        result = self.publisher.retry(result["operation_id"])
        self.assertEqual(result["error_category"], "reconciliation-unavailable")
        self.assertEqual(len(self.client.created), 1)

    def test_repository_allowlist_and_removal(self):
        with self.assertRaises(InboxError):
            self.publisher.preview(self.item["id"], 1, "fixture/other")
        for repositories in (["fixture/work", "FIXTURE/work"], ["fixture/../work"], ["fixture/.."]):
            with self.assertRaises(InboxError):
                Publisher(self.inbox, repositories)
        result = self.ambiguous()
        with self.assertRaises(InboxError):
            Publisher(self.inbox, []).retry(result["operation_id"])

    def test_duplicate_concurrent_clicks_create_once_without_db_network_lock(self):
        entered, release = threading.Event(), threading.Event()
        def during_create():
            entered.set()
            self.assertTrue(release.wait(3))
        self.client.on_create = during_create
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(self.publisher.confirm, self.preview)
            self.assertTrue(entered.wait(3))
            # An unrelated item edit can commit while the remote request is pending.
            self.inbox.edit(self.item["id"], 1, {"notes": "edited during network"})
            second = pool.submit(self.publisher.confirm, self.preview)
            release.set()
            self.assertEqual(first.result(timeout=4)["status"], "succeeded")
            self.assertEqual(second.result(timeout=4)["status"], "succeeded")
        self.assertEqual(len(self.client.created), 1)

    def test_missing_status_does_not_initialize(self):
        missing = Inbox(Path(self.tmp.name).resolve() / "missing" / "db.sqlite3")
        with self.assertRaises(NotFound):
            Publisher(missing, []).get("missing")
        self.assertFalse(missing.path.exists())


class GitHubAdapterTests(unittest.TestCase):
    def setUp(self):
        self.client = PromotionGitHubClient(REPO, executable="fake-gh-never-run")

    def page(self, nodes, more=False, cursor=None):
        return {"data": {"repository": {"issues": {"nodes": nodes, "pageInfo": {"hasNextPage": more, "endCursor": cursor}}}}}

    def scan(self, pages):
        result = subprocess.CompletedProcess([], 0, json.dumps(pages), "")
        with mock.patch.object(self.client, "_run", return_value=result):
            return self.client.find_marker("MARKER")

    def test_complete_pages_preserve_duplicate_issue_matches(self):
        pages = [self.page([{"url": URL, "body": "MARKER"}], True, "first"), self.page([{"url": URL[:-2] + "43", "body": "MARKER"}])]
        self.assertEqual(len(self.scan(pages)), 2)

    def test_incomplete_or_invalid_scan_fails_closed(self):
        bad = [[], [self.page([], True, "first")], [self.page([]), self.page([])], [self.page([{"url": URL}])], [self.page([{"url": "https://github.com/other/work/issues/42", "body": "MARKER"}])], [{"errors": ["private"], **self.page([])}]]
        for pages in bad:
            with self.subTest(pages=pages), self.assertRaisesRegex(InboxError, "incomplete or invalid"):
                self.scan(pages)

    def test_subprocess_has_bounded_timeout(self):
        with mock.patch("promotion.subprocess.run") as run:
            self.client._run(["fixture"])
        self.assertEqual(run.call_args.kwargs["timeout"], 60)

    def test_creation_requires_complete_exact_receipt(self):
        for output in (URL + "/extra", URL + "\n" + URL, "https://github.com/other/work/issues/42"):
            with self.subTest(output=output):
                with mock.patch("promotion.subprocess.run", return_value=subprocess.CompletedProcess([], 0, output, "")):
                    with self.assertRaises(InboxError):
                        self.client._run(["issue", "create"])


if __name__ == "__main__":
    unittest.main()
