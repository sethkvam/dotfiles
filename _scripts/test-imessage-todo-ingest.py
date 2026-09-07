#!/usr/bin/env python3
"""Privacy and recovery regression tests for the iMessage todo importer."""

from __future__ import annotations

import contextlib
import datetime as dt
import importlib.util
import io
import json
import os
from pathlib import Path
import shlex
import sqlite3
import stat
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock


REPOSITORY = Path(__file__).resolve().parents[1]
MODULE_PATH = (
    REPOSITORY
    / "STOWED/agents/.local/share/imessage-todo/ingest.py"
)

SPEC = importlib.util.spec_from_file_location("imessage_todo_ingest", MODULE_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"cannot import {MODULE_PATH}")
imessage_todo = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = imessage_todo
SPEC.loader.exec_module(imessage_todo)


UTC = dt.timezone.utc
NOW = dt.datetime(2026, 8, 11, 12, 30, tzinfo=UTC)


def apple_nanoseconds(value: dt.datetime) -> int:
    delta = value.astimezone(UTC) - imessage_todo.APPLE_EPOCH
    return int(delta.total_seconds() * 1_000_000_000)


def create_messages_database(
    path: Path,
    *,
    chats: tuple[tuple[int, str], ...] = ((1, "Self"),),
    messages: tuple[tuple[int, int, str, str | None, dt.datetime], ...] = (),
) -> None:
    """Create the small Messages schema subset consumed by the importer."""

    connection = sqlite3.connect(path)
    try:
        connection.executescript(
            """
            CREATE TABLE chat (
                guid TEXT NOT NULL,
                display_name TEXT,
                chat_identifier TEXT,
                service_name TEXT
            );
            CREATE TABLE message (
                guid TEXT,
                text TEXT,
                attributedBody BLOB,
                date INTEGER,
                associated_message_type INTEGER DEFAULT 0,
                cache_has_attachments INTEGER DEFAULT 0
            );
            CREATE TABLE chat_message_join (
                chat_id INTEGER NOT NULL,
                message_id INTEGER NOT NULL
            );
            CREATE TABLE message_attachment_join (
                message_id INTEGER NOT NULL,
                attachment_id INTEGER NOT NULL
            );
            CREATE TABLE attachment (guid TEXT);
            """
        )
        for chat_id, name in chats:
            connection.execute(
                "INSERT INTO chat(ROWID, guid, display_name, chat_identifier, "
                "service_name) VALUES (?, ?, ?, ?, ?)",
                (chat_id, f"chat-{chat_id}", name, name, "iMessage"),
            )
        for row_id, chat_id, guid, text, sent_at in messages:
            connection.execute(
                "INSERT INTO message(ROWID, guid, text, attributedBody, date, "
                "associated_message_type, cache_has_attachments) "
                "VALUES (?, ?, ?, NULL, ?, 0, 0)",
                (row_id, guid, text, apple_nanoseconds(sent_at)),
            )
            connection.execute(
                "INSERT INTO chat_message_join(chat_id, message_id) VALUES (?, ?)",
                (chat_id, row_id),
            )
        connection.commit()
    finally:
        connection.close()


def source_message(
    text: str,
    *,
    row_id: int = 1,
    chat_id: int = 1,
    sent_at: dt.datetime = NOW,
    source_hash: str | None = None,
) -> imessage_todo.SourceMessage:
    return imessage_todo.SourceMessage(
        row_id=row_id,
        chat_id=chat_id,
        source_hash=source_hash or imessage_todo._hash("test-source", str(row_id)),
        text=text,
        sent_at=sent_at,
    )


def one_candidate(text: str, **kwargs: object) -> imessage_todo.Candidate:
    candidates = imessage_todo.occurrence_candidates(
        [source_message(text, **kwargs)]
    )
    if len(candidates) != 1:
        raise AssertionError(f"expected one candidate, got {len(candidates)}")
    return candidates[0]


def write_config(path: Path, chat_ids: tuple[int, ...] = (1,)) -> bytes:
    imessage_todo.write_json_atomic(
        path,
        {
            "version": 1,
            "chat_ids": list(chat_ids),
            "initial_review_start": "2026-06-01T00:00:00+00:00",
            "repository": "sethkvam/todo",
            "configured_at": "2026-08-11T12:00:00+00:00",
        },
    )
    return path.read_bytes()


def write_linear_config(path: Path, chat_ids: tuple[int, ...] = (1,)) -> bytes:
    imessage_todo.write_json_atomic(
        path,
        {
            "version": 1,
            "chat_ids": list(chat_ids),
            "initial_review_start": "2026-06-01T00:00:00+00:00",
            "destination": "linear",
            "linear_team_id": "team-personal",
            "configured_at": "2026-08-11T12:00:00+00:00",
        },
    )
    return path.read_bytes()


def write_linear_config(path: Path, chat_ids: tuple[int, ...] = (1,)) -> bytes:
    imessage_todo.write_json_atomic(
        path,
        {
            "version": 1,
            "chat_ids": list(chat_ids),
            "initial_review_start": "2026-06-01T00:00:00+00:00",
            "destination": "linear",
            "linear_team_id": "team-personal",
            "configured_at": "2026-08-11T12:00:00+00:00",
        },
    )
    return path.read_bytes()


class GitHubScanTests(unittest.TestCase):
    @staticmethod
    def page(nodes, more=False):
        return {"data": {"repository": {"issues": {
            "nodes": nodes,
            "pageInfo": {"hasNextPage": more, "endCursor": "next" if more else None},
        }}}}

    def test_scan_reconciles_source_beyond_first_thousand_issues(self):
        candidate = one_candidate("https://example.test/old-capture")
        nodes = [{"url": f"https://github.com/sethkvam/todo/issues/{i}", "body": ""}
                 for i in range(1, 1001)]
        receipt = "https://github.com/sethkvam/todo/issues/1001"
        nodes.append({"url": receipt, "body":
                      f"iMessage-Todo-Source: `{candidate.source_marker}`"})
        pages = [self.page(nodes[i:i + 100], i + 100 < len(nodes))
                 for i in range(0, len(nodes), 100)]
        client = imessage_todo.GitHubClient("sethkvam/todo", executable="gh")
        result = SimpleNamespace(returncode=0, stdout=json.dumps(pages))
        with mock.patch.object(client, "_run", return_value=result) as run:
            existing = client.existing_issues()
        prepared, _ = imessage_todo.prepare_candidates(
            [candidate], imessage_todo.StateSnapshot.empty(), existing)
        self.assertFalse(prepared[0].creatable)
        self.assertEqual(prepared[0].existing_source_issue, receipt)
        run.assert_called_once()  # No redundant repo-view preflight.
        command = run.call_args.args[0]
        self.assertEqual(command[:4], ["api", "graphql", "--paginate", "--slurp"])
        self.assertIn("owner=sethkvam", command)
        self.assertIn("name=todo", command)
        query = next(arg for arg in command if arg.startswith("query="))
        self.assertIn("$endCursor", query)
        self.assertNotIn("states:", query)  # Closed captures remain in scope.

    def test_scan_rejects_partial_or_malformed_results_without_echoing_content(self):
        private = "PRIVATE-ISSUE-CONTENT"
        cases = [[], {}, [self.page([], True)],
                 [{"errors": [{"message": private}]}],
                 [{"data": {"repository": None}}],
                 [self.page([{"url": 3, "body": private}])],
                 [self.page([{"url": "https://github.com/sethkvam/todo/issues/1"}])],
                 [self.page([]), self.page([])]]
        client = imessage_todo.GitHubClient("sethkvam/todo", executable="gh")
        for payload in cases:
            with self.subTest(payload=payload), mock.patch.object(
                client, "_run", return_value=SimpleNamespace(
                    returncode=0, stdout=json.dumps(payload))):
                with self.assertRaises(imessage_todo.IngestionError) as error:
                    client.existing_issues()
                self.assertNotIn(private, str(error.exception))
        with mock.patch.object(client, "_run", return_value=SimpleNamespace(
            returncode=1, stdout=private)):
            with self.assertRaisesRegex(imessage_todo.IngestionError, "gh exit 1"):
                client.existing_issues()

    def test_empty_repository_and_bodyless_issues_are_valid(self):
        client = imessage_todo.GitHubClient("sethkvam/todo", executable="gh")
        for nodes in ([], [{"url": "https://github.com/sethkvam/todo/issues/1", "body": None}]):
            with mock.patch.object(client, "_run", return_value=SimpleNamespace(
                returncode=0, stdout=json.dumps([self.page(nodes)]))):
                self.assertEqual(client.existing_issues(), imessage_todo.ExistingIssues.empty())

    def test_timings_are_opt_in_and_record_failed_stages(self):
        self.assertFalse(imessage_todo.build_parser().parse_args(["review"]).timings)
        self.assertTrue(imessage_todo.build_parser().parse_args(
            ["review", "--dry-run", "--timings"]).timings)
        output = io.StringIO()
        with contextlib.redirect_stderr(output):
            with imessage_todo.review_stage("candidate-preparation", False):
                pass
        self.assertEqual(output.getvalue(), "")
        with contextlib.redirect_stderr(output), mock.patch.object(
            imessage_todo.time, "perf_counter", side_effect=[10.0, 10.25]):
            with self.assertRaisesRegex(RuntimeError, "private"):
                with imessage_todo.review_stage("remote-reconciliation", True):
                    raise RuntimeError("private")
        self.assertEqual(output.getvalue(), "Timing remote-reconciliation: 0.250s\n")


