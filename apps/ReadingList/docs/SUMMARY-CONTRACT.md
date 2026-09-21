# Summary titles and Mac accounting

Implements [ADR 0010](../../../docs/adr/0010-summarize-public-reading-content.md).
The Mac collector generates list headings from its saved public content, including
History. iPhone receives titles and owner corrections through the existing private
CloudKit event transport. Private text items retain their wording. Article bodies,
notes, credentials, settings, and usage records never enter title events.

## Titles and ownership

Publisher `title` remains separate from `summaryTitle`. Pending work displays the
publisher title, then domain/URL. Unavailable evidence or unsuccessful generation
adds “Summary unavailable”; a failed regeneration retains the previous usable
title. The reader heading also displays the summary or owner title, falling back to the
original title while pending. Details preserves the original publisher title.

Edit title accepts one trimmed line of at most 180 characters. Explicit wording
wins over automatic results, including late/offline results with larger clocks.
Regenerate title explicitly authorizes a replacement and keeps the existing title
while waiting. These actions work offline and synchronize through the ordinary
outbox. The phone queues regeneration for the Mac; it never calls OpenAI.

Successful and edited titles stay stable across refreshes and resends. An unavailable
fallback without a usable title may retry once for a newly saved public revision.
Unchanged failed revisions do not loop. Explicit regeneration starts a new owner
request. Removed content is not downloaded for backfill or regeneration.

Every result checks the account/session generation, exact saved URL, complete
content snapshot, and current owner/result event before commit. Editing sheets
capture account generation when opened and close on an account change. Title
operations never create occurrences or reading decisions.

## Persistence and compatibility

The library envelope atomically migrates versions 1–3 to version 4, preserving
all existing fields, private texts, notes, decisions, checkpoints, and outbox.
`ReadingEvent.kind = summaryTitle` requires `schemaVersion = 4` and one bounded
`summary` value: kind (`generated`, `edited`, `regenerate`, `unavailable`), optional
text, and optional owner-event identity. There are no provider or usage fields in
these events. Legacy payloads remain unchanged; category events retain version
2, or version 3 for parent relationships. CloudKit accepts these validated versions
and rejects future versions without advancing the saved token. Upgrade both clients
before synchronizing; older builds reject the upgraded envelope/title events.

Projection first selects the latest explicit owner action under the existing
Lamport/device/event order, then accepts only results referring to that action.
Without an owner action, initial generated results compete under the same order.
An edit always excludes background generation. A regeneration event may retain
an earlier usable title until its matching result arrives.

## Public request boundary

`PublicSummarySource` takes only `ContentSnapshot`; it has no access to Messages,
private notes, local text items, or the library model. The existing bounded public
fetcher saves sanitized HTML without authentication/cookies. Request construction
strips markup and image attributes, bounds public text to 24,000 UTF-8 bytes,
publisher title to 800 bytes, and public attribution to 400 bytes. The exact saved
URL is used locally for identity and is not sent to OpenAI. Source text is isolated
as untrusted user-message data; instructions require attribution and uncertainty.
Truncated or missing-media sources are explicitly identified as partial.

Direct HTTPS Responses requests use `reasoning.effort = none`,
`service_tier = default`, `store = false`, no tools, no conversation/history,
and at most 160 output tokens. Redirects are refused, the session is ephemeral,
and responses are limited to 64 KiB. A strict JSON schema permits only a `title`
string or null. Completed, non-refused responses must pass the local 8–14-word,
180-character, single-line/plain-title contract before persistence. Null means
insufficient evidence. Mechanical checks do not prove factual fidelity.

Malformed completed output permits at most one independently reserved format
repair, with the original model/rates and original public source, no previous
response content. Network errors, refusals, incomplete responses, and exhausted
budgets do not trigger model escalation or automatic transport retries. Explicit
regeneration can retry later; uncertain earlier charges remain reserved.

HTTP provider failures now expose an allowlisted category, status, and recognized
parameter in Settings. Raw error messages never enter the UI, logs, or ledger:
they can contain credentials or echoed source text. A provider failure stops the
Mac queue durably instead of repeating across the library. After correcting API
access, funding, limits, or connectivity, choose **Retry failed titles**. This
clears the stop and current-account attempt receipts, retaining all historical
charges/reservations and owner title events. Successful and edited titles stay
stable; only eligible pending/unavailable titles run again within the allowance.

A structured HTTP 400/401/403/404/422/429 rejection confirms generation did not
start and settles that attempt at zero cost. Opaque errors, server failures,
timeouts, and earlier discarded error responses remain unresolved. No historical
reservation is released merely because a later request receives a rejection.

