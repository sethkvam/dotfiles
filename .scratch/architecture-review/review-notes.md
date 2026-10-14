# Architecture review notes and corrections

Review date: 2026-10-13 (America/Los_Angeles)
Capture date: 2026-10-13
Capture baseline: `f441f9b055d56b44e3f5bcb76786329af0aed73a`
Branch: `improve-codebase-architecture`

These notes preserve the user-facing review, detailed reassessment, supporting
evidence, and limitations. The issues are canonical for current triage and
acceptance criteria; the [spec](spec.md) carries shared constraints. All five
proposals remain subject to triage. The user requested tracker capture, not
implementation of the proposed refactors.

## Source chain

- Original architecture review invoked as `$improve-codebase-architecture`.
  The original assistant scoped the last 150 commits and used one exploration
  agent, then checked its main claims against source and a focused test run.
- Original T3 thread: `165402c7-c046-4019-936f-b34db413d54f`.
- Handoff thread: `156f9281-40d4-402b-b195-34026e8101e4`.
- Original report:
  [2026-10-13-original-review.html](sources/2026-10-13-original-review.html),
  copied without modification from
  `/tmp/claude-501/architecture-review-20261013-193703.html` so its complete
  diagrams, file references, before/after sketches, and original claims survive
  temporary-directory cleanup.
- Subsequent user request: "Tell me more detail about each of the 5 items."
  The reassessment inspected current source, the original report, ADR-0003,
  related tracker records, and official Stow and Bun documentation.
- Capture request: "Add tracker items for these along with all of your notes."

The original report is historical evidence, not a current implementation plan.
Its outdated assertions are explicitly corrected below and in each affected
issue. The diagrams show proposals; they do not prove working automation.

## Original scope and findings

Hot spots were `_scripts/`, `STOWED/agents`, bupd, the limit watcher, and the
experimental skill cabinet. The original report rated candidates 01, 02, and 03
Strong, and 04 and 05 Worth exploring. It recommended 01 first because all setup
paths use the Stow runner and two related defects had been confirmed.

The two original defects were:

1. Three of eight local-config tests failed because their fake checkout copied
   `stowfile.sh` without `link-agent-skills.py`, a dependency introduced in commit
   `725a7765`. The historical suite took 0.556s (reported as roughly 1s).
2. `~/skills-lock.json`, `~/.agents/.skill-lock.json`, and
   `~/.agents/skills-readme.md` were reported linked into the home directory
   because the agents package did not exclude checkout-only metadata.

The original assistant reported that all four Mermaid diagrams parsed, but did
not see the entire HTML page rendered. Opening the report failed with
`NSOSStatusErrorDomain Code=-10827` and `kLSNoExecutableErr`. The historical reply
attributed this to the sandbox; the recorded error alone does not establish that
cause. Do not present parsing or file creation as visual verification.

## Current source changes and focused test evidence

Commit `f441f9b055d56b44e3f5bcb76786329af0aed73a`, "Keep skill metadata in the
checkout during Stow operations", changes three files:

- `STOWED/agents/.stow-local-ignore`: excludes all three checkout-only paths.
- `_scripts/test-local-config.py`: includes the skill helper in its fake checkout.
- `_scripts/test-stowfile.py`: verifies metadata stays in the checkout and
  pre-existing host files survive install, restow, and delete operations.

The earlier detail turn observed these as worktree fixes. At capture they are
committed in the current baseline, and the worktree started clean.

Focused reassessment results:

- `python3 -B _scripts/test-local-config.py`: 8 tests, passed, 0.826s.
- `python3 -B _scripts/test-stowfile.py`: 15 tests, passed, 2.190s.

The runs were independent and used disposable homes/checkouts. They validate
fixture and preservation behavior, not a fresh audit or cleanup of the real
home directory. No full repository suite, real package upgrade, live provider
read, LaunchAgent exercise, notification delivery, or fresh client skill-loading
verification was performed for this reassessment. No proposed structural
refactor was implemented by the detail or tracker-capture work.

## Candidate 01 notes

Original sketch: one package table with name -> stow/copy/skip, per-package extra
ignores, and post-steps; a `--repo` option; shared installer inputs; tests crossing
the real runner interface instead of copying its dependency graph. Intended gains
were fewer scattered installation decisions, common ignore policy, and locality
when adding a package.

Reassessment: the package array is already owned by one runner. "Five places"
means installation knowledge, not identical package tables. Skill directory
exposure, package ignore rules, and durable watcher copying have different
responsibilities. A universal table risks making a 54-line runner harder to
understand. Keep the focused defect fixes and consider a narrow fixture or
ownership improvement only when it reduces observed maintenance.

The watcher installer intentionally creates regular files so removal of a
temporary checkout does not break the service. Ordinary restow should not
silently acquire service lifecycle duties. `--repo` is optional, and its meaning
must distinguish fixture data from the actual helper implementation. Do not
consolidate Stow ignore lists based on assumed additive semantics.

See [issue 01](issues/01-stow-installation-ownership.md) for options, risks, and
acceptance criteria. Its completed defect history is not pending refactor work.

## Candidate 02 notes

Original sketch: local-config owns a table with destination, seed, legacy source,
and drift-check ignored keys; seeding, migration, drift checking, and preservation
checks use it. Initial benefits included replacing the separate `CONFIGS` list,
reducing repeated test classification, and verifying Stow/Git ignore coverage.
The original report also proposed sharing folded-parent and backup helpers.

