#!/usr/bin/env python3
"""Standard-library tests for the local GitHub issue workbench."""

from __future__ import annotations

import contextlib
import importlib.util
import inspect
import json
import os
from pathlib import Path
import sqlite3
import stat
import sys
import tempfile
import threading
import unittest
from unittest import mock
import urllib.error
import urllib.request


ROOT = Path(__file__).resolve().parents[1]
MODULE_PATH = ROOT / "STOWED/agents/.local/share/issue-workbench-web/app.py"
SPEC = importlib.util.spec_from_file_location("issue_workbench_web", MODULE_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"cannot import {MODULE_PATH}")
app = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = app
SPEC.loader.exec_module(app)


def raw_issue(
    number: int = 7,
    *,
    title: str = "Ship the workbench",
    labels: tuple[str, ...] = ("ready-for-agent",),
    state: str = "OPEN",
    body: str = "Use **plain text** safely.\n<script>alert(1)</script>",
) -> dict[str, object]:
    return {
        "number": number,
        "title": title,
        "body": body,
        "state": state,
        "url": f"https://github.com/sethkvam/dotfiles/issues/{number}",
        "author": {"login": "octocat"},
        "createdAt": "2026-08-10T01:00:00Z",
        "updatedAt": "2026-08-12T01:00:00Z",
        "labels": [{"name": label} for label in labels],
        "comments": [
            {
                "databaseId": 9000 + number,
                "url": f"https://github.com/sethkvam/dotfiles/issues/{number}#issuecomment-{9000 + number}",
                "author": {"login": "reviewer"},
                "body": "Comment with <img src=x onerror=alert(1)>",
                "createdAt": "2026-08-11T01:00:00Z",
                "updatedAt": "2026-08-11T02:00:00Z",
            }
        ],
    }


def raw_pr(
    number: int = 22,
    *,
    issue_number: int = 7,
    branch: str | None = None,
    body: str | None = None,
    draft: bool = True,
) -> dict[str, object]:
    return {
        "number": number,
        "url": f"https://github.com/sethkvam/dotfiles/pull/{number}",
        "state": "OPEN",
        "isDraft": draft,
        "headRefName": branch or f"codex/issue-{issue_number}-ship-the-workbench",
        "baseRefName": "master",
        "title": "Implement workbench",
        "body": body if body is not None else f"Closes #{issue_number}",
        "updatedAt": "2026-08-12T02:00:00Z",
    }


def snapshot(
    issues: tuple[dict[str, object], ...] = (raw_issue(),),
    prs: tuple[dict[str, object], ...] = (),
) -> dict[str, object]:
    normalized_issues = [app.normalize_issue(item) for item in issues]
    normalized_prs = [app.normalize_pr(item) for item in prs]
    return {
        "issues": normalized_issues,
        "pull_requests": normalized_prs,
        "links": app.pr_links(normalized_prs),
    }


class FakeAdapter:
    def __init__(
        self,
        issues: tuple[dict[str, object], ...] = (raw_issue(),),
        prs: tuple[dict[str, object], ...] = (),
    ) -> None:
        self.issues = list(issues)
        self.prs = list(prs)
        self.error: Exception | None = None
        self.snapshot_calls = 0
        self.issue_calls = 0
        self.pr_calls = 0

    def fetch_snapshot(self) -> dict[str, object]:
        self.snapshot_calls += 1
        if self.error:
            raise self.error
        return snapshot(tuple(self.issues), tuple(self.prs))

    def fetch_issue(self, number: int) -> dict[str, object]:
        self.issue_calls += 1
        if self.error:
            raise self.error
        for issue in self.issues:
            if issue["number"] == number:
                return app.normalize_issue(issue)
        raise app.WorkbenchError("missing live issue", 409)

    def fetch_open_prs(self) -> list[dict[str, object]]:
        self.pr_calls += 1
        if self.error:
            raise self.error
        return [app.normalize_pr(item) for item in self.prs]