## Mac settings, credential and ledger

Normal local and Cloud modes share `~/Library/Application Support/LaterSummaries/`.
`--demo`, `--ui-testing`, and explicit `--root` runs use an isolated summaries
subdirectory. The Mac client passes the chosen summary root to its helper; login
launch uses the ordinary machine path. Settings remain available while iCloud is
signed out. Only the Mac exposes Settings → Summaries.

Defaults: Luna, enabled, $1 USD per local calendar month. The model list is Luna,
Terra, and Sol. Zero budget or pause prevents new requests; already dispatched
requests retain their original reservation and rate version. Increasing the budget
or resuming allows saved queued work; the collector also checks every five seconds,
including after the local calendar month rolls over.

The collector stores the API key in a non-synchronizing, file-based Mac Keychain
item (`com.sethkvam.Later.OpenAI`, account = hash of summary-root path). This works
with local ad-hoc builds as well as signed collectors; it does not apply iOS data
protection accessibility classes to a file-based Mac Keychain. The UI uses a secure
field, passes the key through the existing same-user mode-0600 socket, clears its
draft, and receives only configured status. The key never enters SQLite, logs, the
repository, ordinary snapshots, or iCloud. Keychain access can fail or require owner
attention after changing signing identity. Reading continues without a key.

`usage.sqlite3` reuses Later's SQLite WAL/FULL transaction envelope with a dedicated
local accounting identity. It is never given to a sync coordinator. Records contain
request UUID, time/month, original model and full immutable rate version, outcome,
provider response identity, token counters, estimated nanodollars, and reservation.
No article text, source URLs, notes, generated titles, or source hashes are stored
in the ledger. Account-local receipt hashes prevent automatic request resubmission.

Before dispatch, a `BEGIN IMMEDIATE` transaction reserves input at the larger of
ordinary-input/cache-write rates using request-body bytes plus 4,096 overhead tokens,
and the full output limit. The UTF-8-byte bound is deliberately conservative and
keeps requests below long-context pricing. Concurrent database handles cannot
reserve beyond the remaining configured allowance. IDs cannot be reserved twice.

Reported input includes cached and cache-write tokens. Estimated cost is:

```text
(input - cached - cache-write) × input rate
+ cached × cached-input rate
+ cache-write × cache-write rate
+ output × output rate
```

Rates are integer nanodollars per token. Output includes reasoning tokens, so they
are not counted twice. Responses with absent/invalid usage, unknown actual model,
or unexpected actual service tier retain their conservative reservations visibly.
Known usage is charged even when output fails validation or loses an edit race.
Titles count as successful only after committing; a later pass repairs a crash
between the title commit and its success marker. Provider response IDs deduplicate
settlement; no source content is needed to settle costs.

Months use the Mac's local calendar at dispatch. Late responses keep their original
month and rate version. Unresolved reservations from prior months continue reducing
the available allowance and are displayed alongside prior totals. Restarts never
release unknown charges or silently redispatch them. This conservative version has
no manual reconciliation UI: unresolved charges remain held; review provider billing
before changing the allowance. This is Later's estimate, not account-wide billing.

## Verified documentation baseline

Checked 2026-09-20 against official documentation. Standard short-context prices
in USD per million tokens:

| Model | Input | Cached input | Cache writes | Output |
| --- | ---: | ---: | ---: | ---: |
| gpt-5.6-luna | 0.20 | 0.02 | 0.25 | 1.20 |
| gpt-5.6-terra | 2.00 | 0.20 | 2.50 | 12.00 |
| gpt-5.6-sol | 4.00 | 0.40 | 5.00 | 20.00 |

Sources: [pricing](https://developers.openai.com/api/docs/pricing),
[Luna](https://developers.openai.com/api/docs/models/gpt-5.6-luna),
[Terra](https://developers.openai.com/api/docs/models/gpt-5.6-terra),
[Sol](https://developers.openai.com/api/docs/models/gpt-5.6-sol),
[Responses](https://developers.openai.com/api/reference/resources/responses/methods/create),
[structured output](https://developers.openai.com/api/docs/guides/structured-outputs),
[cache usage fields and pricing](https://developers.openai.com/api/docs/guides/prompt-caching),
[Mac Keychain implementations](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains),
[Settings scene](https://developer.apple.com/documentation/swiftui/settings).

A later rate update must introduce a new version; it must never rewrite old attempts.
`store: false` does not guarantee zero provider retention. Live model availability,
funding, billing, and summary quality require a credentialed owner check.