class SelectAllFzf:
    def __init__(self) -> None:
        self.calls = 0

    def choose_action(
        self,
        candidates: list[imessage_todo.Candidate],
        ignored_actions: object,
    ) -> tuple[str, list[str]] | None:
        self.calls += 1
        if self.calls > 1:
            return None
        return "enter", [candidate.candidate_id for candidate in candidates]


class FakeGitHub:
    def __init__(self, outcomes: list[object] | None = None) -> None:
        self.outcomes = list(outcomes or [])
        self.created: list[imessage_todo.IssueDraft] = []
        self.existing_calls = 0

    def existing_issues(self) -> imessage_todo.ExistingIssues:
        self.existing_calls += 1
        return imessage_todo.ExistingIssues.empty()

    def create_issue(self, draft: imessage_todo.IssueDraft) -> str:
        self.created.append(draft)
        if not self.outcomes:
            raise AssertionError("unexpected GitHub create")
        outcome = self.outcomes.pop(0)
        if isinstance(outcome, Exception):
            raise outcome
        return str(outcome)


class FakeLinear(FakeGitHub):
    pass


class ScriptedLinear(imessage_todo.LinearClient):
    def __init__(self, responses: list[object]) -> None:
        super().__init__("team-personal", "lin_api_test")
        self.responses = list(responses)
        self.calls: list[tuple[str, dict[str, object]]] = []

    def _graphql(
        self, query: str, variables: dict[str, object]
    ) -> dict[str, object]:
        self.calls.append((query, variables))
        if not self.responses:
            raise AssertionError("unexpected Linear GraphQL request")
        response = self.responses.pop(0)
        if isinstance(response, Exception):
            raise response
        return response


def linear_team_response(
    labels: tuple[str, ...] = imessage_todo.ALLOWED_LABELS,
) -> dict[str, object]:
    return {
        "team": {
            "id": "team-personal",
            "name": "Personal",
            "labels": {
                "nodes": [
                    {"id": f"label-{name}", "name": name} for name in labels
                ]
            },
        }
    }


class FakeLinear(FakeGitHub):
    pass


class ScriptedLinear(imessage_todo.LinearClient):
    def __init__(self, responses: list[object]) -> None:
        super().__init__("team-personal", "lin_api_test")
        self.responses = list(responses)
        self.calls: list[tuple[str, dict[str, object]]] = []

    def _graphql(
        self, query: str, variables: dict[str, object]
    ) -> dict[str, object]:
        self.calls.append((query, variables))
        if not self.responses:
            raise AssertionError("unexpected Linear GraphQL request")
        response = self.responses.pop(0)
        if isinstance(response, Exception):
            raise response
        return response


def linear_team_response(
    labels: tuple[str, ...] = imessage_todo.ALLOWED_LABELS,
) -> dict[str, object]:
    return {
        "team": {
            "id": "team-personal",
            "name": "Personal",
            "labels": {
                "nodes": [
                    {"id": f"label-{name}", "name": name} for name in labels
                ]
            },
        }
    }


