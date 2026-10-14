# 04: Evaluate explicit watcher dependencies for lifecycle tests

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Created: 2026-10-13
Source: Architecture review candidate 4 and subsequent detailed reassessment.
Blocked by: None recorded; confirm maintenance pain before an optional refactor.

## Problem and intended outcome

Optional maintenance work: let lifecycle tests provide controlled watcher inputs
and observe notifications through a small explicit interface. Preserve the
watcher's existing behavior and the useful pure parsing and transition functions.

`check_once()` chooses the two meter readers, fetches announcements and forecasts,
uses the clock, locates state, and delivers notifications through internal module
functions. Tests replace those globals to isolate network, credential, clock,
notification, and filesystem effects. The suite contains 47 `mock.patch` calls;
the shared lifecycle setup replaces roughly ten internal dependencies when
counting environment and stream capture. The count is supporting evidence, not
proof that a refactor is necessary or that every patch should disappear.

## Evidence and concrete scenario

- [codex_limit_watch.py](../../../STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py)
  hardwires dependencies in `check_once()`. Existing helpers already parse usage,
  detect resets, normalize forecasts, and manage notification decisions.
- [_scripts/test-codex-limit-watch.py](../../../_scripts/test-codex-limit-watch.py)
  patches meter readers, feed fetching, ntfy configuration and publishing,
  macOS notification delivery, time, state-directory environment, and streams.
- A test should be able to advance from 1,900 to 2,000 seconds and inspect the
  resulting alert without real sleeping. Another should make one provider fail
  while proving the other still progresses.
- [ai_credits.py](../../../STOWED/ai-credits/.local/lib/ai-credits/ai_credits.py)
  provides examples of explicit `Paths`, calculation functions accepting time,
  and `maybe_notify()` accepting a notifier. `CreditApplication` still creates
  and invokes some dependencies internally; it is not a fully injected template.

## Proposed bounded change and alternatives

Consider supplying readers, notification delivery, a clock, and state location
to the watcher entry interface. Production builds the real dependencies;
tests pass controlled readers, fixed time, a temporary directory, and a recorder.
Cover announcement/forecast fetching as needed through the same small internal
seams, rather than replacing arbitrary globals.

The initial sketch was a watcher object with `check()` and real/fake adapters.
A small function argument set or context record may suffice. Retain pure helpers
and keep the implementation in its existing module unless splitting it brings
demonstrated locality. Do not add a dependency-injection framework, merge this
watcher with ai-credits, or create interfaces for things that do not vary.

Keeping the current tests is a valid outcome if their maintenance cost remains
low. This is testability work, not an observed user-facing failure.

## Benefits, effort, and risks

Benefits are simpler fixture setup, deterministic scenarios, and less coupling
to internal names. Effort is moderate and value depends on ongoing maintenance.
Risks include duplicate alerts, changed timing/backoff, credential or reader
behavior changes, and disrupted recovery. Preserve single-instance locking,
provider isolation, baselines, queue persistence before delivery, retry behavior,
freshness checks, and the rule that the watcher does not redeem reset grants.

## Acceptance criteria

- [ ] Identify actual maintenance friction and decide whether to retain or change
  the interface; mark this work optional until its benefit is established.
- [ ] If selected, production and lifecycle tests use the same small interface
  with explicit varying dependencies and disposable state.
- [ ] Exercise deterministic timing, one-provider failure, notification failure,
  queued retries, and repeat checks without duplicate alerts through existing
  regression scenarios, adding only missing meaningful coverage.
- [ ] Preserve lock, state format, save-before-delivery ordering, reset detection,
  backoff, announcement/forecast labeling, and credential/notification behavior.
- [ ] Reduce global patching where the new interface provides genuine control;
  retain lower-level adapter tests and pure-function tests where appropriate.
- [ ] Run `python3 -B _scripts/test-codex-limit-watch.py`; report timings and
  distinguish fixture proof from live provider, LaunchAgent, or delivery proof.
- [ ] Keep installer ownership separate from candidate 01 and assess diagrams
  only if documented relationships change.

## Source

- [Shared scope](../spec.md) and [full review notes](../review-notes.md).
- [Historical HTML report](../sources/2026-10-13-original-review.html), candidate 4.
- [Watcher operator documentation](../../../_docs/codex-limit-watch.md).

## Comments

2026-10-13: Initially rated Worth exploring. Reassessment keeps it optional and
clarifies the ai-credits comparison: explicit paths and some function dependencies
are useful examples, not evidence of complete injection in that application.
