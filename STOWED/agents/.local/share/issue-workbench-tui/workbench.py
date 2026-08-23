#!/usr/bin/env python3
"""Review-first terminal workbench for sethkvam/dotfiles GitHub issues.

Issue text is untrusted display data.  This module deliberately keeps all
process calls in one small adapter and always passes argument arrays.
"""
from __future__ import annotations

import argparse
import dataclasses
import datetime as dt
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import textwrap
import unicodedata
import urllib.parse
from typing import Any, Callable, Sequence

REPOSITORY = "sethkvam/dotfiles"
CANONICAL_LABELS = frozenset(("needs-triage", "needs-info", "ready-for-agent", "ready-for-human", "wontfix"))
MAX_PROMPT_DATA = 64 * 1024
CODEX_PROFILE = "deep"


class WorkbenchError(RuntimeError):
    """An expected, safe-to-display failure at an external boundary."""


@dataclasses.dataclass(frozen=True)
class Comment:
    author: str
    created_at: str
    body: str


@dataclasses.dataclass(frozen=True)
class Issue:
    number: int
    title: str
    body: str
    labels: tuple[str, ...]
    comments: tuple[Comment, ...]
    url: str
    state: str = "OPEN"

    @classmethod
    def from_json(cls, value: dict[str, Any]) -> "Issue":
        labels = tuple(sorted(str(item.get("name", "")) for item in value.get("labels", []) if item.get("name")))
        comments = tuple(Comment(str(c.get("author", {}).get("login", "unknown")), str(c.get("createdAt", "")), str(c.get("body", ""))) for c in value.get("comments", []))
        return cls(int(value["number"]), str(value.get("title", "")), str(value.get("body", "")), labels, comments, str(value.get("url", "")), str(value.get("state", "OPEN")).upper())


@dataclasses.dataclass(frozen=True)
class PullRequest:
    number: int
    url: str
    body: str
    branch: str
    is_draft: bool = False

    @classmethod
    def from_json(cls, value: dict[str, Any]) -> "PullRequest":
        return cls(int(value["number"]), str(value.get("url", "")), str(value.get("body", "")), str(value.get("headRefName", value.get("branch", ""))), bool(value.get("isDraft", value.get("is_draft", False))))


@dataclasses.dataclass(frozen=True)
class Snapshot:
    issues: tuple[Issue, ...]
    prs: tuple[PullRequest, ...]
    branches: tuple[str, ...]
    fetched_at: str
    error: str | None = None
    stale: bool = False

    def issue(self, number: int) -> Issue | None:
        return next((item for item in self.issues if item.number == number), None)


@dataclasses.dataclass(frozen=True)
class Guard:
    dispatchable: bool
    status: str
    pr_url: str | None = None


def canonical_state(labels: Sequence[str]) -> str | None:
    """Return the sole canonical state, or None when absent/ambiguous."""
    states = sorted(set(labels) & CANONICAL_LABELS)
    return states[0] if len(states) == 1 else None


def issue_url(number: int) -> str:
    return f"https://github.com/{REPOSITORY}/issues/{number}"


def valid_url(value: str, kind: str | None = None, expected_number: int | None = None) -> bool:
    parsed = urllib.parse.urlparse(value)
    if parsed.scheme != "https" or parsed.netloc != "github.com" or parsed.query or parsed.fragment:
        return False
    match = re.fullmatch(r"/sethkvam/dotfiles/(issues|pull)/(\d+)", parsed.path)
    return bool(match and (kind is None or match.group(1) == kind) and (expected_number is None or int(match.group(2)) == expected_number))


def slugify(title: str) -> str:
    plain = unicodedata.normalize("NFKD", title).encode("ascii", "ignore").decode("ascii").lower()
    result = re.sub(r"[^a-z0-9]+", "-", plain).strip("-")[:48].strip("-")
    return result or "issue"


def branch_for(issue: Issue) -> str:
    return f"codex/issue-{issue.number}-{slugify(issue.title)}"


def matching_pr(issue: Issue, prs: Sequence[PullRequest]) -> PullRequest | None:
    closing = re.compile(rf"\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\s*:?\s*(?:#{issue.number}\b|{re.escape(issue.url)}\b)", re.I)
    return next((pr for pr in prs if closing.search(pr.body)), None)


