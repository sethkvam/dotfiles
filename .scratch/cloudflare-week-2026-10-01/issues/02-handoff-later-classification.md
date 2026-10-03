# 02: Prepare a Later classification experiment handoff

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — strongest product follow-up
Owner: dotfiles handoff; Later owns implementation
Created: 2026-10-03
Depends on: Ticket 01; current Later architecture and classifier baseline

## Analysis

Existing categories and owner corrections create a useful evaluation target.
Clef can choose among a bounded category set, while the application's ownership
and persistence rules remain authoritative. An inexpensive classifier is useful
only if it reduces correction work and handles uncertainty visibly.

The research inspected Later documentation on 2026-10-01. Re-read the active
checkout before designing the integration; the current interface and classifier
may differ. Preserve the sole-writer boundary and the owner's current preferred
surface rather than adding a parallel UI or model coordinator.

## Action items

1. Identify the current classifier, category semantics, input projection,
   correction storage, and running/unavailable/error feedback.
2. Adapt the benchmark to a deliberately selected public corpus and the existing
   category vocabulary. Include multi-topic, unknown, duplicate, and weak cases.
3. Specify bounded outputs and an abstain/fallback result. Measure owner correction
   effort and useful coverage alongside model accuracy and cost.
4. Draft a small adapter experiment with explicit failure feedback and a return
   to the existing classifier. Retain the same writer and account boundaries.
5. Create the concrete implementation/evaluation ticket in Later when warranted;
   link it here, or record a defer decision based on the benchmark.

## Acceptance criteria

- [ ] The handoff names the current checkout, baseline, input fields, and writer.
- [ ] Cases cover abstention, classification mistakes, and correction preservation.
- [ ] The proposal preserves private notes, Messages, local text, and reading history.
- [ ] Provider failure and asynchronous work have explicit visible states.
- [ ] An owning-repository ticket or documented defer decision completes this handoff.

## Sources

- [Thread project-fit analysis](../research.md) and [benchmark ticket](01-benchmark-clef-decisions.md).
- [Clef launch](https://blog.cloudflare.com/clef-decision-models/).

## Comments
