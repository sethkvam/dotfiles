# Claude setup specification

Standing decisions imported from the existing checklist. These are constraints,
not unchecked implementation work. Task progress lives in `issues/`.

## Standing decision 21

Legacy ID: TODO 21
Original status: Ongoing decision

- **Group:** Keep these decisions

- ~~Use Claude for second opinions and explicitly selected experiments.~~
- Revised 2026-10-05: Claude Code is the main agent. Codex provides second
  opinions and explicitly selected experiments.

## Standing decision 22

Legacy ID: TODO 22
Original status: Ongoing decision

- **Group:** Keep these decisions

- Keep one shared safety script. The source review reported that the simpler Claude Git guard still had the previously identified parsing and matching gaps, and those files were unchanged by the reviewed commits.

## Standing decision 23

Legacy ID: TODO 23
Original status: Ongoing decision

- **Group:** Keep these decisions

- The source checklist records that the tracked seed specifies `gpt-6.1-sol` with high reasoning for new installations. Existing host settings remain authoritative; named profiles remain shared.

Ownership decision: [ADR 0003](../../docs/adr/0003-host-owned-codex-base-config.md).

## Standing decision 24

Legacy ID: TODO 24
Original status: Ongoing decision

- **Group:** Keep these decisions

- Share durable instructions and repository documents first. Introduce memory transfer only for a defined need.

## Standing decision 25

Legacy ID: TODO 25
Original status: Ongoing decision

- **Group:** Keep these decisions

- Seed changes affect future installations. If Claude drift reporting becomes useful, extend the existing approach to selected stable keys without automatically overwriting local choices.
