# Local GitHub Issue Workbench: Web + Disposable SQLite Read Model

Archived on 2026-10-03. See the [archive index](../../README.md) for scope
and historical command paths.

Historical GitHub workbench proposal. Its repository tracking defaults were
retired on 2026-10-02. The design below is reference material for explicitly
requested workbench use; it does not configure current agent workflows.

## Decision

Build a **localhost-only** web workbench for reviewing `sethkvam/dotfiles`
issues, previewing their bodies and comments, opening their GitHub URLs, and
explicitly dispatching one ready issue into the repository's
`$lead-dev-orchestrator` workflow. GitHub Issues and pull requests remain the
source of truth. SQLite is a disposable, rebuildable local read model and
execution ledger; it is never the sole home of an issue edit or a PR link.

This option is appropriate when a maintainer wants a faster, visual issue
review surface but wants to retain the existing `gh`-backed GitHub workflow and
avoid a hosted service, webhook receiver, or new credential store.

## Scope and authority

- Bind only to `127.0.0.1` (or `::1`), not `0.0.0.0`; no remote access,
  authentication server, or background network listener is in scope.
- The workbench has two explicit operations: **Sync from GitHub** (read) and
  **Dispatch issue** (write-capable execution). Rendering and local filtering
  do not mutate GitHub.
- The five valid triage labels are `needs-triage`, `needs-info`,
  `ready-for-agent`, `ready-for-human`, and `wontfix`. Treat an issue with no
  canonical label, or more than one canonical label, as a sync warning rather
  than inferring a state.
- The initial live queue is expected to contain exactly one open
  `ready-for-agent` issue: `#7`. That is an operating assumption to re-check at
  dispatch time, not data baked into the application.
- GitHub remains authoritative for issue bodies, comments, labels, open/closed
  state, and PR linkage. SQLite's `issue_url` and `pr_url` are cached copies
  that can be discarded and rebuilt.

## Components and boundaries

| Component | Responsibility | Authority and persistence |
| --- | --- | --- |
| Browser UI | Review queue/detail, preview Markdown, open GitHub links, request sync or dispatch | Reads the local HTTP API; never receives a GitHub token |
| Local workbench service | Serves UI/API, validates commands, owns single-process dispatch lock | Binds loopback only; owns a disposable SQLite file |
| GitHub adapter | Runs allowlisted `gh issue`/`gh pr` read queries and opens browser links | Uses existing `gh`/connector credentials in its subprocess environment; does not persist them |
| SQLite read model | Caches issue, comment, label, PR-link, sync, and execution-ledger data | Rebuildable local state; exclude database, WAL, SHM, and backups from Git |
| Dispatcher | Creates/uses an isolated Codex worktree, invokes the exact orchestrator prompt, then records observed result | May create branch/PR only after explicit UI confirmation; GitHub remains authoritative |

```mermaid
flowchart TD
    ui_localhost["Browser on localhost"] -->|read and explicit commands| service_localhost["Loopback workbench service"]
    service_localhost -->|rebuild cache and record runs| sqlite_local_state["Disposable SQLite read model"]
    service_localhost -->|allowlisted gh reads| github_issues["GitHub Issues and open PRs"]
    service_localhost -->|one confirmed dispatch| codex_isolated_worktree["Isolated Codex worktree"]
    codex_isolated_worktree -->|draft PR with Closes issue| github_issues
    %% source[ui_localhost]: docs/agents/issue-workbench-web-sqlite.md
    %% source[github_issues]: STOWED/agents/.local/share/issue-workbench-web/app.py
    %% source[codex_isolated_worktree]: STOWED/agents/.agents/skills/lead-dev-orchestrator/SKILL.md
```

The service is deliberately a thin adapter, not a second issue tracker. A
failed or deleted database must not change GitHub state or prevent a full
resynchronization.

## Local schema / read model

Use SQLite with foreign keys enabled and WAL only as an optional local runtime
optimization. Schema migrations are convenience-only: deleting the database
and running a full sync is the supported recovery path. Store timestamps as
UTC ISO-8601 text and GitHub numbers as integers.

