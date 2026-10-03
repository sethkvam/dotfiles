# 01: Benchmark Clef on one bounded decision task

Category: enhancement
Status: needs-triage
State: open
Priority: P1 — first experiment
Owner: dotfiles evaluation; selected product owns any integration
Created: 2026-10-03
Depends on: Workload selection and a bounded evaluation budget

## Analysis

Clef is the strongest candidate because existing projects already need bounded
decisions. The 2026-10-01 review found Apache-2.0 weights, typed choices, vision,
and Jev-compatible APIs. Hosted input pricing was $0.09/M tokens for the 9B
Clef-flash and $0.24/M for the 27B Clef. Published local flash examples used an
H200 GPU; practical CPU performance remains unknown. Fine-tuning initially
requires Cloudflare's engineers; self-service training is future work.

The opportunity is an improved decision workflow. Schema-valid output alone
does not establish correctness. Start with Later categories or fictional drift
fixtures; keep the parser's offline feasibility question separate.

## Action items

1. Select one task and define its finite outputs, abstention option, and mistake
   costs. Identify the actual deployed baseline before choosing comparators.
2. Label 100–200 public or fictional examples, with an untouched held-out subset.
   Record ambiguity, source provenance, and the reason for each expected answer.
3. Set acceptable quality, severe-error, coverage, latency, and cost thresholds
   before scoring. Include repeated or ambiguous cases where instability matters.
4. Run deterministic rules, the existing relevant model path, Clef-flash, and
   Clef on identical cases when feasible. Pin model/API versions and settings.
5. Record accuracy on answered cases, abstention coverage, per-class mistakes,
   invalid output/fallback behavior, p50/p95 latency, and total cost per success.
6. Inspect disagreements and estimate correction effort. Choose adopt, defer,
   or reject; produce only the justified project handoff in tickets 02–04.

## Acceptance criteria

- [ ] A reproducible case set, label guide, held-out split, and named baseline exist.
- [ ] Thresholds precede the scored run; every compared candidate has a result or
      an explicit feasibility limitation.
- [ ] Results distinguish typed-output validity, task correctness, and coverage.
- [ ] The report records elapsed runtime, actual costs, failures, and maintenance effort.
- [ ] The conclusion identifies a measurable improvement or documents why to defer.
- [ ] Any proposed integration has an owning-repository destination and rollback path.

## Boundaries

Use a small runner or existing evaluation facility. No fine-tuning platform,
production migration, private-data upload, or CPU suitability claim is required.
The initial sample is screening evidence, not broad accuracy proof.

## Sources

- [Thread research](../research.md) and [shared evaluation decisions](../spec.md).
- [Clef launch](https://blog.cloudflare.com/clef-decision-models/).
- [Clef docs](https://developers.cloudflare.com/workers-ai/models/clef/) and
  [flash docs](https://developers.cloudflare.com/workers-ai/models/clef-flash/).
- [Flash model card](https://huggingface.co/Cloudflare/clef-flash).

## Comments
