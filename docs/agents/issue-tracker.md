# Issue tracker: GitHub

Issues and specs for this repo live in the `sethkvam/dotfiles` GitHub Issues
tracker. Prefer a connected repository-scoped GitHub tool for supported reads and
authorized writes. Use the `gh` examples below as a fallback, from this checkout.
Follow the active [GitHub access boundaries](../../STOWED/agents/.agents/AGENTS.md)
for exact-command network approval. These examples do not grant write authority.

## Conventions

- **Create an issue**: write multi-line Markdown to a temporary file and use
  `gh issue create --title "..." --body-file <path>`.
- **Read an issue**: `gh issue view <number> --comments`, filtering comments
  with `jq` and also fetching labels.
- **List issues**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'`
  with appropriate `--label` and `--state` filters.
- **Comment on an issue**: `gh issue comment <number> --body "..."`
- **Apply or remove labels**: `gh issue edit <number> --add-label "..."` or
  `--remove-label "..."`
- **Close an issue**: `gh issue close <number> --comment "..."`

Run commands inside this clone so `gh` infers `sethkvam/dotfiles` from the Git
remote.

## Pull requests as a triage surface

**PRs as a request surface: no.**

When changed to `yes`, PRs run through the same labels and states as issues,
using the `gh pr` equivalents:

- **Read a PR**: `gh pr view <number> --comments` and
  `gh pr diff <number>`.
- **List external PRs for triage**:
  `gh pr list --state open --json number,title,body,labels,author,authorAssociation,comments`,
  retaining only `CONTRIBUTOR`, `FIRST_TIME_CONTRIBUTOR`, or `NONE`.
- **Comment, label, or close**: use `gh pr comment`, `gh pr edit`, or
  `gh pr close`.

GitHub shares one number space across issues and PRs. Resolve an ambiguous
`#42` with `gh pr view 42`, falling back to `gh issue view 42`.

## When a skill says “publish to the issue tracker”

Create a GitHub issue when publication is authorized by the user's request.

## When a skill says “fetch the relevant ticket”

Read the issue and comments through the connected GitHub tool, or use
`gh issue view <number> --comments` as the fallback.

## Issue workbench and implementation dispatch

The issue-to-draft-PR workflow and three review-surface architectures are
indexed in [issue-workbench.md](issue-workbench.md). The recommended starting
point is GitHub-native; the terminal and localhost web options are escalation
paths for demonstrated review friction.

All implementations share these non-negotiable boundaries:

- select at most one open `ready-for-agent` issue per run;
- re-check issue, open-PR, and canonical branch state before side effects;
- work in an isolated worktree on `codex/issue-<number>-<short-slug>`;
- invoke `$lead-dev-orchestrator` for bounded implementation and validation;
- open a draft PR containing `Closes #<number>` and expose both URLs; and
- never merge automatically.

A scheduled dispatcher must use Codex Worktree execution. A task configured to
run in the local project must stop before mutations until an operator switches
it to a new worktree in the Scheduled UI.

## Wayfinding operations

The map is a single GitHub issue with child issues as tickets.

- **Map**: an issue labelled `wayfinder:map`, holding the Notes,
  Decisions-so-far, and Fog sections.
- **Child ticket**: an issue linked to the map as a GitHub sub-issue. Where
  sub-issues are unavailable, add it to the map’s task list and put
  `Part of #<map>` at the top of its body.
- **Ticket labels**: use `wayfinder:<type>`, where type is `research`,
  `prototype`, `grilling`, or `task`.
- **Blocking**: prefer GitHub’s native issue dependencies. Where unavailable,
  use a `Blocked by: #<n>` line at the top of the child body.
- **Frontier query**: choose the first open, unassigned child whose blockers
  are all closed.
- **Claim**: `gh issue edit <n> --add-assignee @me`.
- **Resolve**: comment with the answer, close the child, then append its result
  to the map’s Decisions-so-far section.
