# 02: Consolidate metadata for host-owned settings

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Created: 2026-10-13
Source: Architecture review candidate 2 and subsequent detailed reassessment.
Blocked by: None recorded; preserve ADR-0003 and settle optional hooks scope during triage.

## Problem and intended outcome

Describe host-owned configuration files consistently across seeding, legacy-link
migration, drift reporting, and preservation checks. Adding a new host-owned file
should have an explicit policy whose protections can be verified together.

The local-config helper already has a `FILES` table of destinations, optional
legacy sources, and optional seeds. The drift checker independently lists the
two configurations it compares and their ignored keys. Tests classify tracked,
host-owned, and local files separately, while Stow and Git ignore rules protect
them elsewhere. Those lists have different purposes, but no systematic check
currently establishes their agreement.

A concrete failure to prevent: a migration correctly detaches a legacy link,
but a missing Stow ignore rule allows a future restow to link the file back into
the checkout. The review identified this as a risk, not a reproduced new defect.

## Evidence and existing decision

- [_scripts/local-config.py](../../../_scripts/local-config.py) owns `FILES`,
  folded-parent checks, one-time missing-file seeding, preserved legacy content,
  backups, and safe replacement behavior.
- [_scripts/local-config-drift-check.py](../../../_scripts/local-config-drift-check.py)
  owns `CONFIGS`; reasoning effort and the Claude schema URL are intentionally
  excluded from comparison. It is read-only and compares seed settings only.
- [_scripts/test-local-config.py](../../../_scripts/test-local-config.py) has
  separate `TRACKED`, `HOST`, and `LOCAL` classifications.
- [agents](../../../STOWED/agents/.stow-local-ignore),
  [git](../../../STOWED/git/.stow-local-ignore), and
  [zsh](../../../STOWED/zsh/.stow-local-ignore) package ignore files protect
  particular destinations; [.gitignore](../../../.gitignore) addresses tracking.
- [ADR-0003](../../../docs/adr/0003-host-owned-codex-base-config.md) is accepted:
  live Codex base settings are host-owned, missing settings are seeded once,
  migration preserves content, and drift does not trigger automatic merging.

## Proposed bounded change

Evaluate a small shared metadata table with destination, optional seed, optional
legacy source, and optional drift-check exclusions. Migration and drift checking
read the relevant fields. A behavioral check verifies that Stow preserves known
host-owned destinations; a tracking-policy check covers the applicable Git rules.

Keep explicit independent expectations for important ownership behavior in
tests. Deriving every expected result from the same table could make an erroneous
row validate itself. Do not require every host file to have a seed or participate
in drift checking, and do not build a general configuration-management system.

The original proposal also suggested moving repeated folded-parent and backup
helpers into the module. Verify actual duplication and common semantics before
sharing them with installers or activation recovery code. Separate owners may
legitimately require different behavior.

## Separate hooks ownership question

`STOWED/agents/.codex/hooks.json` remains tracked and Stow-linked, and its source
contains absolute user paths and app-specific commands. Decide whether it is a
portable reviewed input or host-owned state. Source contents alone do not prove
which application writes it. Any migration is an additional behavior decision,
with preservation and backup requirements, rather than an automatic side effect
of extracting metadata. Reopen or extend an ADR explicitly if needed.

## Benefits, effort, and risks

This has the clearest follow-up value after the focused Stow fixes: better
locality and verifiable consistency for an existing ownership policy. Effort is
moderate. The material risks are overwriting deliberate host preferences,
weakening backups, accidentally treating drift as an instruction to apply, or
publishing host-specific state. A metadata-only change should preserve all
existing outcomes.

## Acceptance criteria

- [ ] Agree on the minimal metadata fields and record which consumers use them.
- [ ] Preserve one-time seeding, existing regular files, legacy-link content and
  backups, unrelated symlink rejection, and folded-parent protection.
- [ ] Preserve read-only seed-leaf comparison, intentional exclusions, hidden
  values by default, and existing drift-check result semantics.
- [ ] Verify Stow and Git protection for relevant host-owned destinations using
  independent known-file expectations as well as shared metadata coverage.
- [ ] Record a hooks ownership decision, or explicitly leave it as a separate
  follow-up with no implicit migration in this change.
- [ ] Run the local-config, local-config-drift-check, and Stow tests appropriate
  to the implementation; record timings and distinguish fixtures from host proof.
- [ ] Assess the architecture overview only for changed documented relationships.

## Source

- [Shared scope](../spec.md) and [full review notes](../review-notes.md).
- [Historical HTML report](../sources/2026-10-13-original-review.html), candidate 2.
- [Claude settings seed issue](../../claude-setup/issues/01-claude-settings-seed.md).

## Comments

2026-10-13: Initially rated Strong. Reassessment recommends this ahead of the
remaining structural proposals. The original "six lists" wording means related
policy representations, not six identical lists that every file must join.
The table, helper extraction, and hooks migration remain proposals for triage.