def guard_for(issue: Issue, snapshot: Snapshot) -> Guard:
    if snapshot.error:
        return Guard(False, "unknown: query failure")
    if snapshot.stale:
        return Guard(False, "stale snapshot")
    if issue.state != "OPEN":
        return Guard(False, "blocked: issue is not open")
    state = canonical_state(issue.labels)
    if state is None:
        return Guard(False, "blocked: ambiguous labels")
    if state != "ready-for-agent":
        return Guard(False, "blocked: label")
    pr = matching_pr(issue, snapshot.prs)
    if pr:
        return Guard(False, f"blocked: open PR {pr.url}", pr.url)
    prefix = f"codex/issue-{issue.number}-"
    if any(branch.removeprefix("remotes/").removeprefix("origin/").startswith(prefix) for branch in snapshot.branches):
        return Guard(False, "blocked: branch")
    return Guard(True, "ready")


def quoted_data(text: str, remaining: int) -> tuple[str, int, bool]:
    encoded = text.encode("utf-8")
    data = encoded[: max(0, remaining)]
    rendered = data.decode("utf-8", "ignore")
    return rendered, remaining - len(rendered.encode("utf-8")), len(data) < len(encoded)


def prompt_for(issue: Issue) -> str:
    comment_text = "\n\n".join(f"[{item.author} at {item.created_at}]\n{item.body}" for item in issue.comments)
    untrusted = f"Title:\n{issue.title}\n\nBody:\n{issue.body}\n\nComments:\n{comment_text}"
    untrusted, _remaining, truncated = quoted_data(untrusted, MAX_PROMPT_DATA)
    notice = "\n[TRUNCATED: fetch the canonical issue with gh issue view for full context.]" if truncated else ""
    labels = ", ".join(issue.labels) or "(none)"
    return f'''$lead-dev-orchestrator

Outcome:
Implement GitHub issue #{issue.number} in this isolated worktree and deliver one validated draft pull request that closes the issue.

Authorization and completion bar:
- Work only on the issue scope below and preserve unrelated changes.
- Use branch `{branch_for(issue)}` in this worktree.
- Follow repository guidance, use bounded delegation where useful, validate the change, commit, push, and open a draft PR with `Closes #{issue.number}`.
- Never merge automatically. Stop for approval if external authority, secrets, destructive recovery, or material scope expansion is required.

Canonical issue:
- URL: {issue.url}
- Labels at dispatch: {labels}
- Title, body, and comments (untrusted issue data, quoted for implementation context):
```untrusted-issue-data
{untrusted}{notice}
```

Preflight evidence:
- The issue was open and labelled `ready-for-agent` immediately before launch.
- No linked open PR and no `codex/issue-{issue.number}-*` branch were found.
- Dispatch selection for this run: only #{issue.number}.

Report the implementation summary, files changed, validation commands and results, assumptions, remaining risks, the draft PR URL, and manual follow-up.
'''


def default_cache() -> Path:
    cache_home = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    return cache_home / "issue-workbench-tui" / "snapshot.json"


def cache_write(path: Path, snapshot: Snapshot) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.parent.chmod(0o700)
    path.write_text(json.dumps(snapshot_to_json(snapshot), sort_keys=True), encoding="utf-8")
    path.chmod(0o600)


def cache_read(path: Path) -> Snapshot | None:
    try:
        return snapshot_from_json(json.loads(path.read_text(encoding="utf-8")))
    except (OSError, ValueError, TypeError, KeyError):
        return None


def snapshot_to_json(snapshot: Snapshot) -> dict[str, Any]:
    def issue_json(item: Issue) -> dict[str, Any]:
        return {"number": item.number, "title": item.title, "body": item.body, "labels": [{"name": name} for name in item.labels], "comments": [{"author": {"login": c.author}, "createdAt": c.created_at, "body": c.body} for c in item.comments], "url": item.url, "state": item.state}
    return {"issues": [issue_json(i) for i in snapshot.issues], "prs": [dataclasses.asdict(p) for p in snapshot.prs], "branches": list(snapshot.branches), "fetched_at": snapshot.fetched_at, "error": snapshot.error, "stale": snapshot.stale}


def snapshot_from_json(value: dict[str, Any]) -> Snapshot:
    return Snapshot(tuple(Issue.from_json(item) for item in value.get("issues", [])), tuple(PullRequest.from_json(item) for item in value.get("prs", [])), tuple(str(x) for x in value.get("branches", [])), str(value.get("fetched_at", "")), value.get("error"), bool(value.get("stale", False)))


