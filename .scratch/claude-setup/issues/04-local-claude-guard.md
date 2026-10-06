# 04: REVISED: Register the guard in local Claude settings

Category: enhancement
Status: needs-triage
State: closed
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: TODO 04
Original status: In progress

**What to build:** REVISED: Register the guard in local Claude settings.

## Imported scope and acceptance criteria

- **Group:** Do first — revised minimum setup
- **Estimate:** 15–25 minutes

- [x] Reuse the [tracked Bash guard](../../../STOWED/agents/.local/share/bash-guard/bash-guard.sh). Apply hook registration and native permission choices deliberately on this Mac; document portable defaults for future installations.

Marked in progress per the user's update; completion and fresh-session loading still need verification.

## Source

- Legacy TODO 04: `_docs/todos/claude-setup_01-25/04-local-claude-guard.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`.
- [Original snapshot](../../../_docs/zzzz_Archive/todos-before-local-triage-2026-10-03/_docs/todos/claude-setup_01-25/04-local-claude-guard.md).

## Comments

2026-10-05: Seed now also asks before container run/exec, terraform/tofu apply, and pulumi up, mirroring Codex's `hardening.rules`. Merge those `permissions.ask` entries into `~/.claude/settings.json` deliberately; the drift check will report them until then.

2026-10-06: Closed. `~/.claude/settings.json` registers `bash-guard.sh` as a PreToolUse hook and contains the seed's `permissions.ask` entries (container run/exec, terraform/tofu apply, pulumi up, git-ship push). The guard blocked a heredoc in a fresh session, which confirms it loads. Portable defaults remain in `_templates/claude/settings.json`.
