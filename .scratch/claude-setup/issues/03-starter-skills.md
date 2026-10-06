# 03: Expose five starter skills

Category: enhancement
Status: needs-triage
State: closed
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: TODO 03
Original status: In progress — catalog experiment; live links pending

**What to build:** Expose five starter skills.

## Imported scope and acceptance criteria

- **Group:** Do first — revised minimum setup
- **Estimate:** 10–15 minutes

- [x] Create individual links for `i-have-adhd`, `diagnosing-bugs`, `pr-writing`, `progress-check`, and `useful-tests`. Preserve Claude’s managed `synced` directory.

- [x] Experiment with a [local SQLite skill catalog and profile UI](../../../_experiments/skill-catalog/README.md). Both agent starter profiles contain the five skills. Saving selections and previewing changes write only the catalog; live exposure remains pending.

- [x] Build reviewed **Apply profile** and durable **Undo** in the cabinet. Temporary-home checks cover both agents and project scopes; actual host adoption and fresh-session skill loading remain pending.

## Source

- Legacy TODO 03: `_docs/todos/claude-setup_01-25/03-starter-skills.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`.
- [Original snapshot](../../../_docs/zzzz_Archive/todos-before-local-triage-2026-10-03/_docs/todos/claude-setup_01-25/03-starter-skills.md).

## Comments

2026-10-05: Repository side done: `STOWED/agents/.claude/skills/` holds relative links to the five starter skills, and `link-agent-skills.py` now exposes `.claude/skills` (Stow ignores it). A temporary-home run linked all five, and Claude Code discovered them from the package folder. Remaining: restow on this Mac and confirm the skills appear in a fresh session.

2026-10-06: Closed. Verified on this Mac: `~/.claude/skills` links all five starter skills to `STOWED/agents/.claude/skills/`, the managed `synced` directory is preserved, and all five load in a fresh Claude Code session.
