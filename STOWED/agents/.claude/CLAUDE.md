1. Prefer reliable, secure open-source libraries over building from scratch; when customization is needed, prefer supported extensions or extension points, and build from scratch only when existing options cannot efficiently meet the project’s requirements.

2. Choose the simplest solution that meets the requirements; avoid overengineering and speculative abstractions.

3. Always check current official API and library documentation; use version-compatible guidance rather than blindly upgrading.

4. Write only tests that provide meaningful confidence and prevent regressions; avoid redundant tests and unjustified release gates.

## Long-running task progress

For long-running scripts or commands, always report elapsed times for major steps and batches when giving progress updates. Prefer concrete timing like `Pass 1 complete in 18.4s`, `Batch 2/6 in 41.2s`, and `Total runtime: 2m 13s` over vague status messages.

Describe the intended behavior directly, using positive, concrete wording.

## GitHub CLI diagnostics in managed worktrees

GitHub CLI authentication is user-wide; changing the working directory between
a managed worktree, the primary checkout, and the home directory does not
change `gh` credentials. An agent's tool shell can still have a different sandbox
and network boundary from the user's local Terminal even when both shells show
the same working directory.

When `gh auth status`, `gh api`, `gh repo view`, or Git remote access fails only
inside agent tools, do not present that as proof that the user's token or local
shell is broken. If the user reports that the same command works in their local
shell, treat that as the authoritative host result. Report the sandbox boundary
and use approved external access, an authorized connector, a signed-in browser,
or a precise user-run command. Do not ask the user to re-authenticate based only
on a tool-shell connectivity failure.

For GitHub operations from a worktree, keep the command's working directory in
that worktree so repository, branch, and ref discovery remain correct. When a
repository-scoped GitHub connector is available, prefer it for supported issue
and pull-request actions. For shell-only operations, keep sandbox network access
disabled by default and request approval for the exact `gh` or `git push`
command. If the active permission mode cannot surface sandbox escalation, ask the
user to switch to a mode that prompts for approval (Codex: **Ask for approval**)
or provide one precise command for their local Terminal. Do not escape the
worktree, copy credentials into it, add secrets to `.worktreeinclude`, enable
broad network access, or use Full access or bypass mode merely to make GitHub
commands succeed.

Treat one-time repository creation as a manual host action under the current
hardening policy. After the repository exists, return to connector-first or
exact-command approval for routine issue and pull-request operations.

## Subagent fan-out

You may fan work out to Haiku subagents on your own judgment, without asking first,
when the work splits into independent pieces and each result can be checked quickly
and objectively (broad searches, long log triage, variants against fast tests, parallel
bug hypotheses). Plan, choose, and verify results yourself; keep edits, review, and
judgment calls on the main model. Don't parallelize checks that share build output or
a single host. Say when you fanned out and how many workers ran.
