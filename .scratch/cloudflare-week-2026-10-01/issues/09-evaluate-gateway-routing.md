# 09: Measure AI Gateway spend before routing tasks

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — when API usage makes optimization worthwhile
Owner: dotfiles agent tooling
Created: 2026-10-03
Depends on: A billable API workflow with measurable successful outcomes

## Analysis

User Insights attributes model usage to tasks, users, and turns. Auto Router can
choose among allowed models/providers with session affinity. The review found
Chat Completions and Responses support, with WebSocket support excluded from
the documented path. The router was free in beta; inference remains billable.

The blog reports 86.6% success for its router and 96.6% for its strongest
comparator. Lower unit price can increase failed work and retries. Evaluate cost
per successful task and preserve the established Codex coordination workflow.
API accounting also differs from subscription usage limits.

## Action items

1. Select representative API tasks with objective completion criteria and record
   baseline quality, attempts, latency, tokens, provider charges, and human repairs.
2. Add only the task/session identifiers needed for attribution. Specify whether
   prompts or responses enter logs, along with retention and privacy boundaries.
3. Use Insights to identify actual overuse before introducing automatic routing.
4. Pin a model/provider allowlist and confirm supported API/session semantics.
   Define fallback behavior and avoid cross-provider disclosure by accident.
5. Compare direct baseline calls with routing on identical bounded tasks, including
   failures, long conversations, session continuity, and latency outliers.
6. Choose adoption only if quality and cost-per-success thresholds pass; record a
   simple return to direct model selection and refresh post-beta pricing.

## Acceptance criteria

- [ ] Successful task outcomes and quality floors are specified before comparison.
- [ ] The report includes retries, repair effort, latency, and total cost per success.
- [ ] All selected providers and logged fields match the chosen data boundary.
- [ ] Session continuity and fallback behavior work on the selected API transport.
- [ ] The decision preserves the current coordinator and distinguishes API from subscription costs.

## Sources

- [Auto Router benchmark and launch](https://blog.cloudflare.com/auto-router/).
- [User Insights](https://blog.cloudflare.com/ai-model-overuse-user-insights/).
- [Auto Router docs](https://developers.cloudflare.com/ai-gateway/features/auto-router/).

## Comments
