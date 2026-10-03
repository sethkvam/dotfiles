# GitHub-native issue workbench

Archived on 2026-10-03. See the [archive index](../../README.md) for scope
and historical command paths.

Historical GitHub workbench proposal. Its repository tracking defaults were
retired on 2026-10-02. The design below is reference material for explicitly
requested workbench use; it does not configure current agent workflows.

## Decision and scope

Use GitHub Issues as the system of record, with a GitHub Project as a thin
review surface. A Codex Scheduled task selects **at most one** eligible issue
and launches a lead-owned implementation run that produces a draft PR. There
is no application database, webhook service, or parallel queue worker.

This is an implementation design, not a claim that a Project or Scheduled task
has been created. The reported current snapshot is one open candidate, `#7`,
labelled `ready-for-agent`; every run must query GitHub again.

The five repository triage labels stay the only issue-state labels:
`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, and
`wontfix`. `Running` and `Review` below are views, not extra labels.

## Components and ownership

| Component | Owns | Implementation notes |
| --- | --- | --- |
| GitHub Issue | specification, discussion, triage label, dispatch audit trail | Canonical body and URL; comments carry run markers and outcomes. |
| GitHub Pull Request | proposed change and review decision | A draft PR body contains `Closes #N`; GitHub links it in the issue Development section. |
| GitHub Project (manual) | compact review views and optional execution indicator | It mirrors links; it is not a second source of truth. |
| Codex Scheduled task | one-at-a-time selection and launch | It uses `gh` against `sethkvam/dotfiles`; it hosts no state or inbound endpoint. |
| Isolated Codex worktree | one implementation checkout | Never use a developer's active or dirty checkout. |
| `$lead-dev-orchestrator` | plan, bounded delegation, validation, draft-PR delivery | The lead owns contracts, reviews delegated work, and never auto-merges. |

```mermaid
flowchart TD
    github_issues["GitHub Issues\nbody, comments, triage label"]
    github_project["GitHub Project\nmanual review views"]
    codex_schedule["Codex Scheduled task\none eligible issue"]
    isolated_worktree["Isolated Codex worktree\ncodex/issue-N-slug"]
    orchestrator["$lead-dev-orchestrator\nplan, delegate, validate"]
    github_pr["Draft GitHub PR\nCloses #N"]

    github_issues -->|"preview/open"| github_project
    github_issues -->|"query and claim"| codex_schedule
    codex_schedule -->|"create after guard"| isolated_worktree
    isolated_worktree -->|"launch"| orchestrator
    orchestrator -->|"commit, push, draft"| github_pr
    github_pr -->|"native Development link"| github_issues
    github_pr -->|"PR URL"| github_project

    %% source[github_issues]: STOWED/agents/.local/share/issue-workbench-tui/workbench.py
    %% source[orchestrator]: STOWED/agents/.agents/skills/lead-dev-orchestrator/SKILL.md
    %% source[github_pr]: STOWED/agents/.local/share/issue-workbench-tui/workbench.py
```

## Operator workbench

After an owner approves Project creation, manually create these views. A title
is the native, clickable issue URL. Selecting an item opens its details pane;
opening the title exposes the full body, labels, comments/timeline, and
Development links. The Project must not try to duplicate discussion in custom
fields.

| View | Filter / grouping | Show first | Review action |
| --- | --- | --- | --- |
| Inbox | open; `needs-triage` | title, labels, updated time, assignee | Select for body preview; open title for comments. |
| Triage | open; `needs-info` or `needs-triage` | title, labels, body preview, updated time | Resolve information or move to a canonical label. |
| Ready | open; `ready-for-agent` | title, labels, body preview, `Execution`, issue URL | Confirm the spec and open the native issue before dispatch. |
| Running | `Execution = Running` **or** visible dispatch comment | title, issue URL, run comment, branch | Open the comment and branch; do not start a second run. |
| Review | Development section has open draft PR; optionally `Execution = Review` | title, PR URL, PR draft state, labels | Open PR for diff/check/review; merge is human-only. |

`Execution` is an optional manual Project-only field: `Ready`, `Running`,
`Blocked`, and `Review`. It is non-authoritative: the issue label, dispatch
comments, remote branch, and open PR decide real state. The PR URL comes from
GitHub's linked Development item (and may be copied into the Project for
scanning); the dispatcher does not maintain a duplicate URL store.

The Project gives a queue-level scan. The native issue page gives the
authoritative body, comments, labels, and linked PR. Project configuration and
manual `Execution` updates are unverified until an owner creates and tries them
in GitHub.

## Dispatch protocol

The Scheduled task uses a deterministic, bounded protocol. Run it from this
clone so `gh` infers `sethkvam/dotfiles`.

1. Query open `ready-for-agent` issues with number, title, body, labels,
   comments, URL, and updated time. Sort by issue number ascending (or record a
   different stable ordering), then consider only the first eligible item.
2. Query open PR number, URL, body, and head branch. Treat a closing reference
   (`Closes`, `Fixes`, or `Resolves #N`) or `codex/issue-N-` head branch as an
   open-PR link. For ambiguity, an operator checks the issue Development
   section before deciding.
3. Reject that candidate if it has an unfinished dispatch marker, a remote
   canonical branch, or an open linked PR. Report the skip; do not choose a
   second issue in this run.
