# Context stack

Follow-up work for the Codex and Claude context stack viewer in
`_scripts/context-stack/` (`make context-stack`). The
[specification](spec.md) holds the data model, evidence formats, standing
decisions and the delegation order; each issue below is self-contained enough
to hand to a subagent.

Wave 1 (independent, run in separate worktrees):

- [01 Drift snapshots and diff](issues/01-drift-snapshots.md).
- [02 Session picker](issues/02-session-picker.md).
- [05 Per-turn growth](issues/05-per-turn-growth.md).

Wave 2:

- [03 Subagent contexts](issues/03-subagent-contexts.md) — after 02.
- [04 Skill cabinet hand-off](issues/04-cabinet-handoff.md) — any time; reuses 01's snapshot when present.
- [06 Automatic capture hook](issues/06-capture-hook.md) — after 01.

Status 2026-10-25: all six are implemented and merged on
`improve-thread-based-solution`. Issues 02, 03, 04 and 05 are closed. Issues
01 and 06 wait on one host check each, listed at the end of each issue.
