#!/usr/bin/env python3
"""Synthetic Messages -> confirmed local transaction integration."""
import contextlib
import datetime as dt
import io
import os
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'STOWED/agents/.local/share/imessage-todo'))
import ingest
from inbox import Inbox


class LocalReviewTests(unittest.TestCase):
    def test_cancel_dry_run_atomic_capture_and_dismissal_privacy(self):
        with tempfile.TemporaryDirectory() as temp:
            db = Path(temp).resolve() / 'private/inbox.sqlite3'
            messages = [ingest.SourceMessage(1, 1, 'source-one', 'todo: Approved synthetic task', dt.datetime.now(dt.timezone.utc)),
                        ingest.SourceMessage(2, 1, 'source-two', 'Secret dismissed fixture', dt.datetime.now(dt.timezone.utc))]
            # SourceMessage fields are provided by name below to preserve the production contract.
            candidates = ingest.occurrence_candidates(messages)
            selection = ingest.ReviewSelection(creates=[candidates[0]], dismissals=[candidates[1]], labels={candidates[0].candidate_id: 'inbox'}, pending_count=0, url_overrides=set())
            config = SimpleNamespace(chat_ids=(1,), initial_review_start=dt.datetime(2026, 1, 1, tzinfo=dt.timezone.utc))
            paths = SimpleNamespace(messages_db=Path(temp).resolve() / 'synthetic-messages.db')
            args = SimpleNamespace(dry_run=False, since=None, until=None, create_all=False)
            with patch.dict(os.environ, {'IMESSAGE_TODO_INBOX': str(db)}), patch.object(ingest.MessagesDatabase, 'messages', return_value=(messages, ingest.DiscoveryStats())), patch.object(ingest, 'review_picker', return_value=selection), patch.object(ingest, 'print_discovery'), contextlib.redirect_stdout(io.StringIO()):
                with patch.object(ingest, 'finalize_selection', return_value=False):
                    ingest.run_local_review(args, paths, config)
                self.assertFalse(db.exists())
                args.dry_run = True
                with patch.object(ingest, 'finalize_selection', return_value=True):
                    ingest.run_local_review(args, paths, config)
                self.assertFalse(db.exists())
                args.dry_run = False
                with patch.object(ingest, 'finalize_selection', return_value=True):
                    ingest.run_local_review(args, paths, config)
                    ingest.run_local_review(args, paths, config)
                self.assertEqual(len(Inbox(db).list_items()), 1)
                self.assertEqual(len(Inbox(db).receipts()), 2)
                self.assertNotIn(b'Secret dismissed fixture', db.read_bytes())


if __name__ == '__main__':
    unittest.main()
