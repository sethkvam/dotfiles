# 03: Carry one update candidate representation through bupd

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Created: 2026-10-13
Source: Architecture review candidate 3 and subsequent detailed reassessment.
Blocked by: None recorded; agree on a bounded representation before implementation.

## Problem and intended outcome

Carry each discovered update's identity and execution facts through review,
selection, and application without reconstructing them in several places.
Preserve the current terminal flow and source-specific package-manager behavior.

The approximately 600-line updater scans Homebrew, Oh My Zsh, mise, and Bun.
Source-specific files have different column layouts. They become six-column
review rows: source, name, current, latest, note, and stable ID. The real apply
path rereads source-specific candidate files and rebuilds the selected IDs;
the demo path instead iterates the common rows.

This is a maintenance opportunity, not a verified selection mismatch. For
example, formula versus cask affects the Homebrew ID, command arguments, and
terminal behavior; mise's bump-versus-keep distinction preserves pins versus
channels such as `lts`. Losing these facts in a refactor would change behavior.

## Evidence

- [_scripts/bupd-updates.sh](../../../_scripts/bupd-updates.sh): `scan_tools`,
  `scan_brew`, and `scan_omz` discover updates; the merge builds review rows;
  real apply reconstructs `brew:<kind>:<name>`, `mise:<name>`, and `bun:<name>`.
- The updater already provides real and synthetic demo scan implementations.
  These are concrete variation points; a plugin registry is unnecessary.
- The Bun manifest parser appears in both the updater and
  [_scripts/bun-global-install.sh](../../../_scripts/bun-global-install.sh).
  Their runtime invocation and manifest override behavior differ. Some
  differences may be intentional; distinguish policy drift from execution context.
- [_scripts/test-bupd-updates.py](../../../_scripts/test-bupd-updates.py) already
  exercises terminal behavior with fake package managers and PTY interaction.
- [bun-global-packages.txt](../../../STOWED/npm/bun-global-packages.txt) owns exact
  pins. At reassessment it has no `trust`-marked packages, while the parser and
  installer deliberately retain support for reviewed exceptions.

## Proposed bounded change

Define one internal candidate representation carrying stable ID, source, name,
current/latest values, and the source-specific execution facts. Simple shell
functions can discover and apply those candidates. The common flow handles
selection, approval, progress, logs, notes, and summaries.

Keep formula/cask kind, mise bump/keep mode, and Bun pin information available
without reparsing display text. Share Bun manifest validation only if a small
supported mechanism simplifies both scripts; do not force restoration and
updating into identical runtime behavior.

Prefer staged changes: first remove duplicated candidate identity handling,
then reassess parser sharing. Keep the existing language and known four sources;
avoid a package-manager framework or a rewrite for hypothetical integrations.

## Preserved behavior and correction

Collect approvals before executing updates. Preserve noninteractive inspection,
manual-review holds, channel semantics, terminal access for casks, progress and
elapsed times, failure handling, notes, private logs, and the successful-update
marker used for shell reload. Save a Bun pin only after its install succeeds.

The original report called a `trust` path dead or unused. That is insufficient
grounds to remove the policy: current absence of marked packages does not make
support for deliberate lifecycle-script exceptions invalid. Keep exact-version
review and trust semantics explicit. The manifest parser is duplicated; trust
handling should be simplified only after its intended behavior is established.

## Benefits, effort, and risks

Benefits are one authoritative identity per candidate, consistent real/demo
behavior, and fewer edits for a known source change. A bounded refactor is
moderate effort. Regression risk is material because application runs update
commands and can change tracked pins. Fake-manager and PTY evidence verifies
control flow, not actual upgrades or host package compatibility.

## Acceptance criteria

- [ ] Record the candidate fields and preserve all source-specific execution facts.
- [ ] Use stable candidate IDs consistently across display, selection, and apply;
  do not reconstruct identities from user-facing text.
- [ ] Preserve approval ordering, empty/no selection, cancellation, unknown-choice
  rejection, source failures, progress, notes, and final result reporting.
- [ ] Preserve Homebrew formula/cask commands, mise pin/channel behavior, exact Bun
  installs, manual trust review, and pin writes only after successful installation.
- [ ] Decide whether a shared Bun parser reduces real duplication; document
  intentional runtime or override differences instead of hiding them.
- [ ] Run existing bupd fixture/PTY coverage and relevant shell checks, adding
  targeted regressions only for changed selection or failure paths. Record timings
  and separately identify any live update evidence.
- [ ] Assess the architecture overview only if source or validation ownership changes.

## Source

- [Shared scope](../spec.md) and [full review notes](../review-notes.md).
- [Historical HTML report](../sources/2026-10-13-original-review.html), candidate 3.
- [Bun add documentation](https://bun.sh/docs/pm/cli/add) and
  [lifecycle-script documentation](https://bun.sh/docs/pm/lifecycle); recheck
  compatibility with the tracked runtime before implementation.

## Comments

2026-10-13: Initially rated Strong. Reassessment recommends a bounded version
after candidate 02, with no demonstrated ID bug claimed and no automatic removal
of trust support. Discovery, approval, and application policies remain authoritative.
