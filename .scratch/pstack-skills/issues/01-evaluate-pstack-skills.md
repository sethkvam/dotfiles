# 01: Evaluate and selectively adopt pstack skills

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: TODO 26
Original status: Todo

**What to build:** Evaluate and selectively adopt pstack skills.

## Imported scope and acceptance criteria

- **Captured:** 2026-09-29
- **Source:** User-supplied `pasted-text.txt`, “Check pstack compatibility,” attachment `file_66c83478-15d6-49ba-b014-1fb89b912fc7`.
- **Upstream:** [cursor/plugins — pstack](https://github.com/cursor/plugins/tree/main/pstack)

## Why

Evaluate a small selection that adds useful capabilities to the existing shared skills used by Codex and Claude Code. Start with `blast-radius`, then consider `how`; keep `show-me-your-work` optional for longer runs. Codex remains the primary coordinator.

The attached assessment examined pstack **0.15.5**, Codex **0.159.0**, and Claude Code **2.1.285**. It found individual skills suitable for adaptation, while the full workflow assumes Cursor. This is a prior source/configuration assessment; pstack was not installed or run in that assessment. Versions and compatibility need a fresh check before adoption.

## Candidate selection

| Candidate | Value described in the attachment | Adaptation to evaluate |
| --- | --- | --- |
| [blast-radius](https://github.com/cursor/plugins/blob/main/pstack/skills/blast-radius/SKILL.md) — first pick | Examines consequences beyond the diff: serialization, database contracts, teardown behavior, and downstream consumers. Identifies and verifies the key safety assumption. | Reuse existing research/review tools; keep verification proportional to risk. |
| [how](https://github.com/cursor/plugins/blob/main/pstack/skills/how/SKILL.md) | Walks through runtime flow, ownership, and gotchas before changes; complements `arch-review` and `show-me`. | Answer narrow questions directly; adapt delegation to the host's available tools and explicit delegation rules. |
| [show-me-your-work](https://github.com/cursor/plugins/blob/main/pstack/skills/show-me-your-work/SKILL.md) — optional | Records decisions, reasons, evidence, and results during work; complements the after-session summary from `save-session`. | Replace Cursor transcript assumptions and make the mandatory cross-model audit optional. |

The source recommendation defers `architect`, `tdd`, `arena`, and `swarm` because existing skills cover much of their scope and their orchestration requires more adaptation. It recommends a small selection before considering the full set of 47 skills reported in that snapshot.

## Compatibility context to preserve

- Model routing uses Cursor-specific Grok, Claude, and GPT identifiers; installed Codex and Claude clients do not establish access to that model pool.
- `/setup-pstack` writes `~/.cursor/rules/pstack-models.mdc`; orchestration assumes Cursor `Task` parameters and custom agent types.
- The full `/poteto-mode` workflow expects `deslop`, `control-cli`, and `control-ui` from `cursor-team-kit`.
- Automatic PR-opening steps need adaptation to the existing scoped `git-ship` workflow and publication authorization.
- Use the existing shared `~/.agents/skills` source and expose selected skills to local Claude Code through individual `~/.claude/skills` links, following the [Claude setup checklist](../../claude-setup/README.md). Preserve Claude's managed `synced` directory and host-owned live settings.

These points summarize the attachment, rather than a new compatibility check.

## Next steps

- [ ] Refresh the upstream source at a recorded revision and check current official Codex and Claude skill documentation against the installed versions.
- [ ] Compare the shortlist with existing skills, especially `code-review`, `research`, `arch-review`, `show-me`, and `save-session`; identify the distinct benefit of each candidate.
- [ ] Review each selected skill's instructions, supporting files, dependencies, and license. Identify Cursor-specific paths, model choices, tools, delegation, transcript access, and publication behavior that need adaptation.
- [ ] Prepare a minimal `blast-radius` pilot using the existing shared-skill installation and provenance conventions; preserve existing skills and host-owned configuration.
- [ ] Exercise the selected skill in fresh Codex and Claude Code sessions on a focused real example. Record actual loading, results, remaining adaptations, and useful differences from the current workflow.
- [ ] Decide whether to add `how` and optional `show-me-your-work` after evaluating the first pilot.
- [ ] Record **adopt**, **adapt**, or **defer** for each candidate, with evidence and any chosen update mechanism.

## Completion criteria

Each shortlisted skill has a documented decision. Any adopted skill has a recorded source revision, minimal host-compatible adaptations, and actual loading/use evidence for the intended clients. The shared-skill source and host-owned settings retain clear ownership.

## Source

- Legacy TODO 26: `_docs/todos/26-pstack-skills.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`.
- [Original snapshot](../../../_docs/zzzz_Archive/todos-before-local-triage-2026-10-03/_docs/todos/26-pstack-skills.md).

## Comments
