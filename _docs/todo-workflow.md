# Durable Todo Workflow

The SQLite inbox implementation is ready for operator setup and validation.
After deliberate [migration and cutover](imessage-todo-inbox-operations.md), approved
personal items belong to the Mac-owned inbox. Mac/iPhone use its private HTTPS app;
agent captures use host-verified `imessage-todo capture --json-stdin` and return a
stable UUID. GitHub engineering publication has a separate reviewed draft and receipt.
Unavailable/unsupported hosts report NOT CAPTURED and retain the draft.

The remaining sections describe the **legacy pre-cutover workflow**. Keep existing
issues as migration references. At cutover, stop X-bookmark and manual GitHub personal
intake, or explicitly retain them as separate workflows. Do not run two implicit
canonical backlogs. See the runbook's writer inventory and rollback procedure.

GitHub Issues in the private [`sethkvam/todo`](https://github.com/sethkvam/todo)
repository remain the source of truth for repository work and this existing
cross-device capture workflow. The iMessage importer may instead use one Linear
team as a personal inbox. Apple Reminders is used only for important deadlines
on the personal MacBook and iPhone.

## Capture

In any Codex thread, use one of these phrases:

- `add todo: ...` for an untriaged inbox item
- `add explore: ...` for research or design work
- `add implement: ...` for work that is understood well enough to build

The agent must return the created issue URL. If it reports `NOT CAPTURED`, use
the returned draft to retry; do not assume the item is in the backlog.

From an iPhone, use GitHub Mobile or bookmark:

```text
https://github.com/sethkvam/todo/issues/new?labels=inbox
```

To review X bookmarks on a Mac and classify each as `explore` (read later),
`inbox` (todo), or skip, use the [`x-bookmarks`](x-bookmark-todos.md) importer.
It is a manual, one-way workflow; GitHub remains canonical after a bookmark is
captured.

To locally review selected self-iMessages before capturing them as issues, use
the manual [`imessage-todo`](imessage-todo-ingestion.md) workflow. Its confirmed
privacy and candidate model is recorded in
[`imessage-todo-ingestion-plan.md`](imessage-todo-ingestion-plan.md). That tool
can instead target one Linear team as a personal inbox. GitHub remains the
engineering authority: promoting a Linear item to a repository issue is manual,
with no automatic GitHub-Linear synchronization.

## Labels and Saved Views

- [`inbox`](https://github.com/sethkvam/todo/issues?q=is%3Aissue+is%3Aopen+label%3Ainbox)
- [`explore`](https://github.com/sethkvam/todo/issues?q=is%3Aissue+is%3Aopen+label%3Aexplore)
- [`implement`](https://github.com/sethkvam/todo/issues?q=is%3Aissue+is%3Aopen+label%3Aimplement)
- [`work-related`](https://github.com/sethkvam/todo/issues?q=is%3Aissue+is%3Aopen+label%3Awork-related)
- [`shopping-action`](https://github.com/sethkvam/todo/issues?q=is%3Aissue+is%3Aopen+label%3Ashopping-action)
- [`non-tech`](https://github.com/sethkvam/todo/issues?q=is%3Aissue+is%3Aopen+label%3Anon-tech)
- [`reminder`](https://github.com/sethkvam/todo/issues?q=is%3Aissue+is%3Aopen+label%3Areminder)

An issue has one workflow label: `inbox`, `explore`, or `implement`. The
`work-related`, `shopping-action`, `non-tech`, and `reminder` labels are
optional and may be combined with any workflow label. Closing an issue records
completion, cancellation, or duplication; closed issues are retained as
history.

## Important Deadlines

GitHub remains canonical:

1. Add `reminder` and a `Due: YYYY-MM-DD HH:mm TZ` line to the issue.
2. On the personal iPhone or MacBook, share the issue URL to an Apple Reminders
   list named `GitHub Deadlines`.
3. Set the date and notification time in Apple Reminders.
4. Complete the reminder and close the GitHub issue manually.

The work MacBook does not use Apple Reminders or an Apple ID. If a deadline is
captured there, create its Apple Reminder later from a personal device.

## Weekly Review

Keep the review short:

1. Empty `inbox` by changing each item to `explore` or `implement`.
2. Close completed, obsolete, and duplicate issues with the appropriate reason.
3. Verify each relevant `reminder` issue has a matching Apple Reminder.
4. Add new context as issue comments instead of starting parallel notes.

Do not block capture on duplicate searching. Reconcile duplicates during this
review.

## Machine Setup and Checks

On each Mac:

1. Stow or refresh the managed agent files so the global `AGENTS.md` capture
   contract is active.
2. Connect the GitHub plugin in Codex with access to the private todo
   repository.
3. Authenticate GitHub CLI and verify it can see the repository:

   ```bash
   gh auth status
   gh repo view sethkvam/todo
   ```

4. Test one issue through the connected GitHub tool and one through
   `gh issue create`; close the test issues afterward.

Keep credentials, customer data, confidential artifacts, and unnecessary
private details out of todo issues even though the repository is private. Work
summaries belong there only while employer policy permits it.

## Recovery

If capture fails, preserve the returned title, body, and labels in the current
thread. Retry through the other creation path. A todo is durable only when a
GitHub issue URL has been returned.

The implementation plan and acceptance criteria are recorded in
[`durable-cross-device-todo-plan.md`](durable-cross-device-todo-plan.md).
