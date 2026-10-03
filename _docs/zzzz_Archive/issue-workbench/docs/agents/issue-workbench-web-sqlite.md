# Local GitHub Issue Workbench: Web + Disposable SQLite

Archived on 2026-10-03. See the [archive index](../../README.md) for scope
and historical command paths.

This guide documents an optional GitHub review tool. It applies when the user
explicitly chooses the tool; it does not select a repository issue tracker or
establish agent capture rules.

## Outcome and authority

`issue-workbench-web` is a localhost-only review surface for
`sethkvam/dotfiles` GitHub issues and open pull requests. It caches issue
bodies, comments, labels, and conservative PR links in a disposable private
SQLite database. GitHub remains authoritative; the database is never the sole
home of an issue edit, label, comment, branch, or PR.

The workbench supports two explicit operations:

- **Sync from GitHub** runs allowlisted `gh` reads and transactionally rebuilds
  the cache. A failed full sync retains the last successful snapshot and makes
  the failure/stale state visible.
- **Create operator handoff** revalidates one ready issue, checks GitHub and all
  matching local/remote issue branches, creates a deterministic isolated Git
  worktree, and writes a private prompt packet. It does not launch Codex,
  commit, push, open a PR, or merge.

The five canonical triage labels are `needs-triage`, `needs-info`,
`ready-for-agent`, `ready-for-human`, and `wontfix`. Missing or multiple
canonical labels are warnings. The application never infers a canonical state.

## Install and run

The launcher resolves the adjacent tracked module before the Stowed home path,
so it works from a checkout without an active Stow link:

```bash
STOWED/agents/.local/bin/issue-workbench-web --repo-root "$PWD"
```

After Stow installation, run:

```bash
issue-workbench-web --repo-root "$HOME/.dotfiles"
```

The default listener is exactly `127.0.0.1:8765`. The service validates the
HTTP `Host` header against its actual loopback address and port. It refuses an
origin remote other than `sethkvam/dotfiles`.

Dispatch/handoff creation is disabled by default. Enable it only for an
operator-reviewed session:

```bash
issue-workbench-web --repo-root "$HOME/.dotfiles" --enable-dispatch
```

`--fixture FILE` uses local JSON instead of `gh` for UI development and smoke
tests. Fixture mode always forces dispatch off, even if `--enable-dispatch` is
also present.

Stop the foreground service with `Ctrl-C`.

## State and privacy

The default state root follows XDG:

```text
${XDG_STATE_HOME:-$HOME/.local/state}/issue-workbench-web/
├── state.sqlite3
├── handoffs/<dispatch-uuid>.prompt.txt
└── worktrees/issue-<number>-<slug>/
```

Use `--state-dir PATH` to select another root. The state root and child
directories are forced to mode `0700`; the database and prompt packets are
forced to `0600`. SQLite uses its default rollback journal, so WAL/SHM files
are not a normal runtime requirement. No credentials, `gh` configuration,
cookies, or tokens are stored. Expected external-command errors are generic,
and common secret assignments are redacted before a sync error reaches the
ledger.

Private issue bodies and comments are cached. Treat the entire state directory
as private. The service does not emit request paths or issue content to its
default HTTP log.

## Read model and sync

The schema contains `sync_runs`, `issues`, `issue_labels`, `issue_comments`,
`pull_requests`, `issue_pr_links`, `dispatch_runs`, and `dispatch_locks`, with
foreign keys enabled. `dispatch_runs` is a local recovery ledger; GitHub PRs
remain authoritative.

A full sync performs fixed-array, `shell=False` reads equivalent to:

```text
gh issue list --repo sethkvam/dotfiles --state all --limit 1000 --json number
gh issue view N --repo sethkvam/dotfiles --comments --json <fixed fields>
gh pr list --repo sethkvam/dotfiles --state open --limit 1000 --json <fixed fields>
```

Issue, comment, and PR URLs must match the fixed GitHub repository and expected
number. Numeric comment IDs are derived from a validated
`#issuecomment-<number>` URL, with numeric `databaseId` accepted as a fallback.

PR linkage is deliberately conservative: explicit same-repository closing
keywords, full issue URLs, or `codex/issue-<number>-*` branch names. A plain
`#N` mention alone does not establish a link. Any observed open link blocks a
handoff. Later Sync marks `awaiting_operator` as `draft_pr_observed` only when
an open draft PR uses the expected branch and contains an explicit `Closes #N`
equivalent.

## UI and API boundary

The UI defaults to open issues and provides open/closed/all-state selection,
All, Ready, Warnings, and bounded text filters; issue body and comment review;
exact labels; freshness/error banners; direct validated issue, comment, and PR
links; prompt preview; and handoff status. Remote Markdown is shown as escaped
plain text. The JavaScript creates issue-derived DOM content with `textContent`;
no remote HTML, external assets, or remote Markdown links are rendered.

Read endpoints are:

- `GET /api/config`
- `GET /api/state?view=all|ready|warnings&issue_state=open|closed|all&q=...`
- `GET /api/issues/N`
- `GET /api/issues/N/dispatch-preview`
- `GET /api/dispatches/<uuid>`

Write endpoints are:

- `POST /api/sync` with `{}`
- `POST /api/dispatches` with a positive integer `issue_number`, boolean
  `confirmed: true`, exact `confirmation: "DISPATCH #N"`, and positive integer
  `expected_sync_run_id`