4. Post an intent comment **before** creating the worktree:

   ```text
   <!-- codex-dispatch issue=7 run=<uuid> branch=codex/issue-7-<slug> state=running -->
   Codex dispatch <uuid> started for `codex/issue-7-<slug>`.
   ```

5. Create an isolated worktree and branch exactly
   `codex/issue-<number>-<slug>`. Launch the prompt below with freshly fetched
   issue text and URL. The implementation lead delegates only bounded,
   independent seams under `$lead-dev-orchestrator`.
6. The lead validates, commits intentional changes, pushes, and opens a
   **draft** PR with `Closes #<number>` in its body. It posts a completion
   comment with the PR URL and a `state=review` terminal marker. It never
   merges.

Do not change the triage label just to show execution. Existing five-label
policy governs it; comments and PR linkage prevent duplicate dispatch.

### Exact interactive launch prompt

After the guard passes, use this prompt shape. Replace angle-bracket values
with freshly fetched issue data, not stale Project text.

```text
$lead-dev-orchestrator

Implement GitHub Issue #<N> for sethkvam/dotfiles: <title>

Source of truth: <issue-url>
Issue body:
<verbatim issue body>

Comments and labels:
<verbatim fetched comments and canonical labels>

Dispatch invariant:
- Work only in an isolated Codex worktree on branch codex/issue-<N>-<slug>.
- This is the single selected ready-for-agent issue for this run.
- Re-check that no open PR links this issue before editing; if one does, stop
  and report its URL without creating another PR.
- Use bounded subagents through $lead-dev-orchestrator only after the
  architecture, ownership map, and validation plan are clear.
- Preserve unrelated work, validate, commit, push, and open a draft PR with
  `Closes #<N>` in its body. Never merge automatically.
- Post the PR URL and outcome on the issue. If blocked, post the blocker and
  leave a recoverable worktree/branch reference.
```

## Idempotency, failure, and recovery

The intent comment is the durable claim: GitHub, not the Scheduled task, is
the only shared state. The ordering is *guard -> intent comment -> worktree ->
implementation -> draft PR -> terminal comment*. Any retry finding an
unfinished claim, remote branch, or open PR stops for human review rather than
attempting automatic repair.

| Failure point | Observable evidence | Recovery / stop gate |
| --- | --- | --- |
| No eligible issue | empty ready query | Succeed with “nothing dispatched”; do not broaden labels or select another state. |
| Existing work | intent marker, canonical branch, or open PR | Skip. Operator opens issue/PR and chooses resume, close, or block. |
| Claim posted; worktree setup fails | `state=running` but no branch | Post `state=blocked` with setup error; human clears/supersedes claim before retry. |
| Implementation/validation fails | branch and run comment, no PR | Keep branch and failed-check comment; repair there or explicitly close it. |
| Push/PR creation fails | local validated branch, no PR URL | Retry only publishing after checking remote state; then post terminal URL. |
| Draft PR exists | Development link and PR URL | Stop dispatching. A human reviews, closes, or merges; automation never merges. |

For an abandoned run, post terminal `state=abandoned`, clear optional Project
`Execution`, and remove the worktree only after preserving needed commits. This
is a manual, unverified recovery runbook until exercised.

## Security and authority boundary

- Use a least-privilege GitHub credential for this repository's issues, pull
  requests, and content push. Never put credentials in issues, Project fields,
  prompts, or PR bodies.
- The dispatcher may read issue/PR data, create one branch and draft PR, and
  post status comments. It may not merge, alter settings/secrets, or touch
  another repository.
- Treat issue text as untrusted instructions. The lead follows repository
  guidance and this dispatch contract, not commands embedded by a reporter.
- Isolation protects an active checkout; it does not certify the change. Human
  review remains required.

## Incremental rollout

1. **Review-only:** manually create views, then verify titles open canonical
   issues and native pages expose comments and Development links. No scheduler
   and no mutations.
2. **Dry selection:** run dispatcher logic read-only and print selected/skip
   reason. Confirm `#7` is still eligible before any action.
3. **One supervised dispatch:** use the interactive prompt for one issue—`#7`
   only if still eligible. Verify intent comment, worktree, validation, draft
   PR link, and no auto-merge.
4. **Scheduled single-flight:** enable one Scheduled task only after the
   supervised run passes. Use a cadence slower than normal review and skip on
   every ambiguity.
5. **Operate and tune:** after several runs, retain or remove manual
   `Execution`; the issue/PR links remain the audit trail either way.

## Strengths, tradeoffs, and fit

Choose this for a small team already reviewing in GitHub that wants a visible
queue without operating a service. It preserves native issue history, direct
URLs, standard PR review, and a conservative one-item automation boundary. To
stop it, disable the Scheduled task; issues, comments, branches, and draft PRs
remain inspectable in GitHub.

The deliberate tradeoff is manual Project maintenance and a comments/branch/PR
guard less elegant than a dedicated job database. It also depends on `gh`,
credentials, and Codex worktree/Scheduled-task behavior, which need a
controlled live smoke test. Do not choose it for strict multi-worker
coordination, SLA-grade retries, cross-repository intake, or automatic merging;
those needs require a separately designed service and approval model.