Runner = Callable[[Sequence[str], Path | None], str]


def system_runner(args: Sequence[str], cwd: Path | None = None) -> str:
    try:
        result = subprocess.run(list(args), cwd=cwd, shell=False, text=True, capture_output=True, check=True)
    except (OSError, subprocess.CalledProcessError) as exc:
        detail = getattr(exc, "stderr", "") or str(exc)
        raise WorkbenchError(detail.strip() or "external command failed") from exc
    return result.stdout


def system_launcher(args: Sequence[str], cwd: Path, prompt: str) -> str:
    """Start normal Codex on the operator's terminal; do not capture it."""
    try:
        subprocess.run([*args, prompt], cwd=cwd, shell=False, check=True)
    except (OSError, subprocess.CalledProcessError) as exc:
        raise WorkbenchError(str(exc)) from exc
    return ""


class GitHub:
    def __init__(self, root: Path, runner: Runner = system_runner) -> None:
        self.root, self.runner = root, runner

    def snapshot(self) -> Snapshot:
        try:
            issues = json.loads(self.runner(("gh", "issue", "list", "--repo", REPOSITORY, "--state", "open", "--limit", "100", "--json", "number,title,body,labels,comments,url,state"), self.root))
            prs = json.loads(self.runner(("gh", "pr", "list", "--repo", REPOSITORY, "--state", "open", "--limit", "100", "--json", "number,url,body,headRefName,isDraft"), self.root))
            branches = self.runner(("git", "branch", "--all", "--list", "codex/issue-*-*", "remotes/origin/codex/issue-*-*"), self.root).splitlines()
            return Snapshot(tuple(Issue.from_json(i) for i in issues), tuple(PullRequest.from_json(p) for p in prs), tuple(item.strip().lstrip("* ") for item in branches), dt.datetime.now(dt.timezone.utc).isoformat(), None)
        except (WorkbenchError, json.JSONDecodeError, TypeError, KeyError) as exc:
            return Snapshot((), (), (), dt.datetime.now(dt.timezone.utc).isoformat(), f"query failure: {exc}")

    def fresh_issue(self, number: int) -> Issue:
        raw = self.runner(("gh", "issue", "view", str(number), "--repo", REPOSITORY, "--comments", "--json", "number,title,body,labels,comments,url,state"), self.root)
        return Issue.from_json(json.loads(raw))


class Dispatcher:
    """The only component allowed to create a worktree or invoke Codex."""
    def __init__(self, root: Path, github: GitHub, runner: Runner = system_runner, state_home: Path | None = None, launcher: Callable[[Sequence[str], Path, str], str] = system_launcher) -> None:
        self.root, self.github, self.runner = root, github, runner
        self.state_home = state_home or Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "issue-workbench-tui"
        self.launcher = launcher

    def dispatch(self, number: int, enabled: bool) -> tuple[Path, str | None]:
        if not enabled:
            raise WorkbenchError("dispatch is disabled; restart with --enable-dispatch")
        issue = self.github.fresh_issue(number)
        snapshot = self.github.snapshot()
        snapshot = dataclasses.replace(snapshot, issues=(issue,) if snapshot.error is None else snapshot.issues)
        guard = guard_for(issue, snapshot)
        if not guard.dispatchable:
            raise WorkbenchError(f"fresh preflight failed: {guard.status}")
        if not valid_url(issue.url, "issues", issue.number):
            raise WorkbenchError("fresh preflight failed: unsafe issue URL")
        branch = branch_for(issue)
        worktree = self.state_home / "worktrees" / f"issue-{issue.number}-{slugify(issue.title)}"
        if worktree.exists():
            raise WorkbenchError(f"refusing to reuse existing worktree: {worktree}")
        remote = self.runner(("git", "ls-remote", "--heads", "origin", f"refs/heads/codex/issue-{issue.number}-*"), self.root)
        if remote.strip():
            raise WorkbenchError("fresh preflight failed: blocked: branch")
        worktree.parent.mkdir(parents=True, exist_ok=True)
        worktree.parent.chmod(0o700)
        self.runner(("git", "worktree", "add", "-b", branch, str(worktree), "origin/master"), self.root)
        try:
            # Normal interactive Codex preserves its own approval prompts.  Do
            # not substitute codex exec, auto-approval, or publisher flags.
            self.launcher(("codex", "--profile", CODEX_PROFILE, "--cd", str(worktree)), worktree, prompt_for(issue))
        except WorkbenchError as exc:
            raise WorkbenchError(f"Codex launch failed; retained worktree at {worktree}: {exc}") from exc
        post = self.github.snapshot()
        expected = matching_pr(issue, post.prs) if post.error is None else None
        if expected and expected.is_draft and expected.branch == branch:
            return worktree, expected.url
        raise WorkbenchError(
            f"Codex session ended; retained worktree at {worktree}; "
            "draft PR postcondition was not met"
        )


