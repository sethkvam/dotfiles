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

One exception runs unattended. Overnight workers that a scheduled dispatcher
launches (Skiattle's `docs/OVERNIGHT.md`) push their own `night/<task>` branch
and run `gh pr create` and `gh pr comment` without asking, because nobody is
awake to approve them. The owner's `~/.claude/settings.json` allows exactly
those commands and denies a push that names `main`; Skiattle's
`tools/overnight_permissions.py` sets them. Any other push or `gh` write still
asks.

Treat one-time repository creation as a manual host action under the current
hardening policy. After the repository exists, return to connector-first or
exact-command approval for routine issue and pull-request operations.
