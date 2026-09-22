# Verifiable X enrichment

Proposed plan, researched 2026-09-22. No scraping, API requests, purchases, or
credential changes have been performed. Current local inventory: 705 tweet URLs,
703 distinct post IDs. Existing cache evidence is limited to extracted text and
images; it does not establish media ownership or quote/reply relationships.

## Recommended approach

Use existing cached evidence first, then the official lookup API for structural
facts, with web views for spot checks and unresolved cases. A web-first pilot is
also viable if avoiding API setup is more important than complete false values.
Keep the implementation to one enrichment script and one evidence table in the
existing analytics database. No crawler service, scheduling, or app changes.

The API's published post-read price is $0.005 per returned resource, so 703 reads
are approximately $3.52. This is an estimate for base post reads, not a quote for
all expansions. User objects cost $0.01 each; omit author expansion initially.
Parent IDs do not require downloading the parents. Confirm actual billing for
media expansion in a pilot and the Developer Console before the full run. X
documents prepaid usage without a subscription or minimum spend and supports
spending limits. Proposed initial limit: $5, with auto-recharge disabled; stop
before a batch that could exceed the agreed budget. Do not assume same-day
deduplication is a hard spending guarantee. [Official pricing](https://docs.x.com/x-api/getting-started/pricing).

## Options

| Source | Useful evidence | Limits |
| --- | --- | --- |
| Existing Later cache | Saved text, cached image count | Missing elements never establish false; image ownership is ambiguous |
| Official oEmbed and rendered embed | Public text and visible post context | Presentation markup, not a complete structural record |
| X post page in a browser | Visible attached media, explicit quote/reply context and parent permalinks | Requires exact target-post scoping; loading/access failures and omitted context stay unknown |
| Official lookup API | Typed attachments and references, publication date | Requires developer access/credits; inaccessible posts and incomplete expansions remain unresolved |

oEmbed returns HTML for rendering, needs no authentication, and exposes a cache
lifetime. X explicitly says the markup may change. It should be a display source,
not the contract for proving negative structural facts.
[oEmbed documentation](https://docs.x.com/x-for-websites/oembed-api).

Third-party cached mirrors are optional historical evidence only. Preserve the
capture time and source, verify the exact post ID, and never turn their omissions
into false. Do not make an undocumented syndication endpoint or reverse-engineered
web API the primary dependency.

## Define the fields before collecting

All flags concern the target tweet itself. A quoted tweet's photo does not make
the quoting tweet's `has_photo` true. An external webpage's preview thumbnail is
not an attached photo. A tweet may be both a reply and a quote.

| Field | Evidence for true / populated | Evidence for false |
| --- | --- | --- |
| `has_photo` | Target-owned attachment typed `photo` | Complete target attachment inventory contains no photos |
| `has_video` | Target-owned attachment typed `video` | Complete target attachment inventory contains no videos |
| `is_quote_tweet` | Explicit `quoted` reference | Complete reference inventory has no `quoted` reference |
| `is_reply_tweet` | Explicit `replied_to` reference | Complete reference inventory has no `replied_to` reference |
| `quote_tweet_parent_id` | ID on the `quoted` reference | NULL; use the quote flag to distinguish absent from unknown |
| `reply_tweet_parent_id` | ID on the `replied_to` reference | NULL; use the reply flag to distinguish absent from unknown |

Keep animated GIFs distinct in the raw media types; initially `has_video` means
X's `video` type, not `animated_gif`. A GIF-only post can therefore be verifiably
false for video. Document this in query-facing docs. Do not use conversation root
or replied-to user ID as the immediate parent post ID.
[Field and media reference](https://docs.x.com/x-api/fundamentals/data-dictionary/reference).

"Complete" means the requested post is successfully returned, requested fields
are supported, omission semantics have been checked against the current API
contract and pilot, every target media key is resolved when needed, and no relevant
error or redaction prevents the conclusion. HTTP 200 alone is insufficient.
If a matching attachment is known, true is possible even if another is unresolved;
false requires the complete relevant inventory. Unsupported/missing information,
access errors, and unexpected schemas produce NULL with a reason. Existing known
evidence is retained if a later request fails, together with its observation date.

## API collection

Deduplicate by `twitter_post_id` and fetch once for all exact-URL variants.
Use `GET /2/tweets` in batches of at most 100 IDs. A 703-ID run needs eight batches,
before retries; price is per returned resource, not per batch. Developer account,
app, and token setup are prerequisites.
[Lookup documentation](https://docs.x.com/x-api/posts/lookup/introduction).

Proposed parameters:

```text
ids=<up to 100 post IDs>
tweet.fields=attachments,referenced_tweets,created_at,author_id,note_tweet,withheld
expansions=attachments.media_keys
media.fields=type,alt_text
```

Read only the requested post's `attachments.media_keys` from the returned media
objects. Preserve explicit parent references even if their parent cannot be
retrieved. Do not expand referenced posts or recursively crawl conversations.
[Expansions](https://docs.x.com/x-api/fundamentals/expansions).

Also retain `created_at`, `author_id`, and full long-post text from `note_tweet`
when available. Author display-name/handle lookup can be a later deduplicated user
request if needed; the existing URL-derived handle remains labeled as such.
[Post fields](https://docs.x.com/x-api/fundamentals/data-dictionary).

## Browser-first alternative

Start with 20 varied posts in ordinary X pages or rendered official embeds:
known cached images, text-only appearances, quotes, replies, and an unavailable
post if encountered. Use one browser tab sequentially, normal loading waits, and
a checkpoint after each post. Respect rate-limit responses; stop for login or
access challenges. Do not bypass access controls.

For each target, verify its permalink/post ID; capture the relevant DOM and a
screenshot of the target plus context. Identify the target's own media separately
from avatars, cards, quoted content, and surrounding replies. A play icon alone
does not distinguish a video from a GIF. Capture an explicit parent permalink
when visible; a "replying to" username alone cannot identify the parent tweet.

Treat browser inspection primarily as positive evidence. Automated absence of a
visible component stays NULL. Measure verified fields, unknown fields, time per
post, and blockers after the pilot. If negatives remain largely unknown, use the
API instead of expanding a brittle scraper. These are proposed inspection rules;
no current browser selector or scraping coverage has been verified.

## Evidence and refresh ownership

Add a small `tweet_observations` table containing post ID, source, observed-at time,
requested fields, response/error status, parser version, and local evidence JSON
or artifact path. Include per-field reasons/JSON paths so each true or false can
be audited and replayed. Store no tokens, cookies, or authorization headers.
Browser evidence stays in a Git-ignored local folder. Keep classification separate
from structural facts; do not ask an LLM to invent missing relationships.

Apply observations transactionally to all matching link rows. The existing
refresh already preserves flags and parent IDs, but overwrites publication date,
author name, and body from the app cache. If enriching those too, update refresh
to overlay verified observations after its app projection. Newly added URL
variants must also receive the existing post observation without another fetch.

Join parent IDs to `links.twitter_post_id` locally; a missing join means the
parent is not saved here, not that the relationship is false. Store parent IDs
without a foreign-key requirement. Keep original URL and edit identity intact.

## Pilot and acceptance

1. Implement offline parsing fixtures first: text-only, photo, video, GIF, mixed
   media, quote, reply, simultaneous quote/reply, missing media expansion,
   unavailable parent, and inaccessible target. Test missing versus false.
2. With authorized API access/budget, fetch 20 distinct posts: approximately $0.10
   in base post reads. Inspect response shapes and actual charged resources.
3. Review browser evidence for examples of each available positive and negative
   outcome. Treat a visually ambiguous comparison as unresolved, not validation.
4. Show counts of true/false/unknown per field, parent matches within the library,
   API errors, and actual cost before expanding to remaining IDs.
5. Run the remaining bounded batches, saving checkpoints and evidence. Retry
   transient failures with bounded backoff; do not repeatedly request permanent
   access failures. Rerun only missing/stale observations unless explicitly refreshed.

Open questions resolved by the pilot: media-expansion billing, real omission/error
behavior, available-post coverage, and whether browser views add useful evidence.
