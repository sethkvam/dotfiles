# Later analytics

Manual, local SQLite copy with one `links` row per **exact saved URL**. Run from
the repository root with Python 3.9+; no packages or credentials are needed:

```sh
python3 apps/ReadingList/analytics/refresh.py
sqlite3 apps/ReadingList/analytics/links.sqlite3
```

The default source is `~/Library/Application Support/LaterLocal/library.sqlite3`.
For a cloud account or a different app root, select the exact source explicitly:

```sh
python3 apps/ReadingList/analytics/refresh.py --source '/absolute/path/to/account-HASH.sqlite3'
```

Cloud account stores live under `~/Library/Application Support/LaterCloud/accounts/`.
`--output /absolute/path/to/analytics.sqlite3` overrides the default output beside
the script. The script does not choose between cloud accounts automatically.

Each run refreshes source-derived columns of `links` and `refresh_info` in one
transaction. It preserves classification fields for retained URLs and other
tables you create for analysis. URLs absent from the source are removed, including
their classifications. Edits to source-derived fields are overwritten. Source read or projection
failure leaves the previous export intact. The output must be a new/empty
database or an existing Later analytics database.

The source opens read-only through SQLite, including committed WAL data; the app
can stay open. The adjacent `SOURCE.content.sqlite3` is read if present. Library
and cache snapshots are read separately, so concurrent downloads may appear on
the next refresh. This is a manual snapshot, not continuous synchronization.

## Columns and semantics

See [schema.sql](schema.sql) for the complete table definition.

- `url` is the primary key; `domain` is a lowercase hostname.
- `twitter_post_id` is parsed from recognized Twitter/X post URLs and stored as
  text. Host and query variants remain separate rows; group by this ID if needed.
- `link_created_at` is the earliest recorded occurrence: the message's sent time
  for collected links, or creation time for manually added links. `last_saved_at`,
  `occurrence_count`, and `latest_occurrence_id` retain repeat-save information.
  These dates are UTC ISO 8601, converted from Swift's 2001 epoch.
- `self_text_count` counts distinct collected Messages occurrences for this exact
  URL, excluding manual saves. Multiple copies of a URL inside one message count
  once. It reflects messages imported into Later, not an independent recount of
  the Messages database. `occurrence_count` includes manual saves too.
- `reading_state` follows the latest occurrence's decisions and valid undos.
  An older read decision does not mark a newer save as read.
- `title` and `summary_title` follow the app's projections. `categories_json`
  contains directly assigned active category IDs and names (not inherited paths).
- `content_status`, `content_kind`, `content_title`, `author_name`, `published_at`,
  `body_html`, `body_text`, `content_fetched_at` describe the optional cached copy.
  `body_text` strips HTML while retaining basic block breaks. `published_at`
  stays in the extractor's original string format. A failed refresh may still
  have usable previously cached text. Missing content is SQL NULL.
- `author_handle` comes from a recognized tweet URL; `author_name` comes from
  the cached byline. The current X extractor generally does not populate byline
  or publication time, so those remain NULL when absent; no dates or names are
  inferred from titles. Handles reflect the saved URL and may be historical.
- `classification`, `classification_notes`, and `classified_at` start as NULL
  and survive refreshes for the same URL. Set them with SQL when classification
  begins; use a UTC ISO 8601 timestamp for `classified_at`.
- `cached_image_count` counts image elements in cached HTML: NULL means no cached
  body, and 0 means no images in that body. It does not count all original tweet
  photos, or establish which tweet an image belongs to.
- `has_photo`, `has_video`, `is_quote_tweet`, and `is_reply_tweet` use 1 for yes,
  0 for no, and NULL for unknown. They start as NULL because the current cache
  cannot establish these facts reliably.
- `quote_tweet_parent_id` and `reply_tweet_parent_id` are nullable TEXT tweet IDs,
  joinable to `twitter_post_id`. They may refer to posts outside this library;
  multiple saved URL variants may match the same parent. These parent fields and
  the four flags survive refreshes for retained URLs, ready for future enrichment.
- `refresh_info` records source path/version, refresh time, cache presence, and
  row count. It contains no event payloads or account credentials.

Link notes, standalone text items, Messages records, sync state, and credentials
are excluded. No web fetch, cloud write, or app mutation occurs. The generated
database is mode 0600 and ignored by Git in this folder, including SQLite sidecars.
If choosing another output directory, keep it outside version control yourself.

## Example queries

