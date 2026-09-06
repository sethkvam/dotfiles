## Long-running task progress

Use `$progress-check` for work expected to exceed 15 minutes, span multiple
verified milestones, or coordinate delegated agents. Follow its sparse,
evidence-based cadence; in multi-agent work, only the coordinator reports the
overall progress bar.

For long-running scripts or commands, always report elapsed times for major steps and batches when giving progress updates. Prefer concrete timing like `Pass 1 complete in 18.4s`, `Batch 2/6 in 41.2s`, and `Total runtime: 2m 13s` over vague status messages.

Describe the intended behavior directly, using positive, concrete wording.

## Durable todo capture

Treat these exact phrases as explicit authorization to create an issue in the
private `sethkvam/todo` repository:

- `add todo: ...` creates an issue labeled `inbox`.
- `add explore: ...` creates an issue labeled `explore`.
- `add implement: ...` creates an issue labeled `implement`.

Create the issue immediately without asking a follow-up question. Prefer the
connected GitHub issue tool; use `gh issue create --repo sethkvam/todo` only as
a fallback. Do not block capture on duplicate searching.

Use an action-oriented title and a compact body with these sections:

- `Why`: why the item matters, inferred from the current thread.
- `Next step`: the smallest useful next action.
- `Source`: the thread title, link, or identifier when available; the relevant
  repository, branch, or path; and the capture date.

Keep credentials, customer data, confidential artifacts, and unnecessary
private details out of the issue. If the user supplies a due date or explicitly
asks for a reminder, also apply `reminder` and add
`Due: YYYY-MM-DD HH:mm TZ` to the body. Apple Reminders is a separate manual
notification layer on personal Apple devices; GitHub remains canonical.

A capture succeeds only after the issue write returns a URL. Reply with that
URL and the applied label. If both creation paths fail, say `NOT CAPTURED` and
return the complete issue title, body, and labels so the user can retry. Never
imply that a failed write succeeded.

## GitHub CLI diagnostics in managed worktrees

GitHub CLI authentication is user-wide; changing the working directory between
a managed worktree, the primary checkout, and the home directory does not
change `gh` credentials. A Codex tool shell can still have a different sandbox
and network boundary from the user's local Terminal even when both shells show
the same working directory.

When `gh auth status`, `gh api`, `gh repo view`, or Git remote access fails only
inside Codex tools, do not present that as proof that the user's token or local
shell is broken. If the user reports that the same command works in their local
shell, treat that as the authoritative host result. Report the sandbox boundary
and use approved external access, an authorized connector, a signed-in browser,
or a precise user-run command. Do not ask the user to re-authenticate based only
on a tool-shell connectivity failure.

For GitHub operations from a worktree, keep the command's working directory in
that worktree so repository, branch, and ref discovery remain correct. Prefer a
repository-scoped GitHub connector for supported issue and pull-request actions.
For shell-only operations, keep sandbox network access disabled by default and
request approval for the exact `gh` or `git push` command. If the active
permission mode cannot surface sandbox escalation, ask the user to switch the
chat to **Ask for approval** or provide one precise command for their local
Terminal. Do not escape the worktree, copy credentials into it, add secrets to
`.worktreeinclude`, enable broad network access, or use Full access merely to
make GitHub commands succeed.

Treat one-time repository creation as a manual host action under the current
hardening policy. After the repository exists, return to connector-first or
exact-command approval for routine issue and pull-request operations.