Every POST requires the random per-process `X-CSRF-Token` returned to the
same-origin UI. Requests with a foreign `Origin`, forged `Host`, oversized
body, unexpected field, stale sync ID, or invalid type receive a bounded 4xx
response. Handoff creation returns `202 Accepted`; polling exposes bounded
status and recovery paths, never command output or arbitrary logs.

Every response sets a restrictive Content Security Policy, no-sniff,
no-referrer, deny-frame, same-origin opener, permissions, and no-store headers.
Only `/`, the two fixed static assets, and allowlisted API routes are served.

## Operator handoff: stop/go runbook

Start with `--enable-dispatch`, press **Sync**, and review the issue and complete
prompt preview.

Stop if any of these is true:

- the latest Sync failed or the displayed sync ID changed;
- the issue is not open with exactly `ready-for-agent` as its canonical label;
- any open PR is conservatively linked;
- any local or remote `codex/issue-N-*` branch already exists;
- the issue evidence or derived branch is unexpected;
- another handoff is `preflighting` or `awaiting_operator` for the issue.

Go only after typing `DISPATCH #N` and checking the explicit confirmation. The
server then repeats live issue/PR reads while holding process and SQLite locks,
fetches current `origin/master`, repeats broad issue-branch collision checks,
and runs only this fixed local mutation:

```text
git worktree add -b codex/issue-N-<safe-slug> <private-derived-path> origin/master
```

Remote title, labels, body, authors, timestamps, and comments are fenced as
**untrusted issue evidence** in the prompt packet. Combined remote evidence is
capped at 64 KiB with an explicit truncation marker and canonical GitHub URL
for manual re-read. It is never shell syntax.

For an accepted handoff:

1. Open a normal interactive Codex task in the displayed `worktree_path`.
2. Review and paste the mode-`0600` packet from `prompt_path`.
3. Keep normal approval prompts visible. The packet invokes
   `$lead-dev-orchestrator`, scopes work to issue `#N`, requests validation,
   commit, push, and a **draft** PR containing `Closes #N`, and forbids merge.
4. Inspect the draft PR on GitHub. Never merge from the workbench.
5. Press **Sync**. A qualifying draft becomes `draft_pr_observed`; anything
   else remains a visible recovery state.

This operator step is intentionally interactive. There is no `codex exec`,
auto-approval, autonomous GitHub write, or merge path in the service.

## Failure and recovery

### Sync/auth/network failure

The prior successful snapshot remains intact but is marked stale by the newest
failed sync record. Restore normal `gh` access and run Sync. Dispatch remains
blocked until the newest run succeeds.

### Corrupt or incompatible disposable state

Stop the service. Preserve worktrees and handoff packets if any work was
started, then remove or archive only `state.sqlite3` and restart. Press Sync to
rebuild from GitHub. Removing the DB does not remove Git branches, worktrees,
or PRs; the broad branch/path guards still stop accidental duplication.

### Rejected attempt and retry

An attempt key is unique per issue, derived branch, and reviewed sync snapshot.
A terminal rejection cannot be retried against the same snapshot. Resolve the
cause, run a new Sync, review the changed snapshot, and confirm again. A
nonterminal attempt always blocks another attempt for that issue.

### Exit or failure after worktree creation

The worktree and branch are never automatically deleted. The ledger records
`needs_recovery` when it can. Inspect the displayed/deterministic worktree and
GitHub before manually resuming or abandoning it. A stale database lock is a
stop condition: verify no other service is running, archive/remove the
disposable DB, restart, Sync, and inspect the preserved branch/worktree.

### Operator task fails or PR postcondition is wrong

Keep the worktree. Correct or finish the existing branch/PR manually after a
fresh GitHub review. Do not create a second PR automatically. The workbench
does not offer cleanup, close, label edit, comment, approval, publish, or merge
actions.

## Validation

Run from the repository root:

```bash
python3 -B _scripts/test-issue-workbench-web.py
PYTHONPYCACHEPREFIX=/tmp/issue-workbench-pycache \
  python3 -m py_compile \
  STOWED/agents/.local/share/issue-workbench-web/app.py \
  _scripts/test-issue-workbench-web.py
python3 -B _scripts/test-x-bookmarks.py
bash _scripts/test-bash-guard.sh
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
git diff --check
```

The focused suite uses real temporary SQLite databases, a fake command runner,
and a temporary real loopback HTTP server. It performs no live GitHub, Git,
Codex, or network mutation. In a managed sandbox that blocks loopback bind,
the HTTP cases report explicit skips; rerun the same command in the authorized
host context to execute all cases.

## Verification boundary

Implemented and automatically verified locally: schema/rebuild/rollback,
permissions, label warnings, conservative PR linkage, fixed subprocess arrays,
branch collision rules, prompt fencing/cap, locks/idempotency, stale and live
preflight rejects, handoff/recovery/reconciliation, CSRF/origin/Host checks,
headers, route allowlist, fixture read/sync, and dispatch-disabled behavior.

Still live-unverified: reading the maintainer's real private GitHub issues,
creating a real issue worktree through the browser, starting the normal
interactive Codex task, publishing a branch/draft PR, and observing that draft
on the next live Sync. Those require an explicit operator-controlled smoke
test; no such write was performed during implementation.
