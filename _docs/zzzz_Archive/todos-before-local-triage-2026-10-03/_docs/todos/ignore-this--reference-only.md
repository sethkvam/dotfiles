**Use the revised checklist below. Item 1 now keeps Claude’s live settings host-owned and tracks only initial defaults.**

I examined **8 newer commits**, from `4ceb09e6` through `b15bd90d`. They retire the tracked Codex base config, introduce a one-time seed, and add a read-only drift check. [ADR 0003](/Users/kvams/.dotfiles/docs/adr/0003-host-owned-codex-base-config.md) records that decision.

**Verified:** Codex’s live config is now a regular local file; the checkout is clean. Claude still has no shared instruction link, shared-skill links, or hooks. Its sandbox and notification preferences are local. **None of the Claude checklist items is completed yet.**

The ADR currently covers Codex. Applying the same ownership pattern to Claude is my updated recommendation.

**Do first — revised minimum setup · 60–90 minutes**

1. [x] **REVISED: Add a Claude settings seed.** Track selected portable defaults in a template. Extend the existing [local configuration helper](/Users/kvams/.dotfiles/_scripts/local-config.py) to seed a missing Claude settings file while preserving existing settings. Keep the installed file host-owned. **10–15 minutes.**

2. [x] **Connect shared global instructions.** Link Claude’s global `CLAUDE.md` to your [shared AGENTS.md](/Users/kvams/.dotfiles/STOWED/agents/.agents/AGENTS.md). Repository instructions remain in their existing `AGENTS.md`. **5–10 minutes.**

3. [ ] **Expose five starter skills.** Create individual links for `i-have-adhd`, `diagnosing-bugs`, `pr-writing`, `progress-check`, and `useful-tests`. Preserve Claude’s managed `synced` directory. **10–15 minutes.**

4. [x] **REVISED: Register the guard in local Claude settings.** Reuse the [tracked Bash guard](/Users/kvams/.dotfiles/STOWED/agents/.local/share/bash-guard/bash-guard.sh). Apply hook registration and native permission choices deliberately on this Mac; document portable defaults for future installations. **15–25 minutes.**

5. [ ] **REVISED: Verify preservation and actual loading.** Check missing-file seeding and preservation of an existing settings file using disposable fixtures. Confirm instructions, skills, and the guard load in a fresh Claude session. **15–25 minutes.**

**Add selected shared skills · 5–20 minutes per selection**

6. [ ] **Add review and research.** Expose `code-review` and `research`. Choose deliberately whether your custom review should replace Claude’s bundled `/code-review`.

7. [ ] **Add Git shipping.** Expose `git-ship` with `pr-writing`. Adapt its Codex-specific approval wording while retaining the deterministic script.

8. [ ] **Add Apple development skills.** Start with `write-swift`, `swift-concurrency`, `swiftui-specialist`, `swift-testing-expert`, and `core-data-expert`.

9. [ ] **Add architecture and planning skills.** Select from `codebase-design`, `domain-modeling`, `arch-review`, `plan-then-build`, and `constitution-first`.

10. [ ] **Add design skills when needed.** Select from `apple-design`, `emil-design-eng`, `design-brief`, `design-audit`, and `design-polish`. Validate supporting tools for the chosen workflows.

**Connect Claude to daily work**

11. [ ] **Create an explicit “ask Claude” review workflow.** Give Claude a focused question and selected evidence; return its answer to Codex for evaluation. Start with read-only work. **20–40 minutes.**

12. [ ] **Adapt the background handoff.** Give [claude-handoff](/Users/kvams/.dotfiles/STOWED/agents/.agents/skills/claude-handoff/SKILL.md) explicit scope, completion criteria, and result-retrieval instructions. **10–20 minutes.**

13. [ ] **Isolate delegated edits.** Use a separate worktree or exclusive file ownership when Claude and Codex work simultaneously. **10–20 minutes to document and validate.**

14. [ ] **Document installation, updates, and ownership.** Record Claude’s actual installation method, update mechanism, tracked inputs, and host-owned files in the [setup guide](/Users/kvams/.dotfiles/_docs/setup.md). **10–15 minutes.**

15. [ ] **REVISED: Extend the existing provisioning diagram.** Add Claude to the new seed/helper/host-settings path and the shared instructions/skills path. Validate the [system overview](/Users/kvams/.dotfiles/_docs/architecture/system-overview.md) after implementation. **10–15 minutes.**

**Optional experiments — after the minimum setup**

16. [ ] **Add OpenAI documentation MCP.** Record portable setup instructions using the public endpoint. Preserve installed MCP registrations according to Claude’s own configuration layout. **5–10 minutes.**

17. [ ] **Configure 1Password per host.** Follow the new repository ownership rule: its installed binary, authentication, and host-specific registration stay local. **10–20 minutes.**

18. [ ] **Extend Plannotator to Claude.** Reuse the installed runtime and validate a Claude-specific entry point. **15–30 minutes.**

19. [ ] **Try Claude behind the Codex harness.** Use a separate provider experiment with its own credentials and billing. Keep the working Codex base configuration under host control. **1–2 hours.**

20. [ ] **Package skills for Cowork or cloud sessions.** Enable selected skills through the Claude account when those environments need them; local skill links serve local Claude Code. **20–40 minutes for a small selection.**

**Keep these decisions**

21. [ ] **Keep Codex as the primary coordinator.** Use Claude for second opinions and explicitly selected experiments.

22. [ ] **Keep one shared safety script.** The simpler Claude Git guard still has the previously identified parsing and matching gaps; those files were unchanged by the new commits.

23. [ ] **REVISED: Respect host-selected Codex settings.** The tracked seed now specifies `gpt-6.1-sol` with high reasoning for new installations. Existing host settings remain authoritative; named profiles remain shared.

24. [ ] **Keep memory separate.** Share durable instructions and repository documents first. Introduce memory transfer only for a defined need.

25. [ ] **Defer automatic settings reconciliation and bulk migration.** Seed changes affect future installations. If Claude drift reporting becomes useful, extend the existing approach to selected stable keys without automatically overwriting local choices.
