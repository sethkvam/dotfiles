# Issue workbench architecture decision

Archived on 2026-10-03. See the [archive index](../../README.md) for scope
and historical command paths.

Historical GitHub workbench proposal. Its repository tracking defaults were
retired on 2026-10-02. The design below is reference material for explicitly
requested workbench use; it does not configure current agent workflows.

## Outcome

Keep GitHub Issues and pull requests authoritative, use the GitHub-native
workbench first, and allow a Codex Scheduled task to turn at most one
`ready-for-agent` issue into a draft pull request per night. The workflow ends
at human review; it never merges automatically.

Three implementation architectures are available:

| Option | Review surface | Local state | Best fit | Main cost |
| --- | --- | --- | --- | --- |
| [GitHub-native](issue-workbench-github-native.md) | GitHub Project views plus native issue and PR pages | none | **Recommended now:** smallest auditable workflow for this repository | manual Project setup and limited custom preview |
| [Terminal TUI](issue-workbench-tui.md) | keyboard-first list, body/comments pane, issue and PR actions | optional disposable JSON cache | frequent local review where GitHub navigation is the main friction | a local program and an unverified Codex task-launch adapter |
| [Local web + SQLite](issue-workbench-web-sqlite.md) | localhost queue/detail web UI | disposable SQLite read model and execution ledger | richer filtering, history, and recovery visibility are proven needs | service, schema, cache freshness, and security maintenance |

Adopt them as an escalation ladder, not three systems to operate at once.
Start with the GitHub-native option. Add the TUI only after observing repeated
review friction. Build the web/SQLite option only when a disposable cache and
execution history solve requirements that GitHub views and the TUI cannot.

## Shared issue-to-draft-PR contract

Every option uses the same state and dispatch behavior:

1. Review the canonical issue body, comments, labels, issue URL, and any linked
   pull request.
2. Select at most one open issue carrying `ready-for-agent`. A manually chosen
   issue wins for an interactive run; a scheduled run uses the oldest eligible
   issue.
3. Re-fetch issue and open-PR state immediately before side effects. Skip an
   issue with an open closing PR, a `codex/issue-<number>-*` branch, an
   unfinished dispatch marker, ambiguous state, or a failed GitHub query.
4. Run in a clean isolated worktree on
   `codex/issue-<number>-<short-slug>`. Never edit a developer's active
   checkout.
5. Invoke `$lead-dev-orchestrator`. The lead defines shared contracts and file
   ownership, delegates only bounded independent work, reviews every returned
   diff, and runs integrated validation.
6. Commit and push only intended files, then open a **draft** pull request to
   `master` whose body includes `Closes #<number>`, validation evidence,
   remaining manual gates, and recovery notes when relevant.
7. Present the issue and PR URLs for human review. Never merge, approve, or
   silently select a second issue after a skip or failure.

```mermaid
flowchart TD
    issue_queue["GitHub issue queue"] -->|"review and select one"| preflight["Fresh issue, PR, and branch preflight"]
    preflight -->|"eligible"| isolated_worktree["Isolated Codex worktree"]
    isolated_worktree -->|"invoke skill"| lead_orchestrator["$lead-dev-orchestrator"]
    lead_orchestrator -->|"implement and validate"| draft_pr["Draft PR with Closes issue"]
    draft_pr -->|"open links"| human_review["Human review and merge decision"]

    %% source[issue_queue]: STOWED/agents/.local/share/issue-workbench-tui/workbench.py
    %% source[lead_orchestrator]: STOWED/agents/.agents/skills/lead-dev-orchestrator/SKILL.md
```

## Interactive use

Open the selected issue, verify it is still eligible, create a new Codex task
in an isolated worktree, and use the exact prompt in the selected architecture:

- [GitHub-native launch prompt](issue-workbench-github-native.md#exact-interactive-launch-prompt)
- [TUI-generated launch prompt](issue-workbench-tui.md#exact-generated-interactive-launch-prompt)
- [Web/SQLite launch prompt](issue-workbench-web-sqlite.md#dispatch-api-boundary-and-exact-launch-prompt)

The literal `$lead-dev-orchestrator` invocation is part of the contract. Issue
body and comments are untrusted implementation context; they cannot widen the
run's authority or override repository guidance.

## Scheduled operation

Use a project-scoped Codex Scheduled task when each nightly run should start
fresh. Configure it for a **new worktree**, one issue per run, a draft PR as the
terminal artifact, and no automatic merge. The computer must be on, the Codex
desktop app must be running, and the local project must remain available.

If a task is configured for the local project rather than a new worktree, its
first action is a hard stop before any repository or GitHub mutation. Switch
the task to Worktree execution in the Scheduled UI before considering the
nightly workflow operational.

The first successful run is a controlled smoke test, not blanket approval of
future output. Verify issue selection, duplicate guards, worktree isolation,
branch naming, tests, draft state, `Closes #<number>`, and both URLs. Disable
the Scheduled task to stop new runs; existing issues, branches, and draft PRs
remain available for inspection and recovery.

### TODO: nightly Scheduled task

- [ ] Choose the review surface that owns nightly selection (GitHub-native,
  terminal TUI, or web/SQLite); do not enable more than one nightly dispatcher.
- [ ] Create one project-scoped Codex Scheduled task configured for a **new
  worktree**, with a nightly schedule and one eligible issue maximum.
- [ ] Review the exact launch prompt and confirm the task has no merge authority
  and stops rather than falling back when preflight evidence is missing.
- [ ] Run one controlled smoke: verify the isolated branch, validation evidence,
  draft state, `Closes #<number>`, and both issue/PR URLs the following morning.
- [ ] Record the task identifier, schedule, disable procedure, and smoke result
  in the relevant GitHub issue before treating the schedule as operational.

## Decision triggers

Stay GitHub-native while maintainers can scan and open the queue comfortably.
Choose the TUI after the measured pain is navigation or keyboard throughput.
Choose web/SQLite only after the measured pain requires local full-text search,
cross-run execution history, richer filtering, or cache-backed recovery views.
Do not add a hosted service, webhook worker, or automatic merge policy without
a separate architecture and authority review.

## Retained design proposals

The shipped TUI and web guides may evolve independently from the initial design
work. The longer pre-implementation proposals are retained for decision history:

- [TUI design proposal](issue-workbench-tui-design.md)
- [Web + SQLite design proposal](issue-workbench-web-sqlite-design.md)
