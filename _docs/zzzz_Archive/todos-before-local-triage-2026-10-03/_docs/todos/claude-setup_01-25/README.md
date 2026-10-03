# Claude setup TODOs

Captured locally on 2026-09-29 from the revised checklist.

Items **1–2 are done** and **4 is in progress**, per the user's latest update. **3 is in progress** through the local catalog/profile experiment; its live skill links remain pending. These statuses supersede the earlier snapshot saying no Claude items were complete. Items 5–15 remain open; 16–20 are optional; 21–25 are ongoing decisions. Statuses record the user's report and the named experiment; this capture does not independently verify live configuration or fresh-session loading.

The checklist's source review examined eight newer commits, from `4ceb09e6` through `b15bd90d`: retirement of the tracked Codex base config, a one-time seed, and a read-only drift check. [ADR 0003](../../../docs/adr/0003-host-owned-codex-base-config.md) covers Codex. The revised checklist applies the same ownership direction to Claude: track selected initial defaults and keep live settings host-owned.

Each numbered item has its own TODO file. Update both that file's status and this index when progress changes. Time estimates below are the supplied estimates.

## Do first — revised minimum setup

Original estimate: 60–90 minutes.

- [x] 1. [REVISED: Add a Claude settings seed](01-claude-settings-seed.md) — **Done**; 10–15 minutes.
- [x] 2. [Connect shared global instructions](02-shared-global-instructions.md) — **Done**; 5–10 minutes.
- [ ] 3. [Expose five starter skills](03-starter-skills.md) — **In progress**; catalog/profile experiment available, live links pending; original estimate 10–15 minutes.
- [ ] 4. [REVISED: Register the guard in local Claude settings](04-local-claude-guard.md) — **In progress**; 15–25 minutes.
- [ ] 5. [REVISED: Verify preservation and actual loading](05-preservation-and-loading.md) — **Todo**; 15–25 minutes.

## Add selected shared skills

Original estimate: 5–20 minutes per selection.

- [ ] 6. [Add review and research](06-review-and-research.md) — **Todo**; 5–20 minutes per selection.
- [ ] 7. [Add Git shipping](07-git-shipping.md) — **Todo**; 5–20 minutes per selection.
- [ ] 8. [Add Apple development skills](08-apple-development-skills.md) — **Todo**; 5–20 minutes per selection.
- [ ] 9. [Add architecture and planning skills](09-architecture-and-planning-skills.md) — **Todo**; 5–20 minutes per selection.
- [ ] 10. [Add design skills when needed](10-design-skills.md) — **Todo**; 5–20 minutes per selection.

## Connect Claude to daily work

- [ ] 11. [Create an explicit “ask Claude” review workflow](11-ask-claude-review-workflow.md) — **Todo**; 20–40 minutes.
- [ ] 12. [Adapt the background handoff](12-background-handoff.md) — **Todo**; 10–20 minutes.
- [ ] 13. [Isolate delegated edits](13-delegated-edit-isolation.md) — **Todo**; 10–20 minutes to document and validate.
- [ ] 14. [Document installation, updates, and ownership](14-installation-updates-and-ownership.md) — **Todo**; 10–15 minutes.
- [ ] 15. [REVISED: Extend the existing provisioning diagram](15-provisioning-diagram.md) — **Todo**; 10–15 minutes.

## Optional experiments — after the minimum setup

- [ ] 16. [Add OpenAI documentation MCP](16-openai-documentation-mcp.md) — **Optional**; 5–10 minutes.
- [ ] 17. [Configure 1Password per host](17-host-local-1password.md) — **Optional**; 10–20 minutes.
- [ ] 18. [Extend Plannotator to Claude](18-claude-plannotator.md) — **Optional**; 15–30 minutes.
- [ ] 19. [Try Claude behind the Codex harness](19-claude-codex-harness-experiment.md) — **Optional**; 1–2 hours.
- [ ] 20. [Package skills for Cowork or cloud sessions](20-cowork-and-cloud-skills.md) — **Optional**; 20–40 minutes for a small selection.

## Keep these decisions

These are ongoing constraints; their unchecked boxes do not indicate missing implementation.

- [ ] 21. [Keep Codex as the primary coordinator](21-codex-primary-coordinator.md) — **Ongoing decision**.
- [ ] 22. [Keep one shared safety script](22-shared-safety-script.md) — **Ongoing decision**.
- [ ] 23. [REVISED: Respect host-selected Codex settings](23-host-selected-codex-settings.md) — **Ongoing decision**.
- [ ] 24. [Keep memory separate](24-separate-memory.md) — **Ongoing decision**.
- [ ] 25. [REVISED: Defer automatic settings reconciliation and bulk migration](25-defer-reconciliation-and-bulk-migration.md) — **Ongoing decision**.

## Related TODO

- [Evaluate and selectively adopt pstack skills](../pstack-skills.md).