```sql
-- Links texted to yourself more than once.
SELECT url, self_text_count, link_created_at, last_saved_at
FROM links WHERE self_text_count > 1
ORDER BY self_text_count DESC, last_saved_at DESC;

-- Every saved Twitter/X URL, including links with no downloaded text.
SELECT url, title, reading_state, body_text
FROM links
WHERE domain IN ('x.com', 'www.x.com', 'twitter.com', 'www.twitter.com')
ORDER BY last_saved_at DESC;

-- Post identity groups across URL variants.
SELECT twitter_post_id, count(*) AS url_variants, sum(occurrence_count) AS saves
FROM links
WHERE twitter_post_id IS NOT NULL
GROUP BY twitter_post_id
ORDER BY saves DESC;

-- Cached text coverage for recognized posts.
SELECT count(*) AS saved_urls, count(body_text) AS urls_with_text
FROM links WHERE twitter_post_id IS NOT NULL;
```

## Reply relationships

The app does not preserve Messages reply-to IDs or tweet reply-to post IDs.
The optional API pilot records explicit tweet references separately; the export
does not infer a parent from mentions or links. Missing relationship data means
unknown, not "not a reply".

Once parent IDs are populated, find saved parent links with:

```sql
SELECT child.url, parent.url AS reply_parent_url
FROM links AS child
JOIN links AS parent ON parent.twitter_post_id = child.reply_tweet_parent_id;
```

Use `quote_tweet_parent_id` in the same join for quoted tweets.

## X API pilot

To fetch another authorized batch of up to 100 previously unattempted post IDs,
use a unique batch name:

```sh
op run --env-file=apps/ReadingList/analytics/.env -- python3 apps/ReadingList/analytics/enrich_x.py --fetch --batch batch-100-001 --limit 100
```

Batch `batch-100-001` has already run. Reusing its name prevents another request.
New batches exclude IDs in saved observations and all prior request receipts,
including attempts with uncertain outcomes. Each batch makes at most one request.
Replay with `--replay --batch batch-100-001` without spending credits.
This batch returned 100/100 posts without errors: 22 photos, 17 videos, 45 quotes,
9 replies; five quote and two reply parents matched saved posts. Base estimated
post-read cost: $0.50; actual billed cost remains unverified.

The 1Password environment mounts `.env` here with `x_api_bearer_token`. Use the
installed `op` CLI to inject it without displaying or copying the token:

```sh
op run --env-file=apps/ReadingList/analytics/.env -- python3 apps/ReadingList/analytics/enrich_x.py --fetch
```

This performs exactly one request for 20 distinct IDs: ten posts with cached
images and ten without, chosen reproducibly by hashed ID order. It requests media
expansion but no user or parent expansion. A pre-request receipt prevents repeat
spend on rerun; no automatic network retry occurs. Existing pilot results can be
reprocessed without credentials or network:

```sh
python3 apps/ReadingList/analytics/enrich_x.py --replay
```

Private request/response evidence lives under ignored `evidence/pilot-20/`.
`tweet_observations` stores post IDs, observation time, parser version, evidence
path, derived values, per-field reasons, publication time, and the returned post
JSON. A normal app-library refresh overlays observations afterward, preserving
API publication dates and structural facts, including for newly saved URL
variants. API text stays in `post_json`; the existing cached body remains separate.

Flags refer to target-owned attachments and direct references. Quoted media does
not count as target media. GIFs remain distinct: `has_video` means type `video`.
On a successful unredacted post, requested but omitted media/reference inventories
mean no such attachments/references under the v2 response contract. Relevant
unresolved media types or any response errors prevent negative media conclusions;
response errors also prevent negative relationship conclusions. An explicit
not-found error for a different requested, nonreturned post is isolated to that
post and does not invalidate complete returned posts. Unknown values
never clear prior known facts. Failures retain saved evidence for diagnosis.

The September 22 pilot returned 20/20 posts with no API errors: 9 photos, 2 videos,
6 quotes, and 2 replies; one reply parent matches the library. All four flags were
resolved for these posts. The estimated base post charge is $0.10; the actual
billed amount, including expansion billing, remains a Developer Console check.
This is API evidence; browser visual comparison has not been completed.

See [the enrichment plan](ENRICHMENT-PLAN.md) for sources and assumptions.

## Validation

```sh
python3 -m unittest discover -s apps/ReadingList/analytics -p 'test_*.py' -v
```

Fixtures cover repeat saves, exact URL variants, stale decisions, undo ownership,
categories, summary ownership, the Swift date epoch, live WAL reads, cached HTML,
repeat refreshes, and preservation of the export after source failure.

This uses the standard library's documented
[SQLite read-only URI and transaction support](https://docs.python.org/3/library/sqlite3.html).
Projection sources: `Core/Models.swift`, `Core/Categories.swift`,
`Core/SummaryTitles.swift`, and `Core/ContentModels.swift`. Recheck the exporter
when those semantics or the snapshot version change.