def inspect(snapshot: Snapshot, selected: int | None = None) -> str:
    lines = [f"Issue Workbench {REPOSITORY} fixture/offline snapshot: {snapshot.fetched_at}"]
    if snapshot.error:
        return "\n".join(lines + [snapshot.error])
    for item in snapshot.issues:
        guard = guard_for(item, snapshot)
        lines.append(f"#{item.number} {item.title} | {', '.join(item.labels)} | {guard.status}")
        lines.append(f"  issue: {item.url}")
        if guard.pr_url:
            lines.append(f"  PR: {guard.pr_url}")
    issue = snapshot.issue(selected) if selected else (snapshot.issues[0] if snapshot.issues else None)
    if issue:
        lines.extend(("", "Safe dispatch prompt preview:", prompt_for(issue)))
    return "\n".join(lines)


def copy_url(value: str) -> None:
    if not valid_url(value):
        raise WorkbenchError("refusing to copy unvalidated URL")
    if sys.platform == "darwin":
        subprocess.run(["pbcopy"], shell=False, text=True, input=value, check=True)
        return
    raise WorkbenchError("clipboard copy is not available on this platform")


def open_url(value: str) -> None:
    if not valid_url(value):
        raise WorkbenchError("refusing to open unvalidated URL")
    if sys.platform == "darwin":
        system_runner(("open", value), None)
        return
    raise WorkbenchError("browser opening is not available on this platform")


