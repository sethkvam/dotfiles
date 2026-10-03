# 01: Explore Jev

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: TODO 28
Original status: Todo — exploration

**What to build:** Explore Jev.

## Imported scope and acceptance criteria

- **Captured:** 2026-09-29
- **Source:** User request in the dotfiles Skill cabinet thread: “Add a task to explore jev,” followed by explicit selection of the existing dotfiles TODO files.
- **Documentation:** [Jev with coding agents](https://docs.typesafe.ai/introduction/coding-agents)

## Why

Evaluate whether TypeSafe AI's Jev offers a useful, focused capability for the
personal tools and agent workflows built with Codex and Claude. Its documented
typed choices, scores, and probabilities suggest a small routing or ranking
experiment.

## Next steps

- [x] Verify the TypeSafe skill in the shared global Stow library and incorporate it into Skill cabinet — 2026-09-30, upstream revision `65a39f393687675ce170e6094757de20370365b9`. The **AI decisions** group and [cabinet instructions](../../../_experiments/skill-catalog/AGENTS.md) make it available for this work.
- [ ] Review current official documentation, access requirements, pricing, and data handling.
- [ ] Choose one concrete use case: routing a request to a skill group, ranking public reading material, or suggesting a category.
- [ ] Compare the proposed use with a simple rule-based baseline and the existing workflow; identify the distinct benefit.
- [ ] Design a small pilot using synthetic or public inputs. Keep personal texts, notes, and credentials out of the evaluation data.
- [ ] Run the chosen pilot after selecting its access and spending limits. Record decision quality, latency, cost, and any integration friction.
- [ ] Record an **adopt**, **defer**, or **reject** decision and a concrete next step if adoption is worthwhile.

## Completion criteria

A bounded evaluation establishes whether Jev improves the selected use case
enough to justify an integration. Record the evidence and remaining uncertainties.
Any skill installation or production integration is a separately chosen follow-up.

## Source

- Legacy TODO 28: `_docs/todos/28-explore-jev.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`.
- [Original snapshot](../../../_docs/zzzz_Archive/todos-before-local-triage-2026-10-03/_docs/todos/28-explore-jev.md).

## Comments
