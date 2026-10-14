# 05: Verify skill-link ownership conflicts before sharing implementations

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Created: 2026-10-13
Source: Architecture review candidate 5 and subsequent detailed reassessment.
Blocked by: Reproduce a concrete conflict before selecting a shared implementation.

## Problem and intended outcome

Investigate overlapping skill-link creation and recovery ownership between the
Stow helper and the experimental cabinet. Establish a concrete conflict before
deciding whether shared implementation is useful. Preserve reviewed activation,
provider-owned skill folders, unrelated settings, and durable recovery.

The original report said that restowing undoes cabinet selections. That was
overstated: cabinet deselection writes visibility settings, while the Stow helper
manages filesystem links and does not rewrite those settings. The reassessment
found no evidence that ordinary restowing reverses those settings. Do not reopen
this as a confirmed selection-loss bug.

## Evidence and remaining hypothesis

- [_scripts/link-agent-skills.py](../../../_scripts/link-agent-skills.py) exposes
  immediate tracked directories containing `SKILL.md` across `.agents/skills`,
  `.claude/skills`, `.codex/skills`, and `.config/opencode/skills`. It checks
  ownership, makes relative directory links, and records provisioning backups
  with rollback on failure.
- [catalog.ts](../../../_experiments/skill-catalog/catalog.ts) discovers nested
  skill roots up to depth 12, distinguishes provider-managed definitions, creates
  missing profile links, and plans visibility changes by path or skill name.
- [activation.ts](../../../_experiments/skill-catalog/activation.ts) revalidates
  reviewed source/target snapshots, applies links and settings, and stores its own
  Apply/Undo journal. Existing files and links require explicit ownership.
- The two writers can target the same global skill directories. Naming collisions,
  distinct canonical source paths, or changes after Apply could cause ownership
  checks or Undo to refuse a later operation. This remains a hypothesis; safe
  refusal is not itself evidence of lost selections or overwritten content.
- Filesystem exposure is not proof that a fresh Codex or Claude session loaded a
  skill. Inventory, profile selection, visibility settings, and runtime discovery
  need their own evidence.

## First investigation and conditional proposal

Use disposable home and project targets for a concrete sequence: preview and
apply a cabinet profile, run the ordinary Stow runner, inspect links and settings,
then attempt Undo. Cover same-name/different-source ownership only where it
represents a plausible interaction. Distinguish expected stale-Undo refusal from
an unintended conflict. Verify whether any actual profile decision is changed.

If a problem is demonstrated, first consider a narrow ownership contract or a
small shared inventory/link interface. The initial broader proposal was one
module for discovery, link/unlink mechanics, backups, and a unified recovery log,
called by both the runner and cabinet. Such an interface would cross Python and
Bun; define the supported bridge and compare its cost with the duplication it
removes. Preserve the cabinet's settings transaction and recovery guarantees.

Do not merge provenance lockfiles merely because link mechanics become shared.
`skills-lock.json` and `.agents/.skill-lock.json` may describe different provenance
or installation scopes; the original suggestion to drop one needs independent
justification. Keep provider caches, bundled/system definitions, and managed
Claude roots under their existing owners.

## Benefits, effort, and risks

A demonstrated conflict could justify clearer ownership and consistent recovery.
Until then, the broad refactor should be deferred. Effort is moderate or uncertain,
with cross-language and recovery costs. Risks include weakening fresh preview
checks, treating a catalog profile as installed state, touching provider-owned
directories, or making Undo overwrite later changes.

## Acceptance criteria

- [ ] Record a disposable-target Apply -> restow -> Undo sequence with link and
  visibility-setting evidence and explicit expected behavior.
- [ ] Establish a reproducible unintended conflict, or record why the broad
  refactor is unnecessary and resolve the investigation accordingly.
- [ ] Distinguish exposure, selection, visibility, and actual fresh-session loading;
  do not claim restow reverses cabinet settings without supporting evidence.
- [ ] If extraction is selected, agree on one bounded ownership contract and a
  supported Python/Bun interface before changing either writer.
- [ ] Preserve explicit preview, reviewed Apply, durable Undo, source freshness,
  unrelated settings, unrelated local skills, and provider-managed folders.
- [ ] Preserve provenance records; assess lockfile consolidation independently.
- [ ] Run existing Stow and cabinet activation/Undo coverage appropriate to the
  selected scope; add only a regression for a demonstrated missing case and
  distinguish fixtures from live session discovery.
- [ ] Coordinate helper changes with candidate 01 and follow architecture-diagram
  rules only when documented ownership or validation relationships change.

## Source

- [Shared scope](../spec.md) and [full review notes](../review-notes.md).
- [Historical HTML report](../sources/2026-10-13-original-review.html), candidate 5;
  its selection-loss and lockfile claims are superseded above.
- [Existing cabinet design](../../skill-cabinet/spec.md) and
  [inventory issue](../../skill-cabinet/issues/03-versions-and-installed-inventory.md).
- [Cabinet instructions](../../../_experiments/skill-catalog/AGENTS.md).

## Comments

2026-10-13: Initially rated Worth exploring because the cabinet is experimental.
Reassessment downgraded the urgency after inspecting visibility-setting behavior.
The source-confirmed overlap is link creation and separate recovery records;
ordinary restow undoing selection was not demonstrated. Capture authorizes this
record, not a shared writer or live activation.
