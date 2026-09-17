1. Prefer reliable, secure open-source libraries over building from scratch; when customization is needed, prefer supported extensions or extension points, and build from scratch only when existing options cannot efficiently meet the project’s requirements.

2. Choose the simplest solution that meets the requirements; avoid overengineering and speculative abstractions.

3. Always check current official API and library documentation; use version-compatible guidance rather than blindly upgrading.

4. Write only tests that provide meaningful confidence and prevent regressions; avoid redundant tests and unjustified release gates.

## Long-running task progress

Use `$progress-check` for work expected to exceed 15 minutes, span multiple
verified milestones, or coordinate delegated agents. Follow its sparse,
evidence-based cadence; in multi-agent work, only the coordinator reports the
overall progress bar.

For long-running scripts or commands, always report elapsed times for major steps and batches when giving progress updates. Prefer concrete timing like `Pass 1 complete in 18.4s`, `Batch 2/6 in 41.2s`, and `Total runtime: 2m 13s` over vague status messages.

Describe the intended behavior directly, using positive, concrete wording.

## Durable todo capture

These exact phrases authorize a local approved-item capture:

- `add todo: ...` uses workflow `inbox`.
- `add explore: ...` uses workflow `explore`.
- `add implement: ...` uses workflow `implement`.

On the owning inbox host, run `imessage-todo capture --json-stdin` immediately.
Supply JSON with `request_id` (a UUID reused for retries), `title`, `notes`,
`workflow`, `labels`, and `urls`. Use an action-oriented title; notes contain
compact `Why`, `Next step`, and `Source` sections with thread/repository context
and capture date. Keep credentials and unnecessary private details out.

The command requires the operator's host-matching local cutover record. Success
means a committed local transaction and returned item UUID; reply with that UUID
and workflow. Missing activation, an unavailable owning host, or an uncertain
result means `NOT CAPTURED`: preserve the full draft and request UUID for retry.
Never create another canonical inbox or silently fall back to GitHub. Do not run
`cutover` or `recovery-release` to bypass a failed capture gate.

Due dates remain notes plus the supplemental `reminder` label; Apple Reminders
is a separate manual notification layer. GitHub publication is a distinct action
requiring the exact destination/draft preview and explicit confirmation. Local
capture authorization does not authorize disclosure or a GitHub issue write.

For setup, legacy workflow transition, remote-host limits, migration or recovery,
read `_docs/imessage-todo-inbox-operations.md` in the dotfiles checkout. Install
these instructions at the operator's deliberate cutover; the legacy GitHub and
Linear commands remain explicitly separate workflows.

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