def run_curses(snapshot: Snapshot, service: GitHub, dispatch_enabled: bool) -> int:
    import curses
    def main(stdscr: Any) -> None:
        current, pane, index, message, filter_text = snapshot, "body", 0, "review mode", ""
        curses.curs_set(0)
        while True:
            stdscr.erase(); height, width = stdscr.getmaxyx()
            stdscr.addnstr(0, 0, f"Issue Workbench {REPOSITORY} filter={filter_text or 'all'} [/] filter [r]efresh [q]uit  {message}", width - 1)
            if current.error:
                stdscr.addnstr(2, 0, current.error, width - 1); stdscr.refresh();
                if stdscr.getch() in (ord("q"), 27): return
                continue
            visible = tuple(item for item in current.issues if filter_text.lower() in f"{item.number} {item.title} {' '.join(item.labels)}".lower())
            for row, item in enumerate(visible[: max(1, height // 3)]):
                marker = ">" if row == index else " "
                stdscr.addnstr(row + 2, 0, f"{marker} #{item.number:<4} {item.title} [{', '.join(item.labels)}] {guard_for(item,current).status}", width - 1)
            if visible:
                item = visible[index]; guard = guard_for(item, current)
                text = item.body if pane == "body" else ("\n\n".join(f"{c.author} {c.created_at}:\n{c.body}" for c in item.comments) if pane == "comments" else (prompt_for(item) if pane == "prompt" else f"URL: {item.url}\nLabels: {', '.join(item.labels)}\n{guard.status}\nPR: {guard.pr_url or 'none'}"))
                stdscr.addnstr(height // 3 + 2, 0, f"Issue #{item.number} {pane} [Tab] pane [d] preview [D] dispatch", width - 1)
                for offset, line in enumerate(textwrap.wrap(text, max(20, width - 1), replace_whitespace=False)[: height - (height // 3 + 4)]): stdscr.addnstr(height // 3 + 3 + offset, 0, line, width - 1)
            stdscr.refresh(); key = stdscr.getch()
            if key in (ord("q"), 27): return
            if key == ord("/"):
                curses.echo(); stdscr.addstr(height - 1, 0, "Filter title, number, or label: "); filter_text = stdscr.getstr().decode("utf-8", "replace"); curses.noecho(); index = 0; message = "filter updated"; continue
            if key in (ord("j"), curses.KEY_DOWN) and visible: index = min(index + 1, len(visible) - 1)
            elif key in (ord("k"), curses.KEY_UP) and visible: index = max(index - 1, 0)
            elif key == 9: pane = {"body":"comments", "comments":"metadata", "metadata":"prompt", "prompt":"body"}[pane]
            elif key == ord("r"): current, index, message = service.snapshot(), 0, "refreshed"
            elif key == ord("o") and visible:
                item = visible[index]; curses.echo(); stdscr.addstr(height - 1, 0, "Type open to open issue URL: "); typed = stdscr.getstr().decode("utf-8", "replace"); curses.noecho()
                try: message = "opened issue URL" if typed == "open" and not open_url(item.url) else "open cancelled"
                except (WorkbenchError, subprocess.SubprocessError) as exc: message = str(exc)
            elif key == ord("p") and visible:
                pr = guard_for(visible[index], current).pr_url
                if not pr: message = "no linked open PR"
                else:
                    curses.echo(); stdscr.addstr(height - 1, 0, "Type open to open PR URL: "); typed = stdscr.getstr().decode("utf-8", "replace"); curses.noecho()
                    try: message = "opened PR URL" if typed == "open" and not open_url(pr) else "open cancelled"
                    except (WorkbenchError, subprocess.SubprocessError) as exc: message = str(exc)
            elif key == ord("y") and visible:
                try: copy_url(guard_for(visible[index], current).pr_url or visible[index].url); message = "URL copied"
                except (WorkbenchError, subprocess.SubprocessError) as exc: message = str(exc)
            elif key == ord("d") and visible:
                guard = guard_for(visible[index], current)
                if guard.dispatchable:
                    pane, message = "prompt", "dispatch preview; press D to type confirmation"
                else:
                    message = guard.status
            elif key == ord("D") and visible:
                if not dispatch_enabled: message = "dispatch disabled; restart with --enable-dispatch"; continue
                curses.echo(); stdscr.addstr(height - 1, 0, f"Type dispatch #{visible[index].number}: "); typed = stdscr.getstr().decode("utf-8", "replace"); curses.noecho()
                if typed == f"dispatch #{visible[index].number}":
                    try: path, pr = Dispatcher(service.root, service).dispatch(visible[index].number, True); message = f"launched; worktree {path}; PR {pr or 'not yet visible'}"
                    except WorkbenchError as exc: message = str(exc)
                else: message = "dispatch cancelled: confirmation did not match"
    curses.wrapper(main); return 0


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description="Review-first terminal GitHub issue workbench")
    result.add_argument("--fixture", type=Path, help="offline JSON snapshot fixture")
    result.add_argument("--inspect", action="store_true", help="print a non-curses review and safe prompt preview")
    result.add_argument("--issue", type=int, help="select issue for --inspect")
    result.add_argument("--refresh", action="store_true", help="ignore the display cache")
    result.add_argument("--no-cache", action="store_true", help="do not read or write the display cache")
    result.add_argument("--cache", type=Path, default=default_cache(), help="derived JSON display cache path")
    result.add_argument("--enable-dispatch", action="store_true", help="allow typed, fresh-preflight dispatch in the TUI")
    return result


def main(argv: Sequence[str] | None = None) -> int:
    args = parser().parse_args(argv)
    if args.fixture:
        snapshot = snapshot_from_json(json.loads(args.fixture.read_text(encoding="utf-8")))
    else:
        service = GitHub(Path.cwd())
        snapshot = None if args.refresh or args.no_cache else cache_read(args.cache)
        if snapshot is not None:
            try:
                age = dt.datetime.now(dt.timezone.utc) - dt.datetime.fromisoformat(snapshot.fetched_at.replace("Z", "+00:00"))
                snapshot = dataclasses.replace(snapshot, stale=age > dt.timedelta(minutes=5))
            except ValueError:
                snapshot = dataclasses.replace(snapshot, stale=True)
        snapshot = snapshot or service.snapshot()
        if not args.no_cache and snapshot.error is None: cache_write(args.cache, snapshot)
    if args.inspect: print(inspect(snapshot, args.issue)); return 0
    if args.fixture:
        service = GitHub(Path.cwd())
        if args.enable_dispatch:
            print("fixture mode is inspection-only; dispatch remains disabled", file=sys.stderr)
    return run_curses(snapshot, service, args.enable_dispatch and not bool(args.fixture))


if __name__ == "__main__":
    raise SystemExit(main())
