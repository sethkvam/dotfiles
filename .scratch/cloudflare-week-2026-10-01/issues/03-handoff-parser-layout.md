# 03: Prepare an offline parser layout evaluation handoff

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — conditional on local feasibility
Owner: dotfiles handoff; resume-parser owns implementation
Created: 2026-10-03
Depends on: Ticket 01; CPU-only feasibility and the parser's current constraints

## Analysis

Vision decisions could help choose among predetermined reading-order candidates
for difficult layouts. The parser's local, CPU-only, offline requirement makes
the published GPU examples insufficient evidence. Hosted inference would change
the product's data and execution boundaries.

Use model output to select a candidate or abstain. Deterministic extraction
continues to own source spans, text bytes, offsets, ordering constraints, and
integrity checks. A plausible visual answer cannot repair those facts by guess.

## Action items

1. Re-read the parser runtime and layout contracts. Identify a demonstrated layout
   failure and the baseline's output on synthetic documents.
2. Establish whether a supported local runtime fits the target CPU, RAM, disk,
   latency, and offline requirements. Record infeasibility as a valid result.
3. Build fictional single-column, multicolumn, table, header/footer, and ambiguous
   fixtures with deterministic expected spans and candidate permutations.
4. Compare candidate selection and abstention with the baseline; include cases
   where every offered candidate is wrong and abstention is required.
5. Draft a local advisory spike only if feasibility and quality justify it.
   Record the owning-repository ticket or the reason to defer.

## Acceptance criteria

- [ ] The handoff records the target hardware and measured or unverified runtime limits.
- [ ] No hosted call is silently substituted for the offline requirement.
- [ ] Selected candidates preserve exact source content and span integrity.
- [ ] Ambiguous and no-valid-candidate cases have a tested fallback requirement.
- [ ] Results state error reduction, abstention coverage, and added local runtime cost.
- [ ] An owning-repository ticket or documented defer decision closes the handoff.

## Sources

- [Thread parser analysis](../research.md).
- [Clef flash model card](https://huggingface.co/Cloudflare/clef-flash).
- Owning repository: `README.md` and `contracts/openapi.yaml`, to re-read at triage.

## Comments
