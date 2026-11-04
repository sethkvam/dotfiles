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
`tools/overnight_permissions.py` sets them.

Claude Code asks before a command that matches an ask rule. T3 Code Auto threads
approve those matches without a prompt. In those threads, use a deny rule or the
Bash guard for a command that must stay manual. See "Ask rules in T3 Code Auto
threads" in `_docs/agent-dev-hardening-operating-guide.md`.

Treat one-time repository creation as a manual host action under the current
hardening policy. After the repository exists, return to connector-first or
exact-command approval for routine issue and pull-request operations.

## Published pull-request stacks

Before creating a stack or updating its history, inspect the active Git guards,
branch ownership, PR base branches, and remote heads. The shared guard requires
manual force pushes, including `--force-with-lease`; choose a publication strategy
that works within that policy before editing history.

For a published stack, preserve history:

1. Commit each review fix on the branch that owns the change, retaining its
   published commits. Use that branch's existing worktree and preserve unrelated
   work; coordinate with its owner before changing an active checkout.
2. Work from the bottom of the stack upward. Merge each updated parent branch
   into its child, then repeat for the next child. For `master <- A <- B <- C`,
   a correction on A becomes a new commit on A, followed by merging A into B
   and B into C. Resolve conflicts with both changes' intent intact and regenerate
   derived artifacts through their existing generators.
3. Run checks for the changed behavior and integration. Inspect each child's
   diff against its actual PR base; it should contain that layer's intended work.
4. Before publishing, refresh remote heads and verify each remote head remains
   an ancestor of its proposed local head (`git merge-base --is-ancestor
   <remote-head-sha> <local-head-sha>`). Verify each child contains its updated
   parent too. Reconcile concurrent remote changes before continuing.
5. Within the existing publication authorization, push normally from the bottom
   upward, then verify each remote head matches the prepared commit. Report any
   partially published stack accurately and keep its PR bases and descriptions
   aligned with the resulting branches.

If the user explicitly requires rewriting a published stack, explain the manual
publication boundary before starting the rewrite. Prepare the corrected commits,
validation evidence, and exact old/new ref mapping before handing over a manual
push command with leases for the recorded remote heads. Keep the force-push guard
intact; a history rewrite does not grant additional publication authority.
