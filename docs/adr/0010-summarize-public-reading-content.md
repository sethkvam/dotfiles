---
status: accepted
---

# Summarize public reading content

On 2026-09-20 the owner accepted the design below, including the configuration
screen and operating defaults, and requested an implementation prompt. This
records the accepted design; runtime implementation is a subsequent task.

Summary titles convey the actual point of linked posts and articles in roughly
8–14 words, grounded in retrieved source text. Private reading text items retain
their original wording. A cloud text-generating model may receive retrieved public
post/article text for this purpose; Messages text and private notes are excluded.
This explicitly permits public-content disclosure to a model provider while
preserving the existing private-message boundary.

When readable evidence is insufficient, retain the source title, falling back
to the domain or URL, and show a small “Summary unavailable” indicator. Never
infer a post's meaning from its URL. Use one text-generating model initially;
Jev's typed decisions do not supply the required generated wording.

## Additional agreed decisions

- Generate automatically on the Mac after a successful content download. Run a
  one-time pass over existing saved content, including History. Keep the source
  title visible while generation is pending.
- Generate once on the Mac and synchronize the summary title through private
  iCloud. The phone shows its existing title until the summary arrives. Article
  bodies remain device-local.
- Keep summary titles stable across content refreshes and resends. Provide
  Regenerate title and Edit title; preserve the original source title in the
  reader. Failed regeneration preserves the previous usable title.
- Use OpenAI with a $1/month app-side generation budget. The initial pass counts
  toward that budget. Pause generation at the limit and retain existing titles.
- Add a configuration screen to change the model and monthly budget and view
  summary-generation usage. The $1 amount is the initial default, not a fixed
  product limit. The screen's scope and usage detail are specified below.

## Reuse from Git message generation

The existing git-ship message-inference instructions use a fresh Luna worker
with only the requested source scope, a narrow output contract, no inherited
conversation, one format-correction attempt, and no silent escalation to a more
expensive model. Explicit user wording takes precedence. The pr-writing linter
checks mechanical constraints before the Git transaction saves the result.

Adopt the same separation for Later: give the model only the permitted public
source text; validate the bounded title response before persisting it; preserve
owner edits; and keep the selected model explicit. One format-repair attempt may
use the same model and must fit the remaining budget. A failed attempt retains
the current title. Mechanical checks cannot establish factual fidelity; evaluate
representative summaries against source text as well.

Later calls the model API directly through its Mac service. The skill's Codex
subagent mechanism is not an application runtime or reusable usage dashboard.
Keep a descriptive main-point title for posts; the Git-specific imperative mood,
50-character limit, commit-body template, and shell linter do not apply.

References:
[git-ship inference](../../STOWED/agents/.agents/skills/git-ship/references/message-inference.md),
[pr-writing](../../STOWED/agents/.agents/skills/pr-writing/SKILL.md).

## Configuration screen

- Add a native Mac Settings screen with a Summaries pane, beside the generation
  owner. Later currently has a collection-setup sheet but no general Settings
  scene. Model configuration, credentials, budget and usage belong to this Mac;
  the monthly budget covers all Later model requests on it. Provide
  enabled/paused state, model selection, monthly USD budget,
  credential setup/status, and the next budget reset date.
- Begin with a small list of supported OpenAI models with known prices. Show
  rates beside the selection. Saving a new model affects future requests;
  existing titles remain stable. An in-flight request retains its model and
  budget reservation. Lowering the budget below spent plus reserved pauses new
  requests; increasing it resumes eligible queued work. A zero budget pauses.
- Show the current month's estimated cost, reserved cost, remaining budget,
  completed summaries, failed attempts, and input/cached-input/output token
  counts, with a per-model breakdown and prior-month totals. Label the figures
  as Later usage, not OpenAI account-wide billing.
- Retain request accounting metadata locally: time, request identity, model,
  outcome, token counts, price version, and estimated cost. Do not duplicate
  article text, URLs, private notes, or generated titles in usage records.
- Keep accounting honest after model switches or price changes: historical
  requests retain the rates used to price them. Missing usage or unknown rates
  remain visibly unresolved, with conservative budget reservations retained.

The separate `ai-credits` tool demonstrates metadata-only accounting,
deduplication by request identity, versioned rates, and visible unpriced usage.
Reuse these principles in a small Later-owned API-dollar ledger. Its work-account
credit allowance and log-import pipeline are a different accounting system and
must not be combined with Later's direct API billing. See
[the tracker contract](../../_docs/ai-credit-tracker.md).

## Operating defaults

Use `gpt-5.6-luna` through the Responses API with reasoning disabled and standard
processing. Official documentation checked on 2026-09-20 lists short-context
prices of $0.20 per million input tokens, $0.25 per million cache-write tokens,
and $1.20 per million output tokens. This is a starting model choice, not a
quality result; check representative post and article summaries before rollout.

Use the Mac's local calendar month for the budget, including initial generation,
regeneration, and retries. Persist spend and conservative in-flight reservations
before requests; count uncertain outcomes conservatively. Reserve using bounded
input/output and the applicable documented rates, including cache-write pricing.
Resume eligible queued work when the next month begins. This limits Later's
requests at the configured rates; it does not cap unrelated OpenAI account
spending or guarantee provider billing if prices change.

Keep the API credential on the Mac using local secure storage; never include it
in iCloud records, the repository, or logs. Activation requires a configured,
funded API project. Missing credentials pause summaries while reading continues.
Send retrieved public text only, with no tools or conversation history and
`store: false`. This request setting does not promise zero provider retention.

Store summary titles separately from publisher metadata, tied to the existing
exact saved URL and account. Owner corrections synchronize with the title and
are never silently overwritten by an automatic job. Preserve source uncertainty
and attribution rather than turning opinions or allegations into factual claims.
Opening, summarizing, editing a title, and syncing never mark an item read.

Implementation should reuse the existing Mac service, local persistence and
private-iCloud event transport. Verify compatibility with the current integrated
event schema before adding a summary event. Backfill uses already saved content;
it does not redownload explicitly removed copies. Failed or insufficient-content
items retain their fallback; service/budget pauses remain distinguishable from
unavailable source content.

Sources: [model and supported reasoning settings](https://developers.openai.com/api/docs/models/gpt-5.6-luna),
[current pricing](https://developers.openai.com/api/docs/pricing).

The owner accepted all recommendations. Follow the
[implementation prompt](../../_docs/later-summary-titles-implementation-prompt.md)
when starting the implementation task.

## Owner amendment — 2026-09-20

The content-pane heading uses the same generated or edited title as the list.
Until a summary exists, it keeps the original heading. Preserve the publisher
title in the reader’s Details section. This changes presentation only; source
content, title ownership, and reading decisions remain separate.
