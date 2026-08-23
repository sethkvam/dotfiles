#!/usr/bin/env python3
"""Offline contract tests for the review-first issue workbench."""
from __future__ import annotations

import importlib.util
import json
import dataclasses
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / "STOWED/agents/.local/share/issue-workbench-tui/workbench.py"
spec = importlib.util.spec_from_file_location("issue_workbench_tui", MODULE)
if spec is None or spec.loader is None: raise RuntimeError("cannot load workbench")
wb = importlib.util.module_from_spec(spec); sys.modules[spec.name] = wb; spec.loader.exec_module(wb)


def issue(number: int = 7, labels: tuple[str, ...] = ("ready-for-agent",), title: str = "Caf\u00e9: safer things") -> wb.Issue:
    return wb.Issue(number, title, "body $(never-run)", labels, (wb.Comment("person", "2026-08-12T00:00:00Z", "comment"),), wb.issue_url(number))


def snapshot(item: wb.Issue, *, prs: tuple[wb.PullRequest, ...] = (), branches: tuple[str, ...] = (), error: str | None = None) -> wb.Snapshot:
    return wb.Snapshot((item,), prs, branches, "2026-08-12T00:00:00Z", error)


class WorkbenchTest(unittest.TestCase):
    def test_canonical_label_requires_exactly_one(self) -> None:
        self.assertEqual(wb.canonical_state(("area", "ready-for-agent")), "ready-for-agent")
        self.assertIsNone(wb.canonical_state(("ready-for-agent", "needs-info")))
        self.assertIsNone(wb.canonical_state(("area",)))

    def test_url_validation_is_strict(self) -> None:
        self.assertTrue(wb.valid_url(wb.issue_url(7), "issues", 7))
        self.assertFalse(wb.valid_url(wb.issue_url(8), "issues", 7))
        for value in ("http://github.com/sethkvam/dotfiles/issues/7", "https://github.com/sethkvam/other/issues/7", "https://github.com/sethkvam/dotfiles/issues/7?x=1", "https://github.com/sethkvam/dotfiles/issues/7/evil"):
            self.assertFalse(wb.valid_url(value))

    def test_slug_branch_and_prompt_are_deterministic(self) -> None:
        item = issue(title="Caf\u00e9: Ship / Test!!!")
        self.assertEqual(wb.slugify(item.title), "cafe-ship-test")
        self.assertEqual(wb.branch_for(item), "codex/issue-7-cafe-ship-test")
        prompt = wb.prompt_for(item)
        self.assertIn("$lead-dev-orchestrator", prompt)
        self.assertIn("Closes #7", prompt)
        self.assertIn("Never merge automatically", prompt)
        self.assertIn("untrusted-issue-data", prompt)
        self.assertIn("$(never-run)", prompt)

    def test_prompt_caps_untrusted_data(self) -> None:
        item = wb.Issue(7, "x", "a" * (wb.MAX_PROMPT_DATA + 100), (), (), wb.issue_url(7))
        prompt = wb.prompt_for(item)
        self.assertLess(len(prompt.encode()), wb.MAX_PROMPT_DATA + 3000)
        self.assertIn("[TRUNCATED:", prompt)
        comments = wb.Issue(7, "x", "", (), (wb.Comment("a", "now", "b" * (wb.MAX_PROMPT_DATA + 100)),), wb.issue_url(7))
        self.assertIn("[TRUNCATED:", wb.prompt_for(comments))

    def test_guards_cover_query_pr_and_branch(self) -> None:
        item = issue()
        self.assertTrue(wb.guard_for(item, snapshot(item)).dispatchable)
        self.assertEqual(wb.guard_for(item, snapshot(item, error="bad auth")).status, "unknown: query failure")
        self.assertEqual(wb.guard_for(item, wb.Snapshot((item,), (), (), "now", None, True)).status, "stale snapshot")
        pr = wb.PullRequest(12, "https://github.com/sethkvam/dotfiles/pull/12", "Fixes #7", "feature")
        self.assertIn("open PR", wb.guard_for(item, snapshot(item, prs=(pr,))).status)
        canonical = wb.PullRequest(13, "https://github.com/sethkvam/dotfiles/pull/13", f"Closes {item.url}", "feature")
        self.assertEqual(wb.matching_pr(item, (canonical,)), canonical)
        self.assertEqual(wb.guard_for(item, snapshot(item, branches=("origin/codex/issue-7-old",))).status, "blocked: branch")
        self.assertEqual(wb.guard_for(item, snapshot(item, branches=("remotes/origin/codex/issue-7-old",))).status, "blocked: branch")
        self.assertEqual(wb.guard_for(issue(labels=("needs-info",)), snapshot(issue(labels=("needs-info",)))).status, "blocked: label")

    def test_cache_is_disposable_derived_json(self) -> None:
        item = issue()
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "state" / "snapshot.json"
            wb.cache_write(path, snapshot(item))
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            self.assertEqual(path.parent.stat().st_mode & 0o777, 0o700)
            self.assertEqual(wb.cache_read(path).issue(7), item)
            path.write_text("not json", encoding="utf-8")
            self.assertIsNone(wb.cache_read(path))

    def test_snapshot_round_trip_preserves_cached_pr_fields(self) -> None:
        pr = wb.PullRequest(12, "https://github.com/sethkvam/dotfiles/pull/12", "Fixes #7", "codex/issue-7-cafe-safer-things", True)
        restored = wb.snapshot_from_json(wb.snapshot_to_json(snapshot(issue(), prs=(pr,))))
        self.assertEqual(restored.prs, (pr,))
        self.assertTrue(wb.PullRequest.from_json({"number": 13, "branch": "old-cache", "is_draft": True}).is_draft)

    def test_snapshot_query_uses_argument_arrays_and_failure_is_safe(self) -> None:
        calls: list[tuple[str, ...]] = []
        def runner(args, cwd):
            calls.append(tuple(args))
            if args[:3] == ("gh", "issue", "list"): return json.dumps([wb.snapshot_to_json(snapshot(issue()))["issues"][0]])
            if args[:3] == ("gh", "pr", "list"): return "[]"
            return ""
        result = wb.GitHub(ROOT, runner).snapshot()
        self.assertIsNone(result.error); self.assertEqual(result.issue(7).title, issue().title)
        self.assertTrue(all(isinstance(call, tuple) for call in calls))
        self.assertIn("--json", calls[0])
        self.assertIn("isDraft", calls[1][-1])
        for call in calls[:2]:
            self.assertEqual(call[call.index("--repo") + 1], wb.REPOSITORY)

    def test_dispatch_is_disabled_before_any_side_effect(self) -> None:
        calls = []
        dispatcher = wb.Dispatcher(ROOT, wb.GitHub(ROOT, lambda args, cwd: "{}"), lambda args, cwd: calls.append(args) or "", Path(tempfile.gettempdir()) / "no-dispatch")
        with self.assertRaisesRegex(wb.WorkbenchError, "disabled"):
            dispatcher.dispatch(7, False)
        self.assertEqual(calls, [])

    def test_fresh_preflight_failure_never_creates_worktree(self) -> None:
        item = issue(labels=("needs-info",))
        def runner(args, cwd):
            if args[:3] == ("gh", "issue", "view"): return json.dumps(wb.snapshot_to_json(snapshot(item))["issues"][0])
            if args[:3] == ("gh", "issue", "list"): return json.dumps(wb.snapshot_to_json(snapshot(item))["issues"])
            if args[:3] == ("gh", "pr", "list"): return "[]"
            return ""
        calls = []
        with self.assertRaisesRegex(wb.WorkbenchError, "blocked: label"):
            wb.Dispatcher(ROOT, wb.GitHub(ROOT, runner), lambda args, cwd: calls.append(args) or "", Path(tempfile.gettempdir()) / "preflight-failure").dispatch(7, True)
        self.assertEqual(calls, [])

    def test_mocked_dispatch_creates_one_worktree_and_checks_postcondition(self) -> None:
        item = issue(); calls = []; launches = []; pr_queries = 0
        payload = wb.snapshot_to_json(snapshot(item)); issue_json = payload["issues"][0]
        expected_pr = wb.PullRequest(12, "https://github.com/sethkvam/dotfiles/pull/12", "Fixes #7", wb.branch_for(item), True)
        def runner(args, cwd):
            nonlocal pr_queries
            calls.append((tuple(args), cwd))
            if args[:3] == ("gh", "issue", "view"): return json.dumps(issue_json)
            if args[:3] == ("gh", "issue", "list"): return json.dumps([issue_json])
            if args[:3] == ("gh", "pr", "list"):
                pr_queries += 1
                return "[]" if pr_queries == 1 else json.dumps([dataclasses.asdict(expected_pr)])
            if args[:3] == ("git", "branch", "--all"): return ""
            if args[:3] == ("git", "ls-remote", "--heads"): return ""
            if args[:3] == ("git", "worktree", "add"): return ""
            raise AssertionError(args)
        with tempfile.TemporaryDirectory() as directory:
            state = Path(directory) / "state"
            path, pr = wb.Dispatcher(ROOT, wb.GitHub(ROOT, runner), runner, state, lambda args, cwd, prompt: launches.append((tuple(args), cwd, prompt)) or "").dispatch(7, True)
            self.assertEqual((state / "worktrees").stat().st_mode & 0o777, 0o700)
        self.assertEqual(pr, expected_pr.url); self.assertIn("issue-7-cafe-safer-things", str(path))
        self.assertIn(("git", "ls-remote", "--heads", "origin", "refs/heads/codex/issue-7-*"), [args for args, _ in calls])
        for args, _cwd in calls:
            if args[0] == "gh":
                self.assertEqual(args[args.index("--repo") + 1], wb.REPOSITORY)
        command, launch_cwd, prompt = launches[0]
        self.assertEqual(command[:5], ("codex", "--profile", "deep", "--cd", str(path)))
        self.assertEqual(launch_cwd, path)
        self.assertNotIn("exec", command)
        self.assertNotIn("--approve-for-me", command)
        self.assertNotIn("--dangerously-bypass-approvals-and-sandbox", command)
        self.assertNotIn("push", command)
        self.assertNotIn("pr", command)
        self.assertIn("$lead-dev-orchestrator", prompt)

    def test_postcondition_rejects_wrong_or_non_draft_pr(self) -> None:
        item = issue()
        for post_pr in (
            wb.PullRequest(12, "https://github.com/sethkvam/dotfiles/pull/12", "Fixes #7", "wrong-branch", True),
            wb.PullRequest(12, "https://github.com/sethkvam/dotfiles/pull/12", "Fixes #7", wb.branch_for(item), False),
        ):
            raw = wb.snapshot_to_json(snapshot(item))["issues"][0]; pr_queries = 0
            def runner(args, cwd):
                nonlocal pr_queries
                if args[:3] == ("gh", "issue", "view"): return json.dumps(raw)
                if args[:3] == ("gh", "issue", "list"): return json.dumps([raw])
                if args[:3] == ("gh", "pr", "list"):
                    pr_queries += 1
                    return "[]" if pr_queries == 1 else json.dumps([dataclasses.asdict(post_pr)])
                if args[:3] == ("git", "branch", "--all") or args[:3] == ("git", "ls-remote", "--heads") or args[:3] == ("git", "worktree", "add"): return ""
                raise AssertionError(args)
            with tempfile.TemporaryDirectory() as directory:
                with self.assertRaisesRegex(wb.WorkbenchError, "retained worktree.*postcondition"):
                    wb.Dispatcher(ROOT, wb.GitHub(ROOT, runner), runner, Path(directory), lambda *args: "").dispatch(7, True)

    def test_fresh_remote_branch_blocks_before_worktree(self) -> None:
        item = issue(); calls = []
        raw = wb.snapshot_to_json(snapshot(item))["issues"][0]
        def runner(args, cwd):
            calls.append(tuple(args))
            if args[:3] == ("gh", "issue", "view"): return json.dumps(raw)
            if args[:3] == ("gh", "issue", "list"): return json.dumps([raw])
            if args[:3] == ("gh", "pr", "list"): return "[]"
            if args[:3] == ("git", "branch", "--all"): return ""
            if args[:3] == ("git", "ls-remote", "--heads"): return "abc\trefs/heads/codex/issue-7-old\n"
            raise AssertionError(args)
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(wb.WorkbenchError, "blocked: branch"):
                wb.Dispatcher(ROOT, wb.GitHub(ROOT, runner), runner, Path(directory), lambda *args: self.fail("must not launch")).dispatch(7, True)
        self.assertFalse(any(call[:3] == ("git", "worktree", "add") for call in calls))

    def test_production_launcher_is_separate_and_inherits_terminal(self) -> None:
        with mock.patch.object(wb.subprocess, "run") as run:
            wb.system_launcher(("codex", "--profile", "deep", "--cd", "/tmp/worktree"), ROOT, "prompt")
        args, kwargs = run.call_args
        self.assertEqual(args[0], ["codex", "--profile", "deep", "--cd", "/tmp/worktree", "prompt"])
        self.assertFalse(kwargs["shell"])
        self.assertNotIn("capture_output", kwargs)
        self.assertNotIn("input", kwargs)

    def test_inspect_is_offline_and_includes_urls_and_prompt(self) -> None:
        result = wb.inspect(snapshot(issue()), 7)
        self.assertIn(wb.issue_url(7), result); self.assertIn("Safe dispatch prompt preview", result)

    def test_fixture_mode_never_enables_dispatch(self) -> None:
        fixture = ROOT / "STOWED/agents/.local/share/issue-workbench-tui/fixture.json"
        with mock.patch.object(wb, "run_curses", return_value=0) as run:
            self.assertEqual(wb.main(("--fixture", str(fixture), "--enable-dispatch")), 0)
        self.assertFalse(run.call_args.args[2])


if __name__ == "__main__": unittest.main()