Reassessment: related lists deliberately cover different sets of files. Verify
their agreement where it matters rather than making every file participate in
all operations. Independent known-file expectations should survive in tests so
an incorrect row cannot certify itself. Helper similarity is not enough to
unify different recovery owners; inspect common semantics first.

Preserve ADR-0003's host ownership, one-time seeding, deliberate local settings,
full migration backups, and read-only drift reporting. No automatic settings
merge is proposed. The example risk is detaching a local file but later linking
it back through a missing Stow ignore; that scenario was not newly reproduced.

`hooks.json` currently contains absolute user paths and app-specific commands
while remaining tracked and linked. The original report asserted that the app
writes those paths. The reassessment directly confirmed source contents, not
writer provenance. Hooks ownership is a separate decision and possible migration.

See [issue 02](issues/02-host-owned-settings-metadata.md). This now has the clearest
follow-up value, with moderate effort and preservation/privacy risks if scope grows.

## Candidate 03 notes

Original sketch: make update sources return one row interface so scan, review,
and apply use consistent identities; use real/demo source functions; share the
Bun manifest parser. The report noted several TSV layouts, apply-time ID
reconstruction, differing runtime invocation, and a manifest override present in
the installer but not the updater.

Reassessment: no selected-ID mismatch was demonstrated. Keep source-specific
facts such as Homebrew formula/cask, mise bump/keep mode, and Bun exact pin;
carry them through a common candidate representation rather than reconstructing
them from display text. Simple shell functions for the known sources should
suffice. Parser validation can be shared without making restoration and updating
identical. A framework or language rewrite is not justified.

The original "dead trust path" wording was too strong. The current manifest has
no trusted entries, but the parser supports deliberate postinstall exceptions.
Retain that policy until an independent decision changes it. Preserve approvals
before updates, manual review, channels, exact pins, cask terminal access,
progress and timing, failure handling, notes/logs, reload marker, and pin writes
only after successful installation. PTY and fake-manager evidence does not prove
actual package upgrade compatibility.

See [issue 03](issues/03-bupd-update-candidates.md). A bounded version is recommended
after 02; effort and regression risk are moderate.

## Candidate 04 notes

Original sketch: a watcher constructed with sources, notifier, clock, and state
directory; production builds real adapters and tests supply fakes. The reported
motivation was roughly ten patched internals and 47 `mock.patch` calls.

Reassessment: source inspection supports the global-dependency coupling and
patch count, but the count alone does not justify a redesign. Existing pure
parsers and transition helpers already have useful interfaces. A small function
argument set or context may be enough; no dependency framework or module split
is required. Retaining the current tests is reasonable if maintenance is cheap.

The ai-credits analogy is partial: `Paths`, time-accepting calculations, and
`maybe_notify(..., notifier=...)` are useful examples, while `CreditApplication`
still builds/invokes dependencies itself. Do not describe it as fully injected.
Example scenarios are deterministic time advancement and a provider failure
that leaves the other provider progressing. Preserve locks, baselines, queue
persistence before delivery, retry/backoff, freshness, and no grant redemption.

See [issue 04](issues/04-watcher-test-dependencies.md). This is optional testability
work with moderate effort, not an observed user-facing watcher defect.

## Candidate 05 notes

Original sketch: one skill-exposure module owns discovery, link/unlink mechanics,
and backup/recovery records; Stow and cabinet call it. The report contrasted
immediate `SKILL.md` folders with recursive discovery and suggested eliminating
one lockfile. It claimed a later Stow run undoes cabinet changes.

Reassessment corrected the selection-loss claim. Cabinet deselection writes
visibility settings; helper restow manages directory links and does not rewrite
those settings. No evidence established ordinary restow reversing selection.
The source-confirmed overlap is link creation into some of the same folders and
separate recovery records. Possible source-path/name collisions and stale-Undo
refusals remain hypotheses; safe refusal is not lost selection or data loss.

First reproduce Apply -> restow -> Undo in disposable targets, inspect links and
settings, and classify expected stale-state refusal. If a real conflict emerges,
compare a narrow ownership contract with a shared inventory/link implementation.
The Python/Bun bridge and recovery transaction cost may outweigh duplication.
Keep reviewed preview/Apply, durable Undo, unrelated settings and local skills,
and external provider-managed roots. Inventory/exposure is not fresh-session
loading proof. Lockfiles preserve potentially different provenance/scope and
should not be deleted merely to centralize link ownership.

See [issue 05](issues/05-skill-link-ownership.md). Defer the broad refactor pending
concrete conflict evidence; implementation effort remains moderate or uncertain.

## Revised recommendation and official references

Recommended sequence: 02, then a bounded 03. Keep 01 tied to demonstrated
installation friction, consider 04 when watcher tests become costly to maintain,
and require a reproducible unintended conflict before expanding 05. This is a
review recommendation, not adopted execution authority.

- [GNU Stow manual](https://www.gnu.org/software/stow/manual/stow.html): supported
  ignore lists and `--no-folding`; observed local version was 2.4.1, matching the
  manual. One attempt to open a specific ignore-list subpage timed out; the main
  official manual/search result supplied the referenced behavior.
- [Bun add](https://bun.sh/docs/pm/cli/add) and
  [Bun lifecycle scripts](https://bun.sh/docs/pm/lifecycle): exact/global install
  options and deliberate lifecycle-script trust. The tracked Bun runtime at
  reassessment was 1.4.3. Recheck documentation/version compatibility when a
  selected implementation uses these commands.

The tracker records preserve the full original report as well as the corrected
analysis so future work can distinguish observation, hypothesis, and proposal.