| Table | Minimum columns | Purpose |
| --- | --- | --- |
| `sync_runs` | `id`, `started_at`, `finished_at`, `status`, `error_text`, `github_cursor` | Makes freshness and failed syncs visible; cursor is an optimization, not authority |
| `issues` | `number` PK, `title`, `body_markdown`, `state`, `issue_url`, `author_login`, `created_at`, `updated_at`, `synced_at`, `canonical_label`, `label_warning` | Current open and recently closed issue read model |
| `issue_labels` | `issue_number`, `label`, PK (`issue_number`, `label`) | Exact labels from GitHub, including non-triage labels |
| `issue_comments` | `github_comment_id` PK, `issue_number`, `author_login`, `body_markdown`, `created_at`, `updated_at`, `comment_url` | Reviewable comment history and direct links |
| `pull_requests` | `number` PK, `url`, `state`, `is_draft`, `head_ref`, `base_ref`, `title`, `body_markdown`, `updated_at`, `synced_at` | Cached PR state needed to prevent duplicate dispatch |
| `issue_pr_links` | `issue_number`, `pr_number`, `link_kind`, `observed_at`, PK (`issue_number`, `pr_number`) | Observed linkage from PR body/timeline/query; `link_kind` records `closes`, `references`, or `unknown` |
| `dispatch_runs` | `id` UUID PK, `issue_number`, `requested_at`, `started_at`, `finished_at`, `status`, `branch_name`, `worktree_path`, `pr_number`, `pr_url`, `error_text`, `attempt_key` UNIQUE | Local execution ledger and idempotency record; not a substitute for GitHub PR lookup |
| `dispatch_locks` | `lock_name` PK, `dispatch_run_id`, `acquired_at` | Enforces one local dispatch while the service is alive; the stale-lock recovery rule is explicit |

`body_markdown` and comment bodies are untrusted content. Render them with a
Markdown renderer that disables raw HTML by default and sanitizes links. The
UI may display a link target but must require the browser's normal user action
to navigate; it must not execute issue-provided shell snippets.

## Synchronization and data flow

1. A user presses **Sync**, or an optional foreground-only refresh runs while
   the page is open. There is no required daemon, scheduler, webhook, or
   automatic sync in the first release.
2. The service runs the repository-prescribed `gh issue list`/`gh issue view
   --comments` reads and an open-PR query in the repository clone. It requests
   issue number, title, body, labels, comments, state, timestamps, and URLs;
   it requests open PR number, state, draft state, body, head branch, and URL.
3. In one SQLite transaction, it upserts fetched records, replaces each
   fetched issue's labels/comments, recomputes the canonical-label warning,
   refreshes observed issue-to-open-PR links, and marks `sync_runs` successful.
   On an adapter failure, roll back that transaction and retain the last known
   successful cache with a visible stale/error banner.
4. The UI reads only SQLite/API data and shows `synced_at`, last sync status,
   and an explicit **Open on GitHub** link for every issue, comment, and PR.

Full sync is the required correctness path. Incremental cursors or
`updatedAt` filters may be added after equivalence tests prove they cannot miss
label, comment, closure, or PR-link changes.

## UI views

```text
+--------------------------------------------------------------------------------+
| Dotfiles Issue Workbench   Last synced: 14:03 UTC [Sync] [Open GitHub issues] |
+----------------------------+---------------------------------------------------+
| Queue / filters            | Issue #7: title                   [Open issue]   |
| [All] [Ready] [Warnings]   | labels: ready-for-agent  state: open             |
|                            | ------------------------------------------------- |
| #7  ready-for-agent        | Rendered issue body / Markdown preview            |
|     title, updated time    |                                                   |
|                            | Comments (3) [Open comment]                       |
| Sync warning / stale flag  | - author, time, rendered comment body             |
|                            |                                                   |
|                            | Linked PR: none / #123 draft [Open PR]            |
|                            | Implementation: not dispatched / running / failed |
|                            | [Dispatch one ready issue...]                     |
+----------------------------+---------------------------------------------------+
```

The queue defaults to open issues, sorted `ready-for-agent` first and then
most recently updated. It supports label/state/text filters and highlights:

- missing/multiple canonical labels, stale cache, and failed synchronization;
- a linked **open** PR, which disables dispatch and presents its PR URL;
- a prior local dispatch attempt, including branch, worktree path, status, and
  error; and
- an implementation preview section containing title, body, comments, labels,
  exact branch name, and the immutable launch prompt before confirmation.

The UI must not offer GitHub label edits, comments, close/reopen, merge, or PR
approval in the initial release. Those actions remain in GitHub/`gh` and are
intentionally outside this read-review workbench.

