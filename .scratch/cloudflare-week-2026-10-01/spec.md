# Cloudflare release evaluation and project handoffs

Captured: 2026-10-03
Research window: 2026-09-25 through 2026-10-01, Pacific time
Research reviewed: 2026-10-01
Owner: dotfiles tooling evaluation; project changes belong to their owning repositories

## Purpose

Turn the thread's review of 38 Cloudflare posts into bounded experiments and
actionable handoffs. The intended advantage is better evaluation cases,
accumulated corrections, reliable workflows, and easier customer integration.
Access to the same infrastructure does not establish a competitive advantage.

The user requested detailed todos from the analysis and publication to `master`.
This capture records proposed work. It does not implement the proposals or
establish that a service performs well on the owner's workloads.

## Evidence and scope

[Research](research.md) preserves the complete inventory, source links, project
fit assessment, pricing caveats, and initial experiment sequence. Availability
and prices are snapshots from that review; refresh official documentation before
starting any experiment. The inventory covers the English blog, including
previews and retrospectives, rather than every product changelog.

The review read project documentation and public sources. It did not benchmark,
install, deploy, configure an account, upload project data, or verify devices.
Vendor benchmarks remain vendor evidence. Proposed acceptance criteria below
define future evidence; unchecked criteria represent work that remains open.

## Ownership

This feature owns the dotfiles research record, tooling evaluations, and handoff
preparation. Later, resume-parser, Privmask, Fabric, and game implementation stay
in their own repository trackers. A cross-project ticket here completes when a
concrete owning-repository handoff exists or a documented defer decision closes
the question. Record its destination and scope without maintaining two active
implementation status ledgers. Re-read the target repository before drafting a
handoff: architecture and priorities may have changed since the review.

## Evaluation order

1. Start with one Clef decision benchmark using 100–200 public or fictional cases
   and a held-out subset. Compare deterministic rules, the existing relevant
   model path, Clef-flash, and Clef where feasible.
2. Prepare only the project handoff supported by that evidence. Later categories
   are the strongest initial candidate; parser layout and Privmask drift are
   separate decisions with stronger execution constraints.
3. Test AI Search only if a concrete retrieval problem survives the local
   baseline. Use a deliberately selected, approved public corpus and 20 queries.
4. Consider cf and Workers Issues when a Workers service needs operation; Forge
   when a parser client has a consumer; Containers when a disposable Linux task
   is useful; Gateway routing when API usage warrants measurement.
5. Revisit the remaining watchlist only when its stated trigger occurs. A
   documented decision to defer is a useful result; adoption is not the goal.

Priority labels are relative evaluation order: P1 first experiment, P2 conditional
follow-up, and P3 watchlist. They are not urgency or implementation approval.
Issues start at `needs-triage` because workload selection, budgets, and success
thresholds have not been agreed. Canonical status and checkboxes live only in
each issue file; the README is navigation.

## Standing boundaries

- Deterministic code owns permissions, source bytes, offsets, hashes, integrity,
  persistence, and restoration. Typed AI output constrains shape, not truth.
- Keep Later's private notes, Messages, local text, reading history, and private
  library local. Hosted indexing is a new outbound-data design; even a selection
  of public URLs can reveal interests. Existing public-summary permission does
  not automatically cover a search index.
- Preserve the parser's CPU-only, offline runtime requirement unless its owner
  explicitly changes that product decision. Published GPU examples do not prove
  that Clef is practical on a local CPU.
- Privmask suggestions remain advisory. Exact restoration and private mappings
  retain deterministic local ownership. Use fictional fixtures for evaluation.
- Measure cost per successful task, quality, abstention, latency, and failure
  handling against a named baseline. Choose numerical thresholds before the
  scored run. Include ingestion, retries, generation, storage, and maintenance
  where applicable; do not equate token price with total operating cost.
- Prefer a small extension of existing tools and contracts. Keep Codex as the
  established coordinator; generic webhooks do not imply a native integration.
- A proposed hosted service does not replace physical-device verification,
  Godot playtesting, or Fabric tenant and deployment evidence.

## Date-sensitive corrections at capture

The Cold Start application deadline was 2026-10-02, so it is already past on
2026-10-03. Preserve it as history; do not create an action to submit to that
closed window. The reported Artifacts competition deadline of 2026-10-14,
Artifacts billing date of 2026-10-15, and AI Search billing date of 2026-11-01
remain dated research claims to recheck before action.

## Completion record

Each experiment or handoff should record the selected workload, baseline,
sanitized inputs, versions, thresholds, results, costs, failure examples, and
adopt/defer/reject decision. Small screening sets establish feasibility only.
Claims about production, private data, devices, or the Fabric tenant require
their own relevant evidence.

No architecture overview change is needed for this capture: it adds research and
todos, and changes no provisioning, package, managed target, or validation path.
