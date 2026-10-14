# 01: Clarify package installation ownership and simplify Stow fixtures

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Created: 2026-10-13
Source: Architecture review candidate 1 and subsequent detailed reassessment.
Blocked by: None recorded; agree on the smallest useful scope during triage.

## Problem and intended outcome

Make each package's installation owner clear and reduce the need for fixture
checkouts to reproduce the runner's implementation dependencies. The runner
already offers a small interface for stow, restow, deletion, simulation, and
target selection. It runs skill ownership preflight, invokes Stow, and then
exposes complete skill directories through a helper.

Installation knowledge is distributed across the package array, CLI ignore
expression, package-local ignore files, skill-link helper, watcher installer,
and fixture setup. The original phrase "five places" described that knowledge;
it did not identify five identical copies of the package array.

## Evidence and completed defect fixes

- [_scripts/stowfile.sh](../../../_scripts/stowfile.sh) selects the linked
  packages, uses `--no-folding`, excludes Python artifacts, and calls
  `link-agent-skills.py` before and after Stow. It is currently 54 lines.
- [_scripts/install-codex-limit-watch.py](../../../_scripts/install-codex-limit-watch.py)
  separately owns three durable watcher files and LaunchAgent management. Those
  copies intentionally survive removal of a temporary source worktree.
- The original local-config fixture copied the runner without its skill helper.
  Three of eight tests failed because the helper was missing from the fake
  checkout. That was fixture drift, not evidence that the live runner was broken.
- Missing agents ignore rules allowed `skills-lock.json`,
  `.agents/.skill-lock.json`, and `.agents/skills-readme.md` to be linked into the
  home directory. These are repository metadata and documentation.
- Commit `f441f9b055d56b44e3f5bcb76786329af0aed73a` adds the missing ignore rules,
  copies the helper in the fixture, and adds preservation regression coverage.
  The reassessment passed 8 local-config tests in 0.826s and 15 Stow tests in
  2.190s. These are disposable-target results, not a fresh live-home audit.

The two defects above are completed source changes, not unchecked work in this
enhancement. This ticket remains open for deciding whether further structural
work is useful.

## Options and recommended scope

1. Retain the focused fixes and current runner if no additional friction emerges.
2. Make installation ownership explicit and improve fixture construction only
   where repeated maintenance is demonstrated. A `--repo` input is one possible
   way to supply disposable package data while running the actual implementation.
   Define source-data versus helper-code lookup clearly before adding it.
3. The initial broader proposal was a package table containing stow/copy/skip
   modes, extra ignores, and post-steps, shared with the watcher installer.
   Reassess its value: these responsibilities differ legitimately, and such a
   table could become a universal provisioning engine.

Prefer option 1 or a bounded option 2. Retain supported Stow behavior and the
separate watcher installer. Changing ordinary restow into a service installation
or LaunchAgent reload requires its own reviewed scope.

## Benefits, effort, and risks

Benefits are clearer ownership and less fixture drift. Narrow changes should be
small. The principal risk is expanding a simple runner into a framework or
accidentally changing copy-versus-link ownership, delete behavior, or preflight
ordering. Per-package ignore lists and the command-line ignore expression have
distinct Stow semantics; do not assume they are a single additive list.

## Acceptance criteria

- [ ] Record the remaining concrete maintenance problem and choose retain-as-is
  or a bounded change; document why a shared table or `--repo` input earns its cost.
- [ ] Make package ownership discoverable while preserving the watcher
  installer's durable-copy and LaunchAgent responsibilities.
- [ ] If fixtures change, exercise the real implementation against disposable
  inputs without depending on a manually copied helper dependency graph.
- [ ] Preserve simulation, idempotent restow, conflict preflight, unrelated host
  files and skills, installer-managed watcher files, and scoped deletion using
  existing tests plus targeted additions only where coverage is missing.
- [ ] Run `python3 -B _scripts/test-stowfile.py` and
  `python3 -B _scripts/test-local-config.py`; record timings and evidence scope.
- [ ] Update the architecture overview only if implementation alters a documented
  provisioning or validation relationship, following the shared spec.

## Source

- [Shared scope](../spec.md) and [full review notes](../review-notes.md).
- [Historical HTML report](../sources/2026-10-13-original-review.html), candidate 1.
- [Existing Stow setup issues](../../stow-setup/README.md).
- [GNU Stow manual](https://www.gnu.org/software/stow/manual/stow.html), matching
  the observed Stow 2.4.1 version at reassessment.

## Comments

2026-10-13: Initially rated Strong and recommended first because two defects were
confirmed. Reassessment separated their completed fixes from the larger package
table proposal and recommended keeping this follow-up narrow. Tracker capture
does not adopt the larger design or mark the enhancement ready for execution.