## Issue and PR lifecycle

`Sync` establishes a reviewable snapshot. A candidate is dispatchable only if,
at **both** preview and execution time, it is open, has exactly the
`ready-for-agent` canonical state, and has no observed open linked PR.

On confirmed dispatch, the service takes the single-process lock, runs a fresh
candidate/PR re-check, and selects **at most one** qualifying issue for that
run. The requested issue must be that qualifying issue; never silently fall
back to a different ready issue. It creates an isolated Codex worktree and
derives a collision-safe slug from the issue title:

```text
branch = codex/issue-<number>-<slug>
```

The dispatcher launches the lead workflow in that worktree. The orchestrator
owns bounded delegation, integration, review of contributed diffs, validation,
commit, push, and creating a **draft** PR whose body includes `Closes #<number>`.
It must not merge the PR automatically. After the child run returns, the
service refreshes the issue and open PRs, records the observed PR URL/number,
and presents the outcome. GitHub will close the issue only when the PR is
merged; that final lifecycle transition is outside the workbench.

## Dispatch API boundary and exact launch prompt

Expose only a local, same-origin endpoint such as `POST /api/dispatches` with:

```json
{"issue_number": 7, "confirmed": true, "expected_sync_run_id": 42}
```

The server rejects missing confirmation, stale/nonexistent snapshot IDs,
non-ready issues, issue label warnings, an existing open linked PR, a held
lock, or a non-terminal dispatch for the same issue. It returns `202 Accepted`
with `dispatch_run_id`; `GET /api/dispatches/<id>` is read-only status polling.
The browser cannot submit an arbitrary shell command, branch name, worktree
path, or prompt text.

After server-side revalidation, launch Codex from the isolated worktree with
this exact interactive prompt shape (substitute `N`, title, body, comments,
and the derived slug; preserve the `$lead-dev-orchestrator` invocation):

```text
$lead-dev-orchestrator

Implement GitHub issue #N for sethkvam/dotfiles in this isolated Codex worktree.

Issue title: <title>
Issue URL: <issue-url>
Labels: ready-for-agent
Issue body:
<verbatim issue body>

Comments (oldest first):
<author, timestamp, verbatim comment body for each comment>

Dispatch invariant:
- Work only on issue #N; do not select another issue.
- Use branch codex/issue-N-<slug>.
- Delegate bounded independent implementation through this $lead-dev-orchestrator workflow.
- Inspect repository guidance, preserve unrelated work, implement, and validate.
- Commit and push the branch, then open a draft PR whose body includes `Closes #N`.
- Never merge automatically. Report the PR URL, validation evidence, and any blocker.
```

The UI shows this generated prompt before dispatch so the maintainer can review
the precise issue evidence and authority granted. **Manual/unverified:** the
mechanism used to launch an interactive Codex task from the local service
(desktop deep link, user-approved terminal command, or another supported local
bridge) must be selected and smoke-tested during implementation. It must pass
the fixed prompt as data, not interpolate issue content into a shell command.

## Duplicate, idempotency, and concurrency guard

Defense in depth is required because the SQLite cache may be stale:

1. **SQLite transaction and lock:** acquire a unique `dispatch_lock` row (or a
   process lock) and insert `dispatch_runs.attempt_key` before creating a
   worktree. Return the existing non-terminal run for a repeated request.
2. **Fresh GitHub check:** while holding the lock, re-fetch issue #N and query
   open PRs. Reject if state/label changed or an open PR is linked. Match
   linkage using a structured closing-reference query where available; otherwise
   record the conservative observed PR-body/timeline match and require human
   review for ambiguous references.
3. **Deterministic branch/worktree:** branch name is deterministic. If it
   already exists, inspect whether it belongs to the same issue/run and resume
   only after a fresh no-open-PR check; otherwise stop and show a collision.
4. **Postcondition:** after orchestration, query GitHub again. A PR counts as
   success only when it is an open draft PR for the expected branch and its body
   includes `Closes #N`. Otherwise record `needs_recovery`, never retry
   automatically, and retain links/log pointers for the maintainer.

SQLite locks protect one local service instance only. They do not prevent a
human or another machine from opening a PR, which is why the fresh GitHub check
and postcondition are mandatory.

## Failure and recovery