class IMessageTodoImporterTest(unittest.TestCase):
    def test_no_arguments_default_to_review(self) -> None:
        paths = object()
        with mock.patch.object(
            imessage_todo.Paths, "from_environment", return_value=paths
        ), mock.patch.object(
            imessage_todo, "run_review", return_value=17
        ) as run_review:
            result = imessage_todo.main([])

        self.assertEqual(result, 17)
        args, actual_paths = run_review.call_args.args
        self.assertEqual(args.command, "review")
        self.assertFalse(args.dry_run)
        self.assertIs(actual_paths, paths)

    def test_setup_uses_fixed_two_calendar_month_window_and_multiple_chats(self) -> None:
        class SetupFzf:
            def select_conversations(self, conversations: object) -> tuple[int, ...]:
                self.seen = list(conversations)
                return (1, 2)

        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            database = root / "chat.db"
            create_messages_database(
                database,
                chats=((1, "Self iMessage"), (2, "Self SMS")),
            )
            paths = imessage_todo.Paths(
                config=root / "config/config.json",
                state=root / "state/state.sqlite3",
                lock=root / "state/review.lock",
                messages_db=database,
            )
            fzf = SetupFzf()
            with contextlib.redirect_stdout(io.StringIO()):
                result = imessage_todo.run_setup(
                    SimpleNamespace(repo="sethkvam/todo"),
                    paths,
                    now=dt.datetime(2026, 3, 31, 9, 15, tzinfo=UTC),
                    fzf=fzf,
                    require_tty=False,
                )
            config = imessage_todo.load_config(paths.config)

            self.assertEqual(result, 0)
            self.assertEqual(config.chat_ids, (1, 2))
            self.assertEqual(
                config.initial_review_start,
                dt.datetime(2026, 1, 31, 9, 15, tzinfo=UTC),
            )
            self.assertEqual(len(fzf.seen), 2)
            self.assertEqual(stat.S_IMODE(paths.config.stat().st_mode), 0o600)
            self.assertEqual(
                config.destination,
                imessage_todo.IssueDestination("github", "sethkvam/todo"),
            )

    def test_setup_can_select_linear_without_storing_a_credential(self) -> None:
        class SetupFzf:
            def select_conversations(self, conversations: object) -> tuple[int, ...]:
                return (1,)

        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            database = root / "chat.db"
            create_messages_database(database)
            paths = imessage_todo.Paths(
                config=root / "config/config.json",
                state=root / "state/state.sqlite3",
                lock=root / "state/review.lock",
                messages_db=database,
            )
            with contextlib.redirect_stdout(io.StringIO()):
                result = imessage_todo.run_setup(
                    SimpleNamespace(repo=None, linear_team="team-personal"),
                    paths,
                    now=NOW,
                    fzf=SetupFzf(),
                    require_tty=False,
                )
            raw = json.loads(paths.config.read_text(encoding="utf-8"))
            config = imessage_todo.load_config(paths.config)

            self.assertEqual(result, 0)
            self.assertEqual(
                config.destination,
                imessage_todo.IssueDestination("linear", "team-personal"),
            )
            self.assertNotIn("repository", raw)
            self.assertNotIn("api_key", raw)
            self.assertNotIn(imessage_todo.LINEAR_API_KEY_ENV, raw)

    def test_linear_client_reconciles_all_paginated_team_issues(self) -> None:
        marker = "sha256:" + "a" * 64
        first_url = "https://linear.app/personal/issue/PER-1/first"
        second_url = "https://linear.app/personal/issue/PER-2/second"
        client = ScriptedLinear(
            [
                linear_team_response(),
                {
                    "team": {
                        "issues": {
                            "nodes": [
                                {
                                    "url": first_url,
                                    "description": (
                                        "## Source\n\n"
                                        "- URL: https://example.test/read\n"
                                        f"- iMessage-Todo-Source: `{marker}`\n"
                                    ),
                                }
                            ],
                            "pageInfo": {
                                "hasNextPage": True,
                                "endCursor": "page-2",
                            },
                        }
                    }
                },
                {
                    "team": {
                        "issues": {
                            "nodes": [
                                {"url": second_url, "description": "No source marker"}
                            ],
                            "pageInfo": {
                                "hasNextPage": False,
                                "endCursor": None,
                            },
                        }
                    }
                },
            ]
        )

        existing = client.existing_issues()

        self.assertEqual(existing.source_markers, {marker: first_url})
        self.assertEqual(existing.urls, {"https://example.test/read": first_url})
        self.assertIsNone(client.calls[1][1]["after"])
        self.assertEqual(client.calls[2][1]["after"], "page-2")

    def test_linear_client_requires_every_expected_label(self) -> None:
        client = ScriptedLinear([linear_team_response(("inbox", "explore"))])

        with self.assertRaisesRegex(
            imessage_todo.IngestionError,
            "missing required labels: implement, work-related, shopping-action, non-tech",
        ):
            client.preflight()

    def test_linear_client_creates_with_resolved_labels_and_returns_receipt(self) -> None:
        receipt = "https://linear.app/personal/issue/PER-3/private-item"
        client = ScriptedLinear(
            [
                linear_team_response(),
                {
                    "issueCreate": {
                        "success": True,
                        "issue": {"id": "issue-3", "identifier": "PER-3", "url": receipt},
                    }
                },
            ]
        )
        draft = imessage_todo.issue_for(
            one_candidate("todo: private item"),
            "inbox",
            ("work-related", "non-tech"),
        )

        created = client.create_issue(draft)

        self.assertEqual(created, receipt)
        create_input = client.calls[1][1]["input"]
        self.assertEqual(create_input["teamId"], "team-personal")
        self.assertEqual(create_input["title"], "private item")
        self.assertEqual(create_input["description"], draft.body)
        self.assertEqual(
            create_input["labelIds"],
            ["label-inbox", "label-work-related", "label-non-tech"],
        )

    def test_linear_transport_uses_scoped_key_without_bearer_prefix(self) -> None:
        class Response:
            status = 200

            def __enter__(self) -> "Response":
                return self

            def __exit__(self, *args: object) -> None:
                return None

            def read(self) -> bytes:
                return b'{"data":{"viewer":{"id":"me"}}}'

        client = imessage_todo.LinearClient("team-personal", "lin_api_secret")
        with mock.patch.object(client._opener, "open", return_value=Response()) as open_:
            result = client._graphql("query Me { viewer { id } }", {"test": True})

        request = open_.call_args.args[0]
        self.assertEqual(request.full_url, imessage_todo.LINEAR_API_ENDPOINT)
        self.assertEqual(request.get_method(), "POST")
        self.assertEqual(request.get_header("Authorization"), "lin_api_secret")
        self.assertEqual(open_.call_args.kwargs["timeout"], 20)
        sent = json.loads(request.data.decode("utf-8"))
        self.assertEqual(sent["variables"], {"test": True})
        self.assertEqual(result, {"viewer": {"id": "me"}})

    def test_linear_client_rejects_redirects_before_forwarding_the_key(self) -> None:
        client = imessage_todo.LinearClient("team-personal", "lin_api_secret")

        self.assertTrue(
            any(
                isinstance(handler, imessage_todo._RejectLinearRedirects)
                for handler in client._opener.handlers
            )
        )

    def test_linear_api_key_is_removed_before_child_processes_run(self) -> None:
        with mock.patch.dict(
            os.environ, {imessage_todo.LINEAR_API_KEY_ENV: "lin_api_secret"}
        ):
            client = imessage_todo.LinearClient.from_environment("team-personal")

            self.assertNotIn(imessage_todo.LINEAR_API_KEY_ENV, os.environ)
            self.assertEqual(client._api_key, "lin_api_secret")

    def test_child_process_environment_never_contains_linear_key(self) -> None:
        with mock.patch.dict(
            os.environ,
            {
                imessage_todo.LINEAR_API_KEY_ENV: "lin_api_secret",
                "IMESSAGE_TODO_TEST_SENTINEL": "preserved",
            },
        ), mock.patch.object(
            imessage_todo.subprocess,
            "run",
            return_value=SimpleNamespace(returncode=0, stdout="", stderr=""),
        ) as run:
            imessage_todo.FzfClient("/usr/bin/fzf")._run([], [])

        child_env = run.call_args.kwargs["env"]
        self.assertNotIn(imessage_todo.LINEAR_API_KEY_ENV, child_env)
        self.assertEqual(child_env["IMESSAGE_TODO_TEST_SENTINEL"], "preserved")

    def test_doctor_uses_linear_destination_without_requiring_gh(self) -> None:
        class DoctorLinear:
            def preflight(self) -> None:
                return None

        linear = DoctorLinear()

        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            paths = imessage_todo.Paths(
                config=root / "config/config.json",
                state=root / "state/state.sqlite3",
                lock=root / "state/review.lock",
                messages_db=root / "chat.db",
            )
            create_messages_database(paths.messages_db)
            write_linear_config(paths.config)
            output = io.StringIO()

            with mock.patch.object(
                imessage_todo.shutil,
                "which",
                side_effect=lambda name: "/usr/bin/fzf" if name == "fzf" else None,
            ), contextlib.redirect_stdout(output):
                result = imessage_todo.run_doctor(
                    SimpleNamespace(repo=None, linear_team=None),
                    paths,
                    github_factory=lambda _: self.fail("GitHub client was selected"),
                    linear_factory=lambda _: linear,
                )

            self.assertEqual(result, 0)
            self.assertIn(
                "OK    todo destination: Linear team team-personal",
                output.getvalue(),
            )
            self.assertNotIn("  gh:", output.getvalue())

    def test_discovery_respects_boundary_and_selected_conversations(self) -> None:
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            database = Path(directory) / "chat.db"
            boundary = dt.datetime(2026, 6, 11, 12, 0, tzinfo=UTC)
            create_messages_database(
                database,
                chats=((1, "First self chat"), (2, "Second self chat"), (3, "Other")),
                messages=(
                    (1, 1, "old", "too old", boundary - dt.timedelta(seconds=1)),
                    (2, 1, "edge", "at boundary", boundary),
                    (3, 2, "new", "second selected", boundary + dt.timedelta(days=1)),
                    (4, 3, "excluded", "not selected", boundary + dt.timedelta(days=1)),
                ),
            )

            messages, stats = imessage_todo.MessagesDatabase(database).messages(
                (1, 2), boundary
            )

            self.assertEqual([item.text for item in messages], ["at boundary", "second selected"])
            self.assertEqual({item.chat_id for item in messages}, {1, 2})
            self.assertEqual(stats.before_window, 1)
            self.assertEqual(stats.readable_messages, 2)

    def test_discovery_counts_all_omitted_attachments_and_attachment_only_rows(self) -> None:
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            database = Path(directory) / "chat.db"
            create_messages_database(
                database,
                messages=(
                    (1, 1, "text-and-image", "readable text", NOW),
                    (2, 1, "image-only", None, NOW + dt.timedelta(seconds=1)),
                ),
            )
            connection = sqlite3.connect(database)
            try:
                connection.executemany(
                    "INSERT INTO message_attachment_join(message_id, attachment_id) "
                    "VALUES (?, ?)",
                    ((1, 101), (2, 102)),
                )
                connection.commit()
            finally:
                connection.close()

            messages, stats = imessage_todo.MessagesDatabase(database).messages(
                (1,), NOW - dt.timedelta(days=1)
            )

            self.assertEqual([message.text for message in messages], ["readable text"])
            self.assertEqual(stats.readable_messages, 1)
            self.assertEqual(stats.attachments_omitted, 2)
            self.assertEqual(stats.attachment_only, 1)

    def test_prefix_precedence_and_per_link_candidates(self) -> None:
        prefixed = imessage_todo.occurrence_candidates(
            [source_message("  ADD IMPLEMENT: compare https://one.test and https://two.test")]
        )
        prefix_labels = [
            one_candidate("todo: one", row_id=10).suggested_label,
            one_candidate("ADD TODO: two", row_id=11).suggested_label,
            one_candidate("explore: three", row_id=12).suggested_label,
            one_candidate("add implement: four", row_id=13).suggested_label,
        ]
        links = imessage_todo.occurrence_candidates(
            [source_message("Compare https://one.test/a and https://two.test/b.", row_id=2)]
        )

        self.assertEqual(len(prefixed), 1)
        self.assertEqual(prefixed[0].kind, imessage_todo.CandidateKind.MESSAGE)
        self.assertEqual(prefixed[0].suggested_label, "implement")
        self.assertIsNone(prefixed[0].url)
        self.assertEqual(prefix_labels, ["inbox", "inbox", "explore", "implement"])
        self.assertEqual(len(links), 2)
        self.assertEqual(
            [candidate.url for candidate in links],
            ["https://one.test/a", "https://two.test/b"],
        )
        self.assertTrue(all(item.text == "Compare and" for item in links))

    def test_exact_url_consolidation_uses_newest_note_and_occurrence_count(self) -> None:
        older = source_message(
            "old note https://example.test/path",
            row_id=1,
            sent_at=NOW - dt.timedelta(days=2),
        )
        newer = source_message(
            "new note https://example.test/path",
            row_id=2,
            sent_at=NOW,
        )
        distinct = source_message(
            "case differs https://example.test/Path",
            row_id=3,
            sent_at=NOW - dt.timedelta(days=1),
        )

        prepared, _ = imessage_todo.prepare_candidates(
            imessage_todo.occurrence_candidates([older, newer, distinct]),
            imessage_todo.StateSnapshot.empty(),
            imessage_todo.ExistingIssues.empty(),
        )

        exact = [item for item in prepared if item.url == "https://example.test/path"]
        self.assertEqual(len(exact), 1)
        self.assertEqual(exact[0].text, "new note")
        self.assertEqual(exact[0].occurrence_count, 2)
        self.assertEqual(len(exact[0].occurrence_hashes), 2)
        self.assertEqual(len(prepared), 2, "URL identity must remain exact")

    def test_picker_and_summary_views_distinguish_sibling_links(self) -> None:
        candidates = imessage_todo.occurrence_candidates(
            [source_message("compare https://one.test/a with https://two.test/b")]
        )
        first, second = candidates

        first_display = imessage_todo.candidate_display(first)
        second_display = imessage_todo.candidate_display(second)
        self.assertIn(first.url, first_display)
        self.assertNotIn(second.url, first_display)
        self.assertIn(second.url, second_display)
        self.assertNotIn(first.url, second_display)

        for candidate, sibling in ((first, second), (second, first)):
            selection = imessage_todo.ReviewSelection(
                creates=[candidate],
                dismissals=[],
                labels={candidate.candidate_id: "explore"},
                url_overrides=set(),
            )
            output = io.StringIO()
            answers = iter(["", "no"])
            with contextlib.redirect_stdout(output):
                self.assertFalse(
                    imessage_todo.finalize_selection(
                        selection, input_fn=lambda _: next(answers)
                    )
                )
            self.assertIn(candidate.url, output.getvalue())
            self.assertNotIn(sibling.url, output.getvalue())

    def test_preview_and_picker_output_remove_control_and_multiline_characters(self) -> None:
        candidate = one_candidate("todo: first\nsecond\tthird\x00fourth")

        preview = imessage_todo.sanitize_preview(candidate.text)
        display = imessage_todo.candidate_display(candidate)

        self.assertEqual(preview, "first second third fourth")
        self.assertNotIn("\n", display)
        self.assertNotIn("\x00", display)
        self.assertEqual(display.count("\t"), 0)

    def test_picker_has_bounded_layout_reversible_keys_and_private_stdin(self) -> None:
        candidate = one_candidate("todo: private picker text")

        class InspectingFzf(imessage_todo.FzfClient):
            def __init__(self) -> None:
                super().__init__(executable="fzf")
                self.arguments: list[str] = []
                self.lines: list[str] = []

            def _run(self, arguments: object, lines: object) -> SimpleNamespace:
                self.arguments = list(arguments)
                self.lines = list(lines)
                return SimpleNamespace(returncode=130, stdout="", stderr="")

        fzf = InspectingFzf()
        with mock.patch.dict(imessage_todo.os.environ, {}, clear=True):
            self.assertIsNone(fzf.choose_action([candidate], {}))

        self.assertIn("--height=80%", fzf.arguments)
        self.assertIn("--border=rounded", fzf.arguments)
        self.assertIn("--gutter= ", fzf.arguments)
        self.assertIn("--expect=enter,ctrl-x,ctrl-p", fzf.arguments)
        self.assertIn("--ansi", fzf.arguments)
        self.assertIn("--color=fg+:-1", fzf.arguments)
        self.assertTrue(any("Ctrl-P pending" in item for item in fzf.arguments))
        self.assertFalse(any("private picker text" in item for item in fzf.arguments))
        self.assertIn("private picker text", fzf.lines[0])
        self.assertIn("\x1b[1;36mPENDING", fzf.lines[0])
        with mock.patch.dict(imessage_todo.os.environ, {"NO_COLOR": "1"}):
            no_color_fzf = InspectingFzf()
            self.assertIsNone(no_color_fzf.choose_action([candidate], {}))
        self.assertIn("--no-color", no_color_fzf.arguments)
        self.assertNotIn("--ansi", no_color_fzf.arguments)
        self.assertIn("PENDING", no_color_fzf.lines[0])
        self.assertNotIn("\x1b", no_color_fzf.lines[0])

    def test_picker_restores_most_recent_selected_row_without_private_arguments(self) -> None:
        candidates = [
            one_candidate("first private row", row_id=1),
            one_candidate("second private row", row_id=2),
        ]

        class ScriptedFzf(imessage_todo.FzfClient):
            def __init__(self) -> None:
                super().__init__(executable="fzf")
                self.calls: list[tuple[list[str], list[str]]] = []

            def _run(self, arguments: object, lines: object) -> SimpleNamespace:
                self.calls.append((list(arguments), list(lines)))
                if len(self.calls) == 1:
                    selected = candidates[1].candidate_id
                    return SimpleNamespace(
                        returncode=0,
                        stdout=f"enter\n{selected}\tselected row\n",
                        stderr="",
                    )
                return SimpleNamespace(returncode=130, stdout="", stderr="")

        fzf = ScriptedFzf()
        self.assertEqual(
            fzf.choose_action(candidates, {}),
            ("enter", [candidates[1].candidate_id]),
        )
        self.assertIsNone(fzf.choose_action(candidates, {}))

        second_arguments = fzf.calls[1][0]
        self.assertIn("--sync", second_arguments)
        self.assertIn("--bind=start:pos(2)", second_arguments)
        joined_arguments = " ".join(second_arguments)
        self.assertNotIn(candidates[1].candidate_id, joined_arguments)
        self.assertNotIn("second private row", joined_arguments)

    def test_x_post_preview_is_bounded_sanitized_and_unauthenticated(self) -> None:
        class Headers:
            @staticmethod
            def get_content_type() -> str:
                return "application/json"

        class Response:
            headers = Headers()

            def __enter__(self) -> "Response":
                return self

            def __exit__(self, *ignored: object) -> None:
                return None

            @staticmethod
            def read(ignored_limit: int) -> bytes:
                del ignored_limit
                return json.dumps(
                    {
                        "url": "https://twitter.com/example/status/12345",
                        "html": (
                            '<blockquote class="twitter-tweet"><p>Hello '
                            '<a href="https://x.com/example">@example</a>!'
                            "</p>&mdash; Example (@example)</blockquote>"
                        )
                    }
                ).encode("utf-8")

        class Opener:
            def __init__(self) -> None:
                self.calls: list[tuple[object, int]] = []

            def open(self, request: object, *, timeout: int) -> Response:
                self.calls.append((request, timeout))
                return Response()

        opener = Opener()
        client = imessage_todo.LinkPreviewClient(opener)
        output = client.render(
            "https://twitter.com/example/status/12345?tracking=private"
        )

        self.assertIn("Hello @example!", output)
        self.assertIn("Example (@example)", output)
        self.assertIn("https://x.com/example/status/12345", output)
        request, timeout = opener.calls[0]
        self.assertEqual(timeout, 5)
        self.assertNotIn("tracking", request.full_url)
        self.assertTrue(request.full_url.startswith(imessage_todo.X_OEMBED_ENDPOINT))
        self.assertIsNone(request.get_header("Authorization"))

    def test_x_post_url_canonicalization_rejects_unsafe_or_non_post_urls(self) -> None:
        self.assertEqual(
            imessage_todo.canonical_x_post_url(
                "https://www.twitter.com/Example/status/12345/photo/1?source=share"
            ),
            "https://x.com/Example/status/12345",
        )
        rejected = (
            "http://x.com/example/status/12345",
            "https://x.com.evil.test/example/status/12345",
            "https://user@x.com/example/status/12345",
            "https://x.com:444/example/status/12345",
            "https://x.com/i/web/status/12345",
            "https://x.com/example/status/12345678901234567890",
            "https://x.com/example",
        )
        for value in rejected:
            with self.subTest(value=value):
                self.assertIsNone(imessage_todo.canonical_x_post_url(value))

    def test_non_x_link_preview_never_opens_the_network(self) -> None:
        opener = mock.Mock()
        output = imessage_todo.LinkPreviewClient(opener).render(
            "https://example.test/private/path"
        )

        self.assertIn("not fetched", output)
        opener.open.assert_not_called()

    def test_picker_link_preview_uses_only_ephemeral_manifest_in_arguments(self) -> None:
        candidate = one_candidate(
            "private note https://twitter.com/example/status/12345?tracking=private"
        )

        class InspectingFzf(imessage_todo.FzfClient):
            def __init__(self) -> None:
                super().__init__(executable="fzf")
                self.arguments: list[str] = []

            def _run(self, arguments: object, lines: object) -> SimpleNamespace:
                del lines
                self.arguments = list(arguments)
                preview = next(
                    item for item in self.arguments if item.startswith("--preview=")
                )
                command = shlex.split(preview.removeprefix("--preview="))
                manifest = Path(command[-2])
                self.assertTrue(manifest.exists())
                self.assertEqual(stat.S_IMODE(manifest.stat().st_mode), 0o600)
                self.assertEqual(stat.S_IMODE(manifest.parent.stat().st_mode), 0o700)
                manifest_text = manifest.read_text(encoding="utf-8")
                if "private note" in manifest_text or "tracking" in manifest_text:
                    raise AssertionError("private row content reached preview manifest")
                if "https://x.com/example/status/12345" not in manifest_text:
                    raise AssertionError("canonical X Post URL is missing")
                return SimpleNamespace(returncode=130, stdout="", stderr="")

            def assertTrue(self, value: object) -> None:
                if not value:
                    raise AssertionError("expected true")

            def assertEqual(self, actual: object, expected: object) -> None:
                if actual != expected:
                    raise AssertionError(f"{actual!r} != {expected!r}")

        fzf = InspectingFzf()
        self.assertIsNone(fzf.choose_action([candidate], {}))
        joined = " ".join(fzf.arguments)
        self.assertIn("__preview", joined)
        self.assertNotIn(candidate.url, joined)
        self.assertNotIn("private note", joined)

    def test_review_picker_can_revise_staged_actions_and_leave_pending(self) -> None:
        candidates = [
            one_candidate("first", row_id=1),
            one_candidate("second", row_id=2),
            one_candidate("third", row_id=3),
        ]

        class ScriptedFzf:
            def __init__(self) -> None:
                self.responses = [
                    ("enter", [candidates[0].candidate_id]),
                    ("ctrl-x", [candidates[1].candidate_id]),
                    ("ctrl-p", [candidates[0].candidate_id]),
                    ("enter", [candidates[2].candidate_id]),
                    None,
                ]

            def choose_action(
                self, ignored: object, ignored_actions: object
            ) -> object:
                return self.responses.pop(0)

        selection = imessage_todo.review_picker(candidates, ScriptedFzf())

        self.assertEqual(selection.creates, [candidates[2]])
        self.assertEqual(selection.dismissals, [candidates[1]])
        staged = {item.candidate_id for item in selection.creates + selection.dismissals}
        self.assertNotIn(candidates[0].candidate_id, staged)
        self.assertEqual(selection.pending_count, 1)

    def test_bulk_create_is_reversible_and_skips_duplicates(self) -> None:
        fresh = one_candidate("fresh", row_id=1)
        duplicate = imessage_todo.dataclasses.replace(
            one_candidate("https://example.test/existing", row_id=2),
            existing_url_issue="https://github.com/sethkvam/todo/issues/1",
        )
        captured = imessage_todo.dataclasses.replace(
            one_candidate("captured", row_id=3), existing_source_issue="receipt",
        )
        test = self

        class Picker:
            calls = 0

            def choose_action(self, candidates, actions):
                self.calls += 1
                test.assertEqual(candidates, [fresh, duplicate])
                if self.calls == 1:
                    test.assertEqual(actions, {fresh.candidate_id: "create"})
                    return "ctrl-p", [fresh.candidate_id]
                test.assertEqual(actions, {})
                return None

        selection = imessage_todo.review_picker(
            [fresh, duplicate, captured], Picker(), create_all=True,
        )
        self.assertEqual(selection.creates, [])
        self.assertEqual(selection.pending_count, 2)

    def test_bulk_date_range_boundaries_confirmation_and_dry_run(self) -> None:
        for dry_run, confirmation in [(True, "CONFIRM"), (False, "cancel"), (False, "CONFIRM")]:
            with self.subTest(dry_run=dry_run, confirmation=confirmation), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                paths = imessage_todo.Paths(
                    config=root / "config.json", state=root / "state.sqlite3",
                    lock=root / "review.lock", messages_db=root / "chat.db",
                )
                start = dt.datetime(2026, 8, 10).astimezone(UTC)
                end = dt.datetime(2026, 8, 12).astimezone(UTC)
                create_messages_database(paths.messages_db, messages=(
                    (1, 1, "old", "outside note https://example.test/shared", start - dt.timedelta(seconds=1)),
                    (2, 1, "first", "inside note https://example.test/shared", start),
                    (3, 1, "last", "todo: last included", end - dt.timedelta(seconds=1)),
                    (4, 1, "later", "todo: outside later", end),
                ))
                config_before = write_config(paths.config)
                github = FakeGitHub([
                    "https://github.com/sethkvam/todo/issues/91",
                    "https://github.com/sethkvam/todo/issues/92",
                ])
                test = self

                class Picker:
                    def choose_action(self, candidates, actions):
                        test.assertEqual(len(candidates), 2)
                        test.assertEqual(set(actions.values()), {"create"})
                        test.assertEqual(len(actions), 2)
                        test.assertTrue(all("outside" not in item.text for item in candidates))
                        test.assertTrue(all(item.occurrence_count == 1 for item in candidates))
                        return None

                args = imessage_todo.build_parser().parse_args([
                    "review", "--since", "2026-08-10", "--until", "2026-08-11", "--create-all",
                ] + (["--dry-run"] if dry_run else []))
                answers = iter(["", "", confirmation])
                with contextlib.redirect_stdout(io.StringIO()):
                    result = imessage_todo.run_review(
                        args, paths, fzf=Picker(), github_factory=lambda _: github,
                        input_fn=lambda _: next(answers), require_tty=False,
                    )
                self.assertEqual(result, 0)
                self.assertEqual(paths.config.read_bytes(), config_before)
                writes = not dry_run and confirmation == "CONFIRM"
                self.assertEqual(len(github.created), 2 if writes else 0)
                self.assertEqual(paths.state.exists(), writes)

    def test_invalid_review_dates_fail_before_discovery(self) -> None:
        parser = imessage_todo.build_parser()
        for value in ["2026-02-30", "20260810", "yesterday"]:
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                parser.parse_args(["review", "--since", value])
        args = parser.parse_args(["review", "--since", "2026-08-12", "--until", "2026-08-10"])
        with self.assertRaisesRegex(imessage_todo.IngestionError, "--since must"):
            imessage_todo.run_review(args, None, require_tty=False)

    def test_review_picker_preserves_approved_retry_without_false_pending_control(self) -> None:
        retry = imessage_todo.dataclasses.replace(
            one_candidate("todo: retry this capture"),
            saved_approved=True,
        )

        class UnexpectedFzf:
            def choose_action(self, ignored: object, ignored_actions: object) -> object:
                self.fail("approved retries should bypass reversible fresh staging")

            def fail(self, message: str) -> None:
                raise AssertionError(message)

        selection = imessage_todo.review_picker([retry], UnexpectedFzf())

        self.assertEqual(selection.creates, [retry])
        self.assertEqual(selection.dismissals, [])
        self.assertEqual(selection.pending_count, 0)

    def test_summary_supports_label_correction_and_explicit_url_override(self) -> None:
        candidate = one_candidate("note https://example.test/path")
        candidate = imessage_todo.dataclasses.replace(
            candidate,
            existing_url_issue="https://github.com/sethkvam/todo/issues/9",
        )
        selection = imessage_todo.ReviewSelection(
            creates=[candidate],
            dismissals=[],
            labels={candidate.candidate_id: "explore"},
            url_overrides=set(),
        )
        answers = iter(
            ["implement,work-related,non-tech", "OVERRIDE", "CONFIRM"]
        )

        with contextlib.redirect_stdout(io.StringIO()):
            confirmed = imessage_todo.finalize_selection(
                selection, input_fn=lambda _: next(answers)
            )

        self.assertTrue(confirmed)
        self.assertEqual(selection.labels[candidate.candidate_id], "implement")
        self.assertEqual(
            selection.supplemental_labels[candidate.candidate_id],
            ("work-related", "non-tech"),
        )
        self.assertEqual(selection.url_overrides, {candidate.candidate_id})

    def test_summary_adds_supplemental_label_without_replacing_workflow(self) -> None:
        candidate = one_candidate("todo: buy replacement filters")
        selection = imessage_todo.ReviewSelection(
            creates=[candidate],
            dismissals=[],
            labels={candidate.candidate_id: "inbox"},
            url_overrides=set(),
        )
        answers = iter(["shopping-action", "CONFIRM"])

        with contextlib.redirect_stdout(io.StringIO()):
            confirmed = imessage_todo.finalize_selection(
                selection, input_fn=lambda _: next(answers)
            )

        self.assertTrue(confirmed)
        self.assertEqual(selection.labels[candidate.candidate_id], "inbox")
        self.assertEqual(
            selection.supplemental_labels[candidate.candidate_id],
            ("shopping-action",),
        )

    def test_dry_run_summary_reports_staged_and_pending_counts(self) -> None:
        create = one_candidate("todo: create this", row_id=1)
        dismiss = one_candidate("dismiss this", row_id=2)
        selection = imessage_todo.ReviewSelection(
            creates=[create],
            dismissals=[dismiss],
            labels={create.candidate_id: "inbox"},
            url_overrides=set(),
            pending_count=3,
        )
        output = io.StringIO()
        prompts: list[str] = []
        answers = iter(["", "CONFIRM"])

        def answer(prompt: str) -> str:
            prompts.append(prompt)
            return next(answers)

        with contextlib.redirect_stdout(output):
            confirmed = imessage_todo.finalize_selection(
                selection,
                input_fn=answer,
                dry_run=True,
            )

        self.assertTrue(confirmed)
        self.assertIn("Dry-run summary", output.getvalue())
        self.assertIn("1 create  1 dismiss  3 pending", output.getvalue())
        self.assertIn("Pending (3)", output.getvalue())
        self.assertIn("no state or GitHub changes", prompts[-1])

    def test_summary_blank_confirmation_keeps_waiting(self) -> None:
        dismiss = one_candidate("dismiss this")

        for dry_run in (False, True):
            with self.subTest(dry_run=dry_run):
                selection = imessage_todo.ReviewSelection(
                    creates=[],
                    dismissals=[dismiss],
                    labels={},
                    url_overrides=set(),
                )
                answers = iter(["", "CONFIRM"])
                prompts: list[str] = []

                def answer(prompt: str) -> str:
                    prompts.append(prompt)
                    return next(answers)

                with contextlib.redirect_stdout(io.StringIO()):
                    confirmed = imessage_todo.finalize_selection(
                        selection,
                        input_fn=answer,
                        dry_run=dry_run,
                    )

                self.assertTrue(confirmed)
                self.assertEqual(len(prompts), 2)

    def test_issue_for_link_exports_only_its_url_note_timestamp_and_marker(self) -> None:
        candidates = imessage_todo.occurrence_candidates(
            [
                source_message(
                    "compare these https://one.test/a and https://two.test/b",
                    sent_at=NOW,
                )
            ]
        )
        first, second = candidates

        draft = imessage_todo.issue_for(first, "explore")

        self.assertIn(first.url, draft.body)
        self.assertNotIn(second.url, draft.body)
        self.assertIn("compare these and", draft.body)
        self.assertIn(imessage_todo.iso_z(NOW), draft.body)
        self.assertIn(first.source_marker, draft.body)
        self.assertNotIn("chat-", draft.body)

    def test_issue_body_preserves_newlines_and_removes_unsafe_controls(self) -> None:
        candidate = one_candidate(
            "todo: first line\nsecond line with \x00NUL \x1bESC and \x7fDEL"
        )

        draft = imessage_todo.issue_for(candidate, "inbox")

        self.assertIn("first line\nsecond line", draft.body)
        self.assertNotIn("\x00", draft.body)
        self.assertNotIn("\x1b", draft.body)
        self.assertNotIn("\x7f", draft.body)

    def test_existing_source_and_url_matches_are_exact_and_url_needs_override(self) -> None:
        original = one_candidate("note https://example.test/Exact")
        same_url_new_source = one_candidate(
            "later https://example.test/Exact", row_id=2
        )
        issue_url = "https://github.com/sethkvam/todo/issues/41"
        existing = imessage_todo.extract_existing_issues(
            [
                {
                    "url": issue_url,
                    "body": (
                        f"iMessage-Todo-Source: `{original.source_marker}`\n"
                        f"URL: {original.url}\n"
                    ),
                }
            ]
        )

        prepared, _ = imessage_todo.prepare_candidates(
            [original, same_url_new_source],
            imessage_todo.StateSnapshot.empty(),
            existing,
        )

        self.assertEqual(len(prepared), 1, "same exact URL consolidates locally")
        combined = prepared[0]
        self.assertEqual(combined.existing_source_issue, issue_url)
        self.assertEqual(combined.existing_url_issue, issue_url)
        self.assertFalse(combined.creatable)
        self.assertNotIn(
            "https://example.test/exact",
            existing.urls,
            "URL matching must not case-fold or normalize",
        )

        url_only = imessage_todo.dataclasses.replace(
            same_url_new_source,
            existing_url_issue=issue_url,
        )
        selection = imessage_todo.review_picker([url_only], SelectAllFzf())
        self.assertEqual(selection.creates, [url_only])
        self.assertEqual(selection.url_overrides, set())

    def test_config_and_state_are_0600_and_do_not_store_message_text_or_source_url(self) -> None:
        raw_text = "very private project thought"
        raw_url = "https://secret.example/private/path"
        candidate = one_candidate(f"{raw_text} {raw_url}")
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            config_path = root / "config/config.json"
            state_path = root / "state/state.sqlite3"
            write_config(config_path)
            state = imessage_todo.StateStore(state_path)
            state.dismiss(candidate)

            config_bytes = config_path.read_bytes()
            state_bytes = state_path.read_bytes()

            self.assertEqual(stat.S_IMODE(config_path.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(state_path.stat().st_mode), 0o600)
            self.assertNotIn(raw_text.encode(), config_bytes + state_bytes)
            self.assertNotIn(raw_url.encode(), config_bytes + state_bytes)
            self.assertNotIn(candidate.text.encode(), state_bytes)

    def test_state_migrates_v1_and_preserves_supplemental_labels_for_retry(self) -> None:
        old_candidate = one_candidate("todo: existing item", row_id=1)
        new_candidate = one_candidate("todo: shopping item", row_id=2)
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            state_path = Path(directory) / "state.sqlite3"
            connection = sqlite3.connect(state_path)
            try:
                connection.executescript(
                    """
                    CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                    INSERT INTO metadata(key, value) VALUES('schema_version', '1');
                    CREATE TABLE occurrence_decisions (
                        occurrence_hash TEXT PRIMARY KEY,
                        candidate_hash TEXT NOT NULL,
                        source_hash TEXT NOT NULL,
                        decision TEXT NOT NULL
                            CHECK(decision IN ('approved','dismissed','captured')),
                        label TEXT
                            CHECK(label IS NULL OR label IN ('inbox','explore','implement')),
                        decided_at TEXT NOT NULL,
                        issue_url TEXT,
                        failure_detail TEXT
                    );
                    """
                )
                connection.execute(
                    "INSERT INTO occurrence_decisions VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                    (
                        old_candidate.occurrence_hashes[0],
                        old_candidate.candidate_hash,
                        old_candidate.source_hashes[0],
                        "approved",
                        "inbox",
                        imessage_todo.iso_z(NOW),
                        None,
                        None,
                    ),
                )
                connection.commit()
            finally:
                connection.close()
            state_path.chmod(0o600)

            state = imessage_todo.StateStore(state_path)
            legacy_snapshot = state.snapshot()
            self.assertEqual(
                next(iter(legacy_snapshot.decisions.values())).supplemental_labels,
                (),
            )

            state.approve(new_candidate, "inbox", ("shopping-action", "non-tech"))
            migrated = state.snapshot()

            self.assertEqual(
                {record.supplemental_labels for record in migrated.decisions.values()},
                {(), ("shopping-action", "non-tech")},
            )
            connection = sqlite3.connect(state_path)
            try:
                version = connection.execute(
                    "SELECT value FROM metadata WHERE key = 'schema_version'"
                ).fetchone()
            finally:
                connection.close()
            self.assertEqual(version, ("2",))

    def test_messages_access_and_schema_fail_with_actionable_diagnostics(self) -> None:
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            missing = root / "missing-chat.db"
            with self.assertRaisesRegex(
                imessage_todo.MessagesAccessError, "personal Mac"
            ):
                imessage_todo.MessagesDatabase(missing).probe()

            blocked = root / "blocked-chat.db"
            blocked.touch()
            with mock.patch.object(
                imessage_todo.sqlite3,
                "connect",
                side_effect=sqlite3.OperationalError("authorization denied"),
            ):
                with self.assertRaisesRegex(
                    imessage_todo.MessagesAccessError, "Full Disk Access"
                ):
                    imessage_todo.MessagesDatabase(blocked).probe()

            malformed = root / "malformed.db"
            sqlite3.connect(malformed).close()
            with self.assertRaisesRegex(
                imessage_todo.MessagesSchemaError, "missing table"
            ):
                imessage_todo.MessagesDatabase(malformed).probe()

    def test_dry_run_performs_review_but_writes_no_config_state_or_github_issue(self) -> None:
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            paths = imessage_todo.Paths(
                config=root / "config/config.json",
                state=root / "state/state.sqlite3",
                lock=root / "state/review.lock",
                messages_db=root / "chat.db",
            )
            create_messages_database(
                paths.messages_db,
                messages=((1, 1, "dry", "todo: keep this local", NOW),),
            )
            config_before = write_config(paths.config)
            github = FakeGitHub()
            output = io.StringIO()
            answers = iter(["", "CONFIRM"])
            timings = io.StringIO()

            with contextlib.redirect_stdout(output), contextlib.redirect_stderr(timings):
                result = imessage_todo.run_review(
                    SimpleNamespace(repo=None, dry_run=True, timings=True),
                    paths,
                    fzf=SelectAllFzf(),
                    github_factory=lambda _: github,
                    input_fn=lambda _: next(answers),
                    require_tty=False,
                )

            self.assertEqual(result, 0)
            self.assertEqual(paths.config.read_bytes(), config_before)
            self.assertFalse(paths.state.exists())
            self.assertEqual(github.created, [])
            self.assertEqual(github.existing_calls, 1)
            self.assertIn("Dry run complete", output.getvalue())
            self.assertEqual(len(timings.getvalue().splitlines()), 3)
            for stage in ("remote-reconciliation", "message-discovery", "candidate-preparation"):
                self.assertIn(f"Timing {stage}:", timings.getvalue())
            self.assertNotIn("keep this local", timings.getvalue())

    def test_review_uses_configured_linear_destination_and_records_receipt(self) -> None:
        receipt = "https://linear.app/personal/issue/PER-9/captured"
        linear = FakeLinear([receipt])
        observed_targets: list[str] = []

        def linear_factory(target: str) -> FakeLinear:
            observed_targets.append(target)
            return linear

        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            paths = imessage_todo.Paths(
                config=root / "config/config.json",
                state=root / "state/state.sqlite3",
                lock=root / "state/review.lock",
                messages_db=root / "chat.db",
            )
            create_messages_database(
                paths.messages_db,
                messages=((1, 1, "linear", "todo: capture in Linear", NOW),),
            )
            write_linear_config(paths.config)
            answers = iter(["", "CONFIRM"])

            with contextlib.redirect_stdout(io.StringIO()):
                result = imessage_todo.run_review(
                    SimpleNamespace(repo=None, linear_team=None, dry_run=False),
                    paths,
                    fzf=SelectAllFzf(),
                    github_factory=lambda _: self.fail("GitHub client was selected"),
                    linear_factory=linear_factory,
                    input_fn=lambda _: next(answers),
                    require_tty=False,
                )

            snapshot = imessage_todo.StateStore(paths.state).snapshot()
            record = next(iter(snapshot.decisions.values()))
            self.assertEqual(result, 0)
            self.assertEqual(observed_targets, ["team-personal"])
            self.assertEqual(record.decision, imessage_todo.Decision.CAPTURED)
            self.assertEqual(record.issue_url, receipt)

    def test_linear_graphql_failure_cannot_echo_private_draft(self) -> None:
        private_text = "classified linear note"
        client = ScriptedLinear(
            [
                linear_team_response(),
                imessage_todo.IngestionError(
                    f"server echoed private input: {private_text}"
                ),
            ]
        )
        draft = imessage_todo.issue_for(
            one_candidate(f"todo: {private_text}"), "inbox"
        )

        with self.assertRaises(imessage_todo.CaptureError) as caught:
            client.create_issue(draft)

        self.assertEqual(caught.exception.detail, "Linear issue creation failed")
        self.assertEqual(caught.exception.safe_detail, "Linear issue creation failed")
        self.assertNotIn(private_text, str(caught.exception))

    def test_partial_success_retries_only_failed_approved_candidate(self) -> None:
        issue_one = "https://github.com/sethkvam/todo/issues/51"
        issue_two = "https://github.com/sethkvam/todo/issues/52"
        failure = imessage_todo.CaptureError(
            "GitHub issue creation failed (exit 1)",
            safe_detail="GitHub issue creation failed (exit 1)",
        )
        github = FakeGitHub([issue_one, failure, issue_two])
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            paths = imessage_todo.Paths(
                config=root / "config/config.json",
                state=root / "state/state.sqlite3",
                lock=root / "state/review.lock",
                messages_db=root / "chat.db",
            )
            create_messages_database(
                paths.messages_db,
                messages=(
                    (1, 1, "first", "todo: first private item", NOW),
                    (2, 1, "second", "todo: second private item", NOW + dt.timedelta(seconds=1)),
                ),
            )
            write_config(paths.config)

            first_answers = iter(["", "", "CONFIRM"])
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                first_result = imessage_todo.run_review(
                    SimpleNamespace(repo=None, dry_run=False),
                    paths,
                    fzf=SelectAllFzf(),
                    github_factory=lambda _: github,
                    input_fn=lambda _: next(first_answers),
                    require_tty=False,
                )
            first_snapshot = imessage_todo.StateStore(paths.state).snapshot()
            first_decisions = [record.decision for record in first_snapshot.decisions.values()]
            self.assertEqual(first_result, 1)
            self.assertCountEqual(
                first_decisions,
                [imessage_todo.Decision.CAPTURED, imessage_todo.Decision.APPROVED],
            )

            retry_answers = iter(["", "CONFIRM"])
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                retry_result = imessage_todo.run_review(
                    SimpleNamespace(repo=None, dry_run=False),
                    paths,
                    fzf=SelectAllFzf(),
                    github_factory=lambda _: github,
                    input_fn=lambda _: next(retry_answers),
                    require_tty=False,
                )
            final_snapshot = imessage_todo.StateStore(paths.state).snapshot()
            self.assertEqual(retry_result, 0)
            self.assertTrue(
                all(
                    record.decision is imessage_todo.Decision.CAPTURED
                    for record in final_snapshot.decisions.values()
                )
            )

            with contextlib.redirect_stdout(io.StringIO()):
                final_result = imessage_todo.run_review(
                    SimpleNamespace(repo=None, dry_run=False),
                    paths,
                    fzf=SelectAllFzf(),
                    github_factory=lambda _: github,
                    input_fn=lambda _: self.fail("no prompt expected"),
                    require_tty=False,
                )
            self.assertEqual(final_result, 0)
            self.assertEqual(len(github.created), 3)
            self.assertEqual({draft.title for draft in github.created}, {"first private item", "second private item"})

    def test_future_occurrence_of_dismissed_exact_url_reappears(self) -> None:
        old = one_candidate("old note https://example.test/read", row_id=1)
        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            state = imessage_todo.StateStore(Path(directory) / "state.sqlite3")
            state.dismiss(old)
            newer = one_candidate(
                "new note https://example.test/read",
                row_id=2,
                sent_at=NOW + dt.timedelta(days=1),
            )

            prepared, _ = imessage_todo.prepare_candidates(
                [old, newer], state.snapshot(), imessage_todo.ExistingIssues.empty()
            )

            self.assertEqual(prepared, [newer])
            self.assertEqual(prepared[0].occurrence_count, 1)

    def test_issue_body_temp_file_is_0600_while_github_reads_it(self) -> None:
        observed: dict[str, object] = {}

        class InspectingGitHub(imessage_todo.GitHubClient):
            def __init__(self) -> None:
                super().__init__("sethkvam/todo", executable="gh")

            def _run(self, arguments: list[str]) -> SimpleNamespace:
                body_path = Path(arguments[arguments.index("--body-file") + 1])
                observed["mode"] = stat.S_IMODE(body_path.stat().st_mode)
                observed["body"] = body_path.read_text(encoding="utf-8")
                observed["path"] = body_path
                observed["arguments"] = arguments
                return SimpleNamespace(
                    returncode=0,
                    stdout="https://github.com/sethkvam/todo/issues/61\n",
                    stderr="",
                )

        draft = imessage_todo.issue_for(
            one_candidate("todo: private"),
            "inbox",
            ("work-related", "non-tech"),
        )
        receipt = InspectingGitHub().create_issue(draft)

        self.assertEqual(receipt, "https://github.com/sethkvam/todo/issues/61")
        self.assertEqual(observed["mode"], 0o600)
        self.assertEqual(observed["body"], draft.body)
        arguments = observed["arguments"]
        self.assertEqual(
            [
                arguments[index + 1]
                for index, value in enumerate(arguments)
                if value == "--label"
            ],
            ["inbox", "work-related", "non-tech"],
        )
        self.assertFalse(Path(observed["path"]).exists())

    def test_echoed_github_failure_never_reaches_error_or_durable_state(self) -> None:
        private_text = "classified launch plan"

        class EchoingFailureGitHub(imessage_todo.GitHubClient):
            def __init__(self) -> None:
                super().__init__("sethkvam/todo", executable="gh")
                self.echoed_outputs: list[str] = []

            def existing_issues(self) -> imessage_todo.ExistingIssues:
                return imessage_todo.ExistingIssues.empty()

            def _run(self, arguments: list[str]) -> SimpleNamespace:
                title = arguments[arguments.index("--title") + 1]
                body_path = Path(arguments[arguments.index("--body-file") + 1])
                echoed = title + "\n" + body_path.read_text(encoding="utf-8")
                self.echoed_outputs.append(echoed)
                return SimpleNamespace(returncode=1, stdout=echoed, stderr=echoed)

        github = EchoingFailureGitHub()
        candidate = one_candidate(f"todo: {private_text}")
        draft = imessage_todo.issue_for(candidate, "inbox")
        with self.assertRaises(imessage_todo.CaptureError) as caught:
            github.create_issue(draft)
        self.assertIn(private_text, github.echoed_outputs[0])
        self.assertNotIn(private_text, caught.exception.detail)
        self.assertNotIn(private_text, caught.exception.safe_detail)
        self.assertEqual(
            caught.exception.safe_detail,
            "GitHub issue creation failed (exit 1)",
        )

        with tempfile.TemporaryDirectory(prefix="imessage-todo-test-") as directory:
            root = Path(directory)
            paths = imessage_todo.Paths(
                config=root / "config/config.json",
                state=root / "state/state.sqlite3",
                lock=root / "state/review.lock",
                messages_db=root / "chat.db",
            )
            create_messages_database(
                paths.messages_db,
                messages=((1, 1, "private", f"todo: {private_text}", NOW),),
            )
            write_config(paths.config)
            answers = iter(["", "CONFIRM"])
            stderr = io.StringIO()
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(stderr):
                result = imessage_todo.run_review(
                    SimpleNamespace(repo=None, dry_run=False),
                    paths,
                    fzf=SelectAllFzf(),
                    github_factory=lambda _: github,
                    input_fn=lambda _: next(answers),
                    require_tty=False,
                )

            state_bytes = paths.state.read_bytes()
            self.assertEqual(result, 1)
            self.assertIn(private_text, github.echoed_outputs[-1])
            self.assertNotIn(private_text, stderr.getvalue())
            self.assertNotIn(private_text.encode(), state_bytes)
            snapshot = imessage_todo.StateStore(paths.state).snapshot()
            record = next(iter(snapshot.decisions.values()))
            self.assertEqual(record.decision, imessage_todo.Decision.APPROVED)
            self.assertEqual(
                record.failure_detail,
                "GitHub issue creation failed (exit 1)",
            )


if __name__ == "__main__":
    unittest.main()
