#!/usr/bin/env python3
"""Regression tests for the X bookmark to GitHub issue importer."""

from __future__ import annotations

import importlib.util
import os
from pathlib import Path
import sys
import tempfile
import unittest


REPOSITORY = Path(__file__).resolve().parents[1]
MODULE_PATH = (
    REPOSITORY
    / "STOWED/x-bookmarks/.local/lib/x-bookmarks/x_bookmarks.py"
)

SPEC = importlib.util.spec_from_file_location("x_bookmarks", MODULE_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"cannot import {MODULE_PATH}")
x_bookmarks = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = x_bookmarks
SPEC.loader.exec_module(x_bookmarks)


class BookmarkImporterTest(unittest.TestCase):
    def bookmark(self, post_id: str = "123") -> x_bookmarks.Bookmark:
        return x_bookmarks.Bookmark(
            post_id=post_id,
            text="A useful approach to small, reliable automation https://t.co/example",
            username="builder",
            author_name="Small Builder",
            created_at="2026-08-06T12:00:00Z",
        )

    def test_issue_modes_follow_existing_todo_contract(self) -> None:
        read_later = x_bookmarks.issue_for(
            self.bookmark(), "read-later", "2026-08-06T13:00:00Z"
        )
        todo = x_bookmarks.issue_for(
            self.bookmark(), "todo", "2026-08-06T13:00:00Z"
        )
        self.assertEqual(read_later.label, "explore")
        self.assertEqual(todo.label, "inbox")
        self.assertTrue(read_later.title.startswith("Read @builder:"))
        self.assertTrue(todo.title.startswith("Follow up on @builder:"))
        self.assertIn("X-Bookmark-ID: `123`", read_later.body)
        self.assertIn("https://x.com/builder/status/123", read_later.body)
        self.assertNotIn("A useful approach", read_later.body)

    def test_state_stores_only_ids_and_successful_receipts(self) -> None:
        with tempfile.TemporaryDirectory(prefix="x-bookmarks-test-") as directory:
            path = Path(directory) / "state/state.json"
            state = x_bookmarks.State(path)
            state.record("123", "https://github.com/sethkvam/todo/issues/21", "todo")
            payload = path.read_text(encoding="utf-8")
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertIn('"123"', payload)
            self.assertIn("issues/21", payload)
            self.assertNotIn("A useful approach", payload)

    def test_existing_issue_markers_are_reconciled(self) -> None:
        issues = [
            {
                "url": "https://github.com/sethkvam/todo/issues/21",
                "body": "## Source\n\n- X-Bookmark-ID: `123`\n",
            },
            {"url": "https://github.com/sethkvam/todo/issues/22", "body": "none"},
        ]
        self.assertEqual(
            x_bookmarks.extract_issue_markers(issues),
            {"123": "https://github.com/sethkvam/todo/issues/21"},
        )

    def test_uncaptured_selection_deduplicates_and_caps_new_items(self) -> None:
        bookmarks = [
            self.bookmark("1"),
            self.bookmark("2"),
            self.bookmark("2"),
            self.bookmark("3"),
            self.bookmark("4"),
        ]
        selected = x_bookmarks.uncaptured_bookmarks(
            bookmarks,
            captured_ids={"1"},
            existing_ids={"3"},
            max_new=2,
        )
        self.assertEqual([bookmark.post_id for bookmark in selected], ["2", "4"])

    def test_x_client_paginates_and_expands_authors(self) -> None:
        responses = [
            {
                "data": [
                    {
                        "id": "1",
                        "text": "first",
                        "author_id": "9",
                        "created_at": "2026-08-06T12:00:00Z",
                    }
                ],
                "includes": {
                    "users": [{"id": "9", "username": "one", "name": "One"}]
                },
                "meta": {"next_token": "next"},
            },
            {
                "data": [{"id": "2", "text": "second", "author_id": "8"}],
                "includes": {
                    "users": [{"id": "8", "username": "two", "name": "Two"}]
                },
                "meta": {},
            },
        ]
        requests: list[str] = []

        def requester(endpoint: str) -> dict:
            requests.append(endpoint)
            return responses.pop(0)

        client = x_bookmarks.XurlClient(requester=requester)
        bookmarks = client.fetch_bookmarks("42", 2)
        self.assertEqual([bookmark.post_id for bookmark in bookmarks], ["1", "2"])
        self.assertEqual(bookmarks[0].author, "One (@one)")
        self.assertIn("pagination_token=next", requests[1])

    def test_config_contains_only_non_secret_x_identity(self) -> None:
        with tempfile.TemporaryDirectory(prefix="x-bookmarks-test-") as directory:
            path = Path(directory) / "config.json"
            x_bookmarks.write_json(
                path,
                {"version": 1, "user_id": "42", "username": "builder"},
            )
            config = x_bookmarks.load_config(path)
            self.assertEqual(config["user_id"], "42")
            self.assertNotIn("token", path.read_text(encoding="utf-8").lower())

    def test_xurl_status_requires_an_authenticated_oauth2_user(self) -> None:
        self.assertFalse(x_bookmarks.xurl_has_oauth2_account("oauth2: (none)"))
        self.assertTrue(x_bookmarks.xurl_has_oauth2_account("  ▸ oauth2: builder"))

    def test_config_and_state_environment_overrides_are_supported(self) -> None:
        with tempfile.TemporaryDirectory(prefix="x-bookmarks-test-") as directory:
            previous = dict(os.environ)
            try:
                os.environ["X_BOOKMARKS_CONFIG"] = f"{directory}/config.json"
                os.environ["X_BOOKMARKS_STATE"] = f"{directory}/state.json"
                paths = x_bookmarks.Paths.from_environment()
            finally:
                os.environ.clear()
                os.environ.update(previous)
            self.assertEqual(paths.config, Path(directory) / "config.json")
            self.assertEqual(paths.state, Path(directory) / "state.json")


if __name__ == "__main__":
    unittest.main()
