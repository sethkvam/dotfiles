# Durable Cross-Device Todo System

Status: Historical implementation record from 2026-08-02. The global capture
contract and workflow guide described here were removed on 2026-10-02. This
record does not configure current agent behavior or repository work tracking.

## Goal

Keep one durable backlog that is available from the personal MacBook, work
MacBook, iPhone, and any Codex task thread. Capturing an idea from a thread must
be explicit, fast, and verifiable.

GitHub Issues in a dedicated private repository, `sethkvam/todo`, will be the
source of truth. Apple Reminders will be a secondary notification layer used
only on the personal MacBook and iPhone for genuinely time-sensitive items.

Do not add a GitHub Project, database, custom service, or two-way
synchronization initially.

## Implementation Record

- The private `sethkvam/todo` repository was initialized with its README and
  issue template at commit `0f41759`.
- The `inbox`, `explore`, `implement`, and `reminder` labels were created.
- Twenty unique legacy entries were migrated to issues #1–#20; the duplicate
  URL formerly present on lines 10 and 13 was consolidated into issue #10.
- The global agent capture contract and GitHub worktree safety guidance were
  added to `STOWED/agents/.agents/AGENTS.md`.
- The operator workflow guide was later removed. The legacy reconciliation record is under
  [`zzzz_Archive/todos-migrated-2026-08-02/`](zzzz_Archive/todos-migrated-2026-08-02/).

## Capture Contract

Use four labels:

- `inbox`: captured but not triaged
- `explore`: needs research or design
- `implement`: understood well enough to build
- `reminder`: has a deadline that must also be entered in Apple Reminders

Use three explicit phrases in any Codex thread:

- `add todo: ...` creates an `inbox` issue
- `add explore: ...` creates an `explore` issue
- `add implement: ...` creates an `implement` issue

The agent creates the issue immediately without asking a follow-up question.
It should use an action-oriented title and a compact body containing:

- why the item matters
- the next concrete step
- the source thread title, link, or identifier when available
- the relevant repository, branch, or path
- the capture date

A capture succeeds only when the agent returns the new issue URL. If both the
GitHub connector and `gh issue create` fail, the agent must say `NOT CAPTURED`
and return the complete issue draft for retry. It must never imply that a failed
write succeeded.

## Implementation

### Private todo repository

Create `sethkvam/todo` as a private, issue-enabled repository with:

- a short README describing capture phrases, labels, saved searches, weekly
  review, and the reminder bridge
- one minimal issue template that defaults manual captures to `inbox`
- saved links for open `inbox`, `explore`, `implement`, and `reminder` issues

Keep the issue template lightweight. A manual iPhone capture needs only a title;
missing context can be added during triage.

### Agent behavior on both Macs

Add the capture contract to the Stow-managed global
`STOWED/agents/.agents/AGENTS.md`. This makes the same phrases work from Codex
threads in every project checkout.

Use the installed GitHub connector as the primary issue-creation path and
`gh issue create` as the fallback. Connect the GitHub plugin and validate GitHub
CLI authentication on both Macs.

### iPhone capture

Use GitHub Mobile and bookmark or add a Home Screen link to:

```text
https://github.com/sethkvam/todo/issues/new?labels=inbox
```

This provides a quick manual inbox when a Codex thread is not involved.

### Deadline reminders

GitHub remains canonical for deadline-bearing tasks:

1. Add the `reminder` label and a `Due: YYYY-MM-DD HH:mm TZ` line to the issue.
2. On the personal iPhone or MacBook, share the issue URL into an Apple
   Reminders list named `GitHub Deadlines`.
3. Set the notification date and time in Apple Reminders.
4. Complete the Apple Reminder and close the GitHub issue manually; do not add
   synchronization automation.

The work MacBook does not need an Apple ID or access to Apple Reminders. An open
GitHub issue with the `reminder` label remains visible there. If a deadline is
captured on the work MacBook, create the Apple Reminder later from a personal
device.

## Migration

Migrate the current dated root todo and `_docs/todo*` files as follows:

1. Create one issue for every unique actionable line or URL.
2. Deduplicate identical URLs while preserving any distinct surrounding notes.
3. Record or verify an issue URL for every source entry.
4. Move the legacy files into a dated directory under `_docs/zzzz_Archive/` only
   after the reconciliation succeeds.
5. Treat this document and the private repository README as the only active
   workflow documentation.

Closed issues remain as history. Do not delete completed tasks.

## Maintenance

Perform a short weekly review:

- empty `inbox` by assigning either `explore` or `implement`
- close completed, obsolete, or duplicate issues with the appropriate close
  reason
- verify that each relevant `reminder` issue has a matching Apple Reminder
- add context discovered in later threads as issue comments instead of creating
  parallel notes

Do not block quick capture on duplicate searching. If a duplicate is found
later, close it as a duplicate and link the surviving issue.

Keep credentials, customer data, and confidential artifacts out of issue bodies
even though the repository is private. Work summaries may be stored only while
that remains permitted by employer policy.

## Acceptance Tests

- From three different Codex project threads, test all three capture phrases and
  verify the label, contextual body, and returned issue URL.
- Simulate an unavailable connector or invalid repository and verify that the
  agent reports `NOT CAPTURED` while preserving the draft.
- Verify `gh issue create` on both Macs after authentication.
- Create an `inbox` issue from the iPhone bookmark or Home Screen link.
- From the personal iPhone, share a `reminder` issue into Apple Reminders and
  verify its backlink and notification.
- Confirm that the work MacBook requires no Apple ID.
- Reconcile migrated issue counts against every non-empty legacy todo entry
  before archiving the source files.

## References

- [Creating a GitHub issue](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/creating-an-issue?library=true)
- [Managing GitHub labels](https://docs.github.com/en/issues/using-labels-and-milestones-to-track-work/managing-labels)
- [Adding a reminder from another app on Mac](https://support.apple.com/en-sg/guide/reminders/remn1f735fdc/mac)