| Failure | User-visible result | Safe recovery |
| --- | --- | --- |
| `gh` unavailable/auth expired/network error | Sync fails; cached data is marked stale; dispatch is disabled | Restore `gh` access, run full sync; no local issue state is authoritative |
| SQLite corrupt/schema mismatch | Service reports rebuild required | Stop service, archive/remove only the disposable local DB, recreate schema, full sync |
| App exits after worktree creation | Run remains `interrupted` with branch/worktree path | Re-check GitHub, inspect the isolated worktree, then manually resume or abandon; never delete automatically |
| Orchestrator fails validation/commit/push/PR creation | `failed`/`needs_recovery` ledger entry with concise error and log path | Human inspects worktree and commits, fixes, or removes it under normal Git safeguards; run a fresh GitHub check before retrying |
| PR exists but has wrong branch/body/draft state | Explicit postcondition failure; dispatch stays non-success | Maintain or correct the PR manually; do not create a second PR automatically |
| Issue changes after preview | Dispatch rejected at revalidation | Sync, review new body/comments/labels, and confirm again |

No automatic cleanup should delete a worktree, branch, local database, or PR.
The rollback boundary is conservative: a maintainer can discard a **disposable
SQLite cache**, while Git branches/worktrees/PRs require explicit inspection and
normal recoverable GitHub/Git actions.

## Security and privacy boundary

- Store the SQLite database under a user-private local state directory with
  restrictive permissions; Git-ignore `*.sqlite*`, logs containing issue
  content, and runtime configuration. The database can contain private issue
  text and comments.
- Do not place tokens, cookies, OAuth refresh data, connector secrets, or `gh`
  configuration in SQLite, API payloads, browser storage, logs, or the prompt.
  The adapter inherits configured `gh`/GitHub connector credentials only in its
  subprocess environment.
- Use an allowlist of fixed `gh` argument templates; pass issue numbers as
  validated integers and prompt content as process arguments/stdin data. Never
  use `sh -c`, issue-provided URLs, titles, bodies, comments, or labels as
  executable shell syntax.
- Loopback binding reduces exposure but is not authentication. Keep it local,
  require a per-process random same-origin CSRF token for write endpoints, set
  a restrictive Content Security Policy, and avoid third-party scripts/assets.
- Opening GitHub URLs is a user click/navigation. The service does not fetch
  arbitrary URLs embedded in issue Markdown.

## Incremental rollout

1. **Read-only prototype:** local issue list/detail, Markdown preview, comments,
   labels, issue/PR links, full-sync button, and stale/error display. Test only
   against `gh` reads; no worktree or dispatch endpoint.
2. **Rebuildability and review:** add schema creation, full-refresh transaction,
   label warnings, cached open-PR linkage, database ignore/permissions, and a
   documented delete-and-resync recovery drill.
3. **Preview-only dispatch:** generate and display the exact prompt, candidate
   rules, derived branch, and postcondition checklist; keep the confirm button
   disabled or a no-op until reviewed.
4. **One-issue controlled dispatch:** add lock, fresh GitHub revalidation,
   isolated-worktree creation, user-approved interactive launch bridge, and
   status ledger. Manually smoke-test with issue #7 only after re-checking it
   is still the sole ready candidate.
5. **Operational hardening:** exercise duplicate clicks, stale data, launch
   interruption, pre-existing branch, and pre-existing PR recovery. Add focused
   tests for schema rebuild, link guards, prompt construction, and every reject
   response before routine use.

Steps 1–3 are locally testable. Steps 4–5 include GitHub, credentials, Codex
desktop/terminal launch behavior, and a real PR; they remain manual/unverified
until run in the authorized environment.

## Strengths, tradeoffs, and selection criteria

**Strengths:** one visual review surface, full issue body/comment context,
direct GitHub escape hatches, explicit write intent, no hosted service, and a
rebuildable local cache that cannot silently become the system of record.

**Tradeoffs:** it adds a local service, cache freshness/repair concerns, and an
interactive-launch integration that needs real-environment validation. It is
not a multi-user queue, a webhook automation system, or a replacement for
GitHub's collaboration history.

Choose this option when the maintainer frequently reviews issues locally and
wants safer dispatch preview without automating triage or merges. Prefer plain
`gh` when volume is low and visual context offers little benefit. Prefer a
hosted/shared tracker integration only when multiple people need simultaneous,
remote coordination; that is intentionally out of scope here.
