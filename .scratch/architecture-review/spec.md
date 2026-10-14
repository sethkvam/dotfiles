# Architecture review follow-ups

Date: 2026-10-13
Scope: Capture and triage five repository maintenance proposals.
Source: Architecture-review conversation and its detailed reassessment.

## Intended outcome

Concentrate repeated installation, settings, update, and testing knowledge where
it demonstrably reduces maintenance work. Choose the smallest change that solves
an observed problem. This document records proposals and review constraints;
creating the tracker items does not adopt their architecture or authorize live
host changes.

The [review notes](review-notes.md) retain the original scope, verified evidence,
corrections, and limitations. The five numbered issue files preserve the original
candidate IDs. Their `Status:` and `State:` fields are authoritative; this spec
and the README are not a second progress ledger.

## Existing decisions and constraints

- Preserve [ADR-0003](../../docs/adr/0003-host-owned-codex-base-config.md): seed
  missing local settings once, preserve existing host files, back up legacy-link
  migrations, and report seed drift without applying it automatically.
- Keep GNU Stow as the link manager and use its supported ignore and
  `--no-folding` behavior. A package's installation owner must remain explicit.
- Keep the watcher installer responsible for its durable copies and LaunchAgent
  lifecycle unless a separately reviewed change establishes a better owner.
- Preserve bupd's approval-before-application flow, channel semantics, exact
  Bun pins, reviewed lifecycle-script exceptions, failure reporting, and logs.
- Keep skill activation local, with explicit preview, reviewed Apply, durable
  Undo, fresh ownership checks, and preservation of unrelated settings and
  provider-managed skill folders. See the existing
  [cabinet design](../skill-cabinet/spec.md).
- Skill inventory, filesystem exposure, profile selection, and successful loading
  in a fresh agent session are separate facts. Fixture evidence cannot certify
  live host installation, provider authentication, or client discovery.
- Prefer existing libraries and supported extension points. Introduce no general
  plugin framework, universal provisioning engine, or dependency container for
  these known cases without demonstrated need.
- Keep tests proportional to behavior risk. Use existing suites and add targeted
  regression coverage only for a concrete gap.

## Suggested sequence and relationships

The original review recommended candidate 01 first because two defects were
confirmed. Those focused fixes are now present in commit
`f441f9b055d56b44e3f5bcb76786329af0aed73a`; the structural proposal remains separate.

The reassessment recommends **02, followed by a bounded version of 03**. Keep 01
focused on installation friction, consider 04 when watcher maintenance warrants
it, and require a reproducible conflict before expanding 05. This is an agent
recommendation for triage, not an owner-selected execution priority.

- 01 and 02 share Stow validation concerns. A large package table is not a
  prerequisite for host-owned-file preservation tests.
- 03 is independent of the settings and skill proposals.
- 04 changes watcher test seams; it does not require changing watcher installation
  ownership under 01.
- 05 overlaps the Stow helper in 01. Agree on ownership before extracting link
  mechanics, and avoid independent refactors of the same helper.
- Existing [Stow setup work](../stow-setup/README.md),
  [Claude seed work](../claude-setup/issues/01-claude-settings-seed.md), and
  [cabinet inventory work](../skill-cabinet/issues/03-versions-and-installed-inventory.md)
  remain separate records. Coordinate overlapping scope during triage.

## Implementation and validation expectations

Reinspect the active checkout, relevant official documentation, installed tool
versions, and existing tests before implementing any selected proposal. Record
the agreed interface and changes in its issue. Keep ownership and recovery
behavior visible; do not infer live deployment from static or fixture results.

Update [_docs/architecture/system-overview.md](../../_docs/architecture/system-overview.md)
only when an implementation changes a package boundary, provisioning path,
managed target, or validation relationship. Validate a changed diagram with
`bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md`.
This tracker capture changes none of those relationships.