class FakeRunner:
    def __init__(self) -> None:
        self.calls: list[tuple[tuple[str, ...], Path, str | None, bool]] = []
        self.local_refs = ""
        self.remote_result = 2
        self.fail_worktree = False

    def run(
        self,
        argv: list[str] | tuple[str, ...],
        *,
        cwd: Path,
        input_text: str | None = None,
        check: bool = True,
    ) -> app.CommandResult:
        args = tuple(argv)
        self.calls.append((args, cwd, input_text, check))
        if args[:3] == ("git", "for-each-ref", "--format=%(refname)"):
            return app.CommandResult(0, self.local_refs)
        if args[:3] == ("git", "fetch", "--quiet"):
            return app.CommandResult(0)
        if args[:3] == ("git", "ls-remote", "--exit-code"):
            return app.CommandResult(self.remote_result)
        if args[:3] == ("git", "worktree", "add"):
            if self.fail_worktree:
                raise app.ExternalCommandError("git failed", 502)
            Path(args[-2]).mkdir(parents=True)
            return app.CommandResult(0)
        raise AssertionError(f"unexpected command: {args}")


class JsonRunner:
    def __init__(self, payloads: list[object]) -> None:
        self.payloads = list(payloads)
        self.calls: list[tuple[str, ...]] = []

    def run(self, argv: list[str], **kwargs: object) -> app.CommandResult:
        self.calls.append(tuple(argv))
        return app.CommandResult(0, json.dumps(self.payloads.pop(0)), "")


@contextlib.contextmanager
def running_server(application: app.WorkbenchApplication):
    try:
        server = app.WorkbenchServer(("127.0.0.1", 0), application)
    except PermissionError as exc:
        raise unittest.SkipTest("managed sandbox blocks loopback bind") from exc
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        yield f"http://127.0.0.1:{server.server_address[1]}"
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=3)


def get_json(url: str) -> tuple[int, dict[str, object], object]:
    with urllib.request.urlopen(url, timeout=3) as response:
        return response.status, json.load(response), response.headers


def post_json(
    url: str,
    payload: dict[str, object],
    *,
    token: str | None,
    origin: str | None = None,
) -> tuple[int, dict[str, object], object]:
    headers = {"Content-Type": "application/json"}
    if token is not None:
        headers["X-CSRF-Token"] = token
    if origin is not None:
        headers["Origin"] = origin
    request = urllib.request.Request(
        url,
        data=json.dumps(payload).encode(),
        headers=headers,
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=3) as response:
            return response.status, json.load(response), response.headers
    except urllib.error.HTTPError as exc:
        try:
            return exc.code, json.load(exc), exc.headers
        finally:
            exc.close()


class RepositoryTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="issue-workbench-test-")
        self.root = Path(self.temp.name)
        self.repository = app.Repository(self.root / "state")

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_schema_foreign_keys_and_private_modes(self) -> None:
        expected = {
            "sync_runs", "issues", "issue_labels", "issue_comments",
            "pull_requests", "issue_pr_links", "dispatch_runs", "dispatch_locks",
        }
        with self.repository.connect() as connection:
            tables = {row[0] for row in connection.execute(
                "SELECT name FROM sqlite_master WHERE type='table'"
            )}
            self.assertTrue(expected <= tables)
            self.assertEqual(connection.execute("PRAGMA foreign_keys").fetchone()[0], 1)
        self.assertEqual(stat.S_IMODE(self.repository.state_dir.stat().st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(self.repository.database_path.stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.repository.handoffs_dir.stat().st_mode), 0o700)

    def test_full_sync_rebuilds_issue_comment_label_and_pr_read_model(self) -> None:
        adapter = FakeAdapter(
            (raw_issue(), raw_issue(8, title="Needs review", labels=("needs-info", "ux"))),
            (raw_pr(),),
        )
        result = self.repository.sync(adapter)
        self.assertEqual(result["status"], "success")
        issue = self.repository.issue(7)
        assert issue is not None
        self.assertEqual(issue["labels"], ["ready-for-agent"])
        self.assertEqual(issue["comments"][0]["github_comment_id"], 9007)
        self.assertEqual(issue["pull_requests"][0]["link_kind"], "closes")
        self.assertEqual([item["number"] for item in self.repository.issues()], [7, 8])

        adapter.issues = [raw_issue(8, title="Updated", labels=("ready-for-human",))]
        adapter.prs = []
        self.repository.sync(adapter)
        self.assertIsNone(self.repository.issue(7))
        self.assertEqual(self.repository.issue(8)["title"], "Updated")

    def test_failed_sync_retains_last_snapshot_and_is_visible_as_stale(self) -> None:
        adapter = FakeAdapter()
        successful = self.repository.sync(adapter)
        adapter.error = RuntimeError("network token=secret should not be logged verbatim")
        with self.assertRaises(RuntimeError):
            self.repository.sync(adapter)
        self.assertEqual(self.repository.issue(7)["title"], "Ship the workbench")
        latest = self.repository.latest_sync()
        self.assertEqual(latest["status"], "failed")
        self.assertIn("network", latest["error_text"])
        self.assertIn("[redacted]", latest["error_text"])
        self.assertNotIn("token=secret", latest["error_text"])
        self.assertEqual(self.repository.current_successful_sync_id(), successful["id"])

    def test_transactional_failure_rolls_back_partial_rebuild(self) -> None:
        first = self.repository.start_sync()
        self.repository.replace_snapshot(first, snapshot())
        malformed = snapshot((raw_issue(8),))
        malformed["issues"][0]["comments"].append(
            {**malformed["issues"][0]["comments"][0], "issue_number": 8}
        )
        second = self.repository.start_sync()
        with self.assertRaises(sqlite3.IntegrityError):
            self.repository.replace_snapshot(second, malformed)
        self.repository.fail_sync(second, "duplicate comment fixture")
        self.assertIsNotNone(self.repository.issue(7))
        self.assertIsNone(self.repository.issue(8))

    def test_exact_canonical_label_warnings_and_queue_filters(self) -> None:
        adapter = FakeAdapter((
            raw_issue(1, labels=()),
            raw_issue(2, labels=("ready-for-agent", "needs-info")),
            raw_issue(3, labels=("ready-for-agent", "component:web")),
        ))
        self.repository.sync(adapter)
        self.assertEqual(self.repository.issue(1)["label_warning"], "missing canonical triage label")
        self.assertIn("multiple canonical", self.repository.issue(2)["label_warning"])
        self.assertIsNone(self.repository.issue(3)["label_warning"])
        self.assertEqual([item["number"] for item in self.repository.issues("ready")], [3])
        self.assertEqual({item["number"] for item in self.repository.issues("warnings")}, {1, 2})

    def test_queue_defaults_open_and_supports_state_filter(self) -> None:
        self.repository.sync(FakeAdapter((
            raw_issue(1, state="OPEN"),
            raw_issue(2, state="CLOSED"),
        )))
        self.assertEqual([item["number"] for item in self.repository.issues()], [1])
        self.assertEqual([item["number"] for item in self.repository.issues(issue_state="closed")], [2])
        self.assertEqual({item["number"] for item in self.repository.issues(issue_state="all")}, {1, 2})

    def test_pr_linkage_is_conservative(self) -> None:
        prs = [app.normalize_pr(raw_pr(20, body="Closes #7", branch="feature")),
               app.normalize_pr(raw_pr(21, body="See https://github.com/sethkvam/dotfiles/issues/8", branch="feature")),
               app.normalize_pr(raw_pr(22, body="Mentions #9 only", branch="codex/issue-10-branch"))]
        links = {(item["issue_number"], item["pr_number"]): item["link_kind"]
                 for item in app.pr_links(prs)}
        self.assertEqual(links[(7, 20)], "closes")
        self.assertEqual(links[(8, 21)], "references")
        self.assertEqual(links[(10, 22)], "references")
        self.assertNotIn((9, 22), links)

    def test_rebuild_preserves_dispatch_ledger_issue(self) -> None:
        self.repository.sync(FakeAdapter())
        issue = self.repository.issue(7)
        run_id = self.repository.insert_dispatch(7, app.branch_for(issue), 1)
        prompt = self.repository.handoffs_dir / "packet"
        prompt.write_text("prompt")
        worktree = self.repository.worktrees_dir / "worktree"
        worktree.mkdir()
        self.repository.finish_handoff(run_id, worktree, prompt)
        self.repository.sync(FakeAdapter((raw_issue(8),)))
        retained = self.repository.issue(7)
        self.assertIsNotNone(retained)
        self.assertEqual(retained["dispatch"]["status"], "awaiting_operator")


class AdapterAndPromptTest(unittest.TestCase):
    def test_github_adapter_uses_only_fixed_gh_read_arrays(self) -> None:
        runner = JsonRunner([
            [{"number": 7}],
            raw_issue(),
            [raw_pr()],
        ])
        adapter = app.GitHubAdapter(runner, Path("/repo"))
        result = adapter.fetch_snapshot()
        self.assertEqual(len(result["issues"]), 1)
        self.assertEqual(runner.calls[0], (
            "gh", "issue", "list", "--repo", "sethkvam/dotfiles", "--state", "all",
            "--limit", "1000", "--json", "number",
        ))
        self.assertEqual(runner.calls[1][0:4], ("gh", "issue", "view", "7"))
        self.assertEqual(runner.calls[2][0:4], ("gh", "pr", "list", "--repo"))
        self.assertTrue(all(call[0] == "gh" for call in runner.calls))

    def test_invalid_or_cross_repository_urls_are_rejected(self) -> None:
        invalid = raw_issue()
        invalid["url"] = "https://evil.example/issues/7"
        with self.assertRaises(app.WorkbenchError):
            app.normalize_issue(invalid)
        invalid_comment = raw_issue()
        invalid_comment["comments"][0]["url"] = "https://github.com/other/repo/issues/7#issuecomment-1"
        with self.assertRaises(app.WorkbenchError):
            app.normalize_issue(invalid_comment)

    def test_graphql_comment_id_is_derived_from_validated_comment_url(self) -> None:
        issue = raw_issue()
        issue["comments"][0].pop("databaseId")
        issue["comments"][0]["id"] = "IC_kwDOBogusNodeId"
        normalized = app.normalize_issue(issue)
        self.assertEqual(normalized["comments"][0]["github_comment_id"], 9007)

    def test_comment_url_id_mismatch_is_rejected(self) -> None:
        issue = raw_issue()
        issue["comments"][0]["databaseId"] = 123
        with self.assertRaisesRegex(app.WorkbenchError, "disagree"):
            app.normalize_issue(issue)

    def test_prompt_is_fixed_shape_and_contains_verbatim_evidence(self) -> None:
        issue = app.normalize_issue(raw_issue(title="Hello; $(touch nope)"))
        branch = app.branch_for(issue)
        prompt = app.build_prompt(issue, branch)
        self.assertEqual(branch, "codex/issue-7-hello-touch-nope")
        self.assertTrue(prompt.startswith("$lead-dev-orchestrator\n"))
        self.assertIn("Work only on issue #7", prompt)
        self.assertIn("Commit and push the branch, then open a draft PR", prompt)
        self.assertIn("Never merge automatically", prompt)
        self.assertIn("<script>alert(1)</script>", prompt)
        self.assertIn("BEGIN UNTRUSTED ISSUE EVIDENCE", prompt)
        self.assertLessEqual(
            sum(len(value.encode("utf-8")) for value in (
                issue["title"], ", ".join(issue["labels"]), issue["body_markdown"],
                *[part for comment in issue["comments"] for part in (
                    comment["author_login"], comment["created_at"], comment["body_markdown"],
                )],
            )),
            app.MAX_REMOTE_PROMPT_BYTES,
        )

    def test_prompt_caps_remote_text_and_marks_truncation(self) -> None:
        issue = app.normalize_issue(raw_issue(body="x" * (app.MAX_REMOTE_PROMPT_BYTES + 1000)))
        prompt = app.build_prompt(issue, app.branch_for(issue))
        self.assertIn("Remote evidence truncated", prompt)
        self.assertLess(len(prompt.encode("utf-8")), app.MAX_REMOTE_PROMPT_BYTES + 5000)

    def test_command_runner_explicitly_disables_shell(self) -> None:
        completed = mock.Mock(returncode=0, stdout="ok", stderr="")
        with mock.patch.object(app.subprocess, "run", return_value=completed) as run:
            result = app.CommandRunner().run(["gh", "issue", "list"], cwd=Path("/tmp"))
        self.assertEqual(result.stdout, "ok")
        self.assertIs(run.call_args.kwargs["shell"], False)
        self.assertEqual(run.call_args.args[0], ["gh", "issue", "list"])

    def test_repository_remote_is_fixed_to_dotfiles(self) -> None:
        runner = mock.Mock()
        runner.run.return_value = app.CommandResult(
            0, "git@github.com:sethkvam/dotfiles.git\n", ""
        )
        app.validate_repository_remote(runner, Path("/repo"))
        self.assertEqual(
            runner.run.call_args.args[0],
            ["git", "remote", "get-url", "origin"],
        )
        runner.run.return_value = app.CommandResult(
            0, "git@github.com:someone/other.git\n", ""
        )
        with self.assertRaisesRegex(app.WorkbenchError, "origin must be"):
            app.validate_repository_remote(runner, Path("/repo"))


class DispatcherTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="issue-workbench-dispatch-")
        self.root = Path(self.temp.name)
        self.repo_root = self.root / "repo"
        (self.repo_root / ".git").mkdir(parents=True)
        self.repository = app.Repository(self.root / "state")
        self.adapter = FakeAdapter()
        self.sync = self.repository.sync(self.adapter)
        self.runner = FakeRunner()
        self.dispatcher = app.Dispatcher(self.repository, self.adapter, self.runner, self.repo_root)

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_successful_handoff_creates_private_packet_without_launching_codex(self) -> None:
        result = self.dispatcher.handoff(7, self.sync["id"])
        self.assertEqual(result["status"], "awaiting_operator")
        self.assertTrue(Path(result["worktree_path"]).is_dir())
        packet = Path(result["prompt_path"])
        self.assertEqual(stat.S_IMODE(packet.stat().st_mode), 0o600)
        self.assertIn("$lead-dev-orchestrator", packet.read_text())
        commands = [call[0] for call in self.runner.calls]
        self.assertEqual(commands[0][0:3], ("git", "fetch", "--quiet"))
        self.assertEqual(commands[1][0:3], ("git", "for-each-ref", "--format=%(refname)"))
        self.assertEqual(commands[1][-1], "refs/heads/codex/issue-7-*")
        self.assertEqual(commands[2][-1], "refs/heads/codex/issue-7-*")
        self.assertEqual(commands[3][0:3], ("git", "worktree", "add"))
        self.assertTrue(all(command[0] == "git" for command in commands))
        self.assertFalse(any(command[0] == "codex" for command in commands))
        self.assertTrue(all(call[2] is None for call in self.runner.calls))

    def test_stale_or_failed_latest_snapshot_is_rejected_before_commands(self) -> None:
        with self.assertRaisesRegex(app.WorkbenchError, "stale"):
            self.dispatcher.handoff(7, self.sync["id"] + 1)
        self.adapter.error = RuntimeError("offline")
        with self.assertRaises(RuntimeError):
            self.repository.sync(self.adapter)
        self.adapter.error = None
        with self.assertRaisesRegex(app.WorkbenchError, "stale"):
            self.dispatcher.handoff(7, self.sync["id"])
        self.assertEqual(self.runner.calls, [])

    def test_fresh_preflight_rejects_changed_label_or_existing_pr(self) -> None:
        self.adapter.issues = [raw_issue(labels=("ready-for-human",))]
        with self.assertRaisesRegex(app.WorkbenchError, "fresh preflight"):
            self.dispatcher.handoff(7, self.sync["id"])
        self.assertEqual(self.runner.calls, [])
        self.repository.sync(self.adapter)
        self.adapter.issues = [raw_issue(labels=("ready-for-agent",))]
        # Resync a valid snapshot to make cached state eligible again.
        valid_sync = self.repository.sync(self.adapter)
        self.adapter.prs = [raw_pr()]
        with self.assertRaisesRegex(app.WorkbenchError, "linked open PR"):
            self.dispatcher.handoff(7, valid_sync["id"])

    def test_preexisting_local_and_remote_branches_are_rejected(self) -> None:
        self.runner.local_refs = "refs/heads/codex/issue-7-old-title\n"
        with self.assertRaisesRegex(app.WorkbenchError, "local branch"):
            self.dispatcher.handoff(7, self.sync["id"])
        # The rejected attempt is terminal but its deterministic idempotency key blocks retry.
        status = self.repository.issue(7)["dispatch"]["status"]
        self.assertEqual(status, "rejected")
        with self.assertRaisesRegex(app.WorkbenchError, "sync before retrying"):
            self.dispatcher.handoff(7, self.sync["id"])
        fresh_sync = self.repository.sync(self.adapter)
        self.runner.local_refs = ""
        self.runner.remote_result = 0
        with self.assertRaisesRegex(app.WorkbenchError, "remote branch"):
            self.dispatcher.handoff(7, fresh_sync["id"])
        self.assertEqual(
            self.runner.calls[-1][0][-1],
            "refs/heads/codex/issue-7-*",
        )
        newest_sync = self.repository.sync(self.adapter)
        self.runner.remote_result = 2
        result = self.dispatcher.handoff(7, newest_sync["id"])
        self.assertEqual(result["status"], "awaiting_operator")

    def test_nonterminal_run_and_database_lock_reject_duplicates(self) -> None:
        issue = self.repository.issue(7)
        run_id = self.repository.insert_dispatch(7, app.branch_for(issue), self.sync["id"])
        with self.assertRaisesRegex(app.WorkbenchError, "nonterminal"):
            self.repository.insert_dispatch(7, app.branch_for(issue), self.sync["id"])
        with self.repository.connect() as connection:
            self.assertEqual(connection.execute("SELECT dispatch_run_id FROM dispatch_locks").fetchone()[0], run_id)

    def test_failure_after_worktree_creation_is_recoverable_and_preserved(self) -> None:
        original = self.repository.finish_handoff

        def fail_finish(*args: object, **kwargs: object) -> None:
            raise RuntimeError("simulated ledger failure")

        self.repository.finish_handoff = fail_finish  # type: ignore[method-assign]
        with self.assertRaisesRegex(RuntimeError, "ledger failure"):
            self.dispatcher.handoff(7, self.sync["id"])
        self.repository.finish_handoff = original  # type: ignore[method-assign]
        dispatch = self.repository.issue(7)["dispatch"]
        self.assertEqual(dispatch["status"], "needs_recovery")
        worktree_calls = [call for call in self.runner.calls if call[0][:3] == ("git", "worktree", "add")]
        self.assertTrue(Path(worktree_calls[0][0][-2]).is_dir())

    def test_sync_marks_only_qualifying_draft_pr_as_observed(self) -> None:
        handoff = self.dispatcher.handoff(7, self.sync["id"])
        branch = handoff["branch_name"]
        self.adapter.prs = [raw_pr(branch=branch, body="Closes #7", draft=True)]
        self.repository.sync(self.adapter)
        updated = self.repository.dispatch(handoff["id"])
        self.assertEqual(updated["status"], "draft_pr_observed")
        self.assertEqual(updated["pr_url"], "https://github.com/sethkvam/dotfiles/pull/22")

    def test_sync_accepts_full_same_repository_closing_url(self) -> None:
        handoff = self.dispatcher.handoff(7, self.sync["id"])
        self.adapter.prs = [raw_pr(
            branch=handoff["branch_name"],
            body="Closes https://github.com/sethkvam/dotfiles/issues/7",
            draft=True,
        )]
        self.repository.sync(self.adapter)
        self.assertEqual(
            self.repository.dispatch(handoff["id"])["status"],
            "draft_pr_observed",
        )


class HttpApplicationTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="issue-workbench-http-")
        self.root = Path(self.temp.name)
        self.repo_root = self.root / "repo"
        (self.repo_root / ".git").mkdir(parents=True)
        self.repository = app.Repository(self.root / "state")
        self.adapter = FakeAdapter()
        self.sync = self.repository.sync(self.adapter)
        self.runner = FakeRunner()
        self.dispatcher = app.Dispatcher(self.repository, self.adapter, self.runner, self.repo_root)
        self.static = MODULE_PATH.parent / "static"

    def tearDown(self) -> None:
        self.temp.cleanup()

    def application(self, enabled: bool = False) -> app.WorkbenchApplication:
        return app.WorkbenchApplication(
            self.repository, self.adapter, self.dispatcher,
            dispatch_enabled=enabled, static_dir=self.static, csrf_token="known-csrf-token",
        )

    def test_ui_api_and_security_headers(self) -> None:
        with running_server(self.application()) as base:
            with urllib.request.urlopen(base + "/", timeout=3) as response:
                html = response.read().decode()
                self.assertIn("Dotfiles Issue Workbench", html)
                self.assertIn("default-src 'none'", response.headers["Content-Security-Policy"])
                self.assertEqual(response.headers["X-Content-Type-Options"], "nosniff")
                self.assertEqual(response.headers["Referrer-Policy"], "no-referrer")
            status, detail, headers = get_json(base + "/api/issues/7")
            self.assertEqual(status, 200)
            self.assertEqual(detail["body_markdown"], raw_issue()["body"])
            self.assertIn("frame-ancestors 'none'", headers["Content-Security-Policy"])

    def test_unknown_and_traversal_paths_are_not_served(self) -> None:
        with running_server(self.application()) as base:
            for path in ("/missing", "/static/../app.py", "/api/issues/0", "/api/../../etc/passwd"):
                with self.subTest(path=path):
                    try:
                        urllib.request.urlopen(base + path, timeout=3)
                    except urllib.error.HTTPError as exc:
                        try:
                            self.assertEqual(exc.code, 404)
                        finally:
                            exc.close()
                    else:
                        self.fail(f"unexpected success for {path}")

    def test_forged_host_header_is_rejected_on_read_and_write_routes(self) -> None:
        with running_server(self.application()) as base:
            for path, method, data in (("/api/state", "GET", None), ("/api/sync", "POST", b"{}")):
                request = urllib.request.Request(
                    base + path,
                    data=data,
                    method=method,
                    headers={"Host": "evil.example", "X-CSRF-Token": "known-csrf-token", "Content-Type": "application/json"},
                )
                with self.subTest(path=path):
                    with self.assertRaises(urllib.error.HTTPError) as raised:
                        urllib.request.urlopen(request, timeout=3)
                    try:
                        self.assertEqual(raised.exception.code, 421)
                    finally:
                        raised.exception.close()

    def test_csrf_and_same_origin_are_required_for_sync(self) -> None:
        with running_server(self.application()) as base:
            status, payload, _ = post_json(base + "/api/sync", {}, token=None)
            self.assertEqual(status, 403)
            self.assertIn("CSRF", payload["error"])
            status, payload, _ = post_json(
                base + "/api/sync", {}, token="known-csrf-token", origin="https://evil.example"
            )
            self.assertEqual(status, 403)
            self.assertIn("cross-origin", payload["error"])
            status, payload, _ = post_json(base + "/api/sync", {}, token="known-csrf-token")
            self.assertEqual(status, 200)
            self.assertEqual(payload["status"], "success")

    def test_dispatch_disabled_by_default(self) -> None:
        with running_server(self.application()) as base:
            status, payload, _ = post_json(
                base + "/api/dispatches",
                {"issue_number": 7, "confirmed": True, "expected_sync_run_id": self.sync["id"], "confirmation": "DISPATCH #7"},
                token="known-csrf-token",
            )
            self.assertEqual(status, 403)
            self.assertIn("disabled", payload["error"])
            self.assertEqual(self.runner.calls, [])

    def test_dispatch_input_validation_and_accepted_status(self) -> None:
        with running_server(self.application(True)) as base:
            base_payload = {"issue_number": 7, "confirmed": True, "expected_sync_run_id": self.sync["id"], "confirmation": "DISPATCH #7"}
            for change, expected in (
                ({"issue_number": "7"}, "positive integer"),
                ({"confirmed": False}, "explicit confirmation"),
                ({"confirmation": "yes"}, "typed dispatch"),
                ({"command": "rm -rf /"}, "unsupported fields"),
            ):
                payload = {**base_payload, **change}
                status, body, _ = post_json(base + "/api/dispatches", payload, token="known-csrf-token")
                self.assertEqual(status, 400)
                self.assertIn(expected, body["error"])
            status, body, _ = post_json(base + "/api/dispatches", base_payload, token="known-csrf-token")
            self.assertEqual(status, 202)
            self.assertEqual(body["status"], "awaiting_operator")
            poll_status, polled, _ = get_json(base + f"/api/dispatches/{body['id']}")
            self.assertEqual(poll_status, 200)
            self.assertEqual(polled["status"], "awaiting_operator")

    def test_loopback_default_and_random_csrf(self) -> None:
        args = app.parser().parse_args([])
        self.assertEqual(args.host, "127.0.0.1")
        first = self.application()
        second = app.WorkbenchApplication(
            self.repository, self.adapter, self.dispatcher,
            dispatch_enabled=False, static_dir=self.static,
        )
        third = app.WorkbenchApplication(
            self.repository, self.adapter, self.dispatcher,
            dispatch_enabled=False, static_dir=self.static,
        )
        self.assertNotEqual(second.csrf_token, third.csrf_token)
        self.assertGreaterEqual(len(second.csrf_token), 32)
        self.assertEqual(first.csrf_token, "known-csrf-token")

    def test_http_logger_does_not_reference_request_paths(self) -> None:
        source = inspect.getsource(app.WorkbenchHandler.log_message)
        self.assertNotIn("self.path", source)

    def test_fixture_mode_forces_dispatch_off(self) -> None:
        self.assertFalse(app.dispatch_is_enabled(True, self.root / "fixture.json"))
        self.assertFalse(app.dispatch_is_enabled(False, None))
        self.assertTrue(app.dispatch_is_enabled(True, None))


if __name__ == "__main__":
    unittest.main(verbosity=2)
