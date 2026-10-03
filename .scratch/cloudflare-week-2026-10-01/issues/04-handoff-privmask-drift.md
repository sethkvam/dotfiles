# 04: Prepare a Privmask advisory drift evaluation handoff

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — conditional advisory experiment
Owner: dotfiles handoff; Privmask owns implementation
Created: 2026-10-03
Depends on: Ticket 01; current Privmask restoration and sync contracts

## Analysis

Bounded decisions may help flag placeholder drift or propose an operator-reviewed
mapping choice. The value is less manual inspection without weakening exact
restoration. Private literal mappings and source material retain local ownership.
AI cannot authorize sync, reconstruct unknown secrets, or override integrity checks.

## Action items

1. Re-read the current sanitize/restore workflow and identify the specific manual
   drift-review step worth improving.
2. Create fictional fixtures for missing, duplicated, altered, ambiguous, and
   reordered placeholders, plus valid unchanged controls.
3. Define choices such as no issue, known candidate, ambiguous, and abstain.
   Keep the original mapping and exact restore result as deterministic truth.
4. Compare advisory decisions with existing checks and measure false reassurance,
   useful coverage, and operator correction time.
5. Draft a local-only advisory integration, if supported by runtime evidence,
   with explicit review and fallback. Link any resulting Privmask ticket here.

## Acceptance criteria

- [ ] The evaluation uses fictional literals and contains no real mapping export.
- [ ] Severe cases include ambiguity, collisions, and plausible but wrong suggestions.
- [ ] The proposal preserves deterministic refusal and exact restoration behavior.
- [ ] Suggestions cannot approve sync or write restored private content autonomously.
- [ ] A measured report supports an owning-repository handoff or a defer decision.

## Sources

- [Thread Privmask analysis](../research.md) and [standing boundaries](../spec.md).
- [Clef launch](https://blog.cloudflare.com/clef-decision-models/).
- Owning repository's current `README.md` and restoration contracts at triage.

## Comments
