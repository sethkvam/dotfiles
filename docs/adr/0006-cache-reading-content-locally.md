---
status: accepted
---

# Cache reading content locally

On 2026-09-19 the owner approved in-app reading and a disposable local content
cache, superseding the initial exclusion of an article reader. Opening, fetching,
refreshing and caching remain independent of occurrence-bound reading decisions.
Exact saved URLs, including query parameters, remain the identity.

The Mac collector remains the single library, cache and sync writer. Content
commands use the existing same-user socket, separately from ordinary snapshots.
They admit only saved URLs and return one bounded content record. The phone runs
the same service locally. At most two retrieval jobs run per service; async
network and WebKit extraction yield while collection and decisions proceed.

Article bodies live in a separate account-owned SQLite cache next to each
library store, with owner identity verification, FULL synchronous WAL writes,
private directory/file permissions and atomic replacement. Cache creation does
not rewrite or migrate library events, receipts, selection, checkpoints, tokens
or pending sync work. No article body or fetch job enters CloudKit or a library
snapshot. A failed refresh preserves the last usable body. Interrupted loading
rows become retryable failures (or stale saved copies) when the cache reopens.

Selection immediately returns a saved copy and starts a fetch only when there is
no previous result. Explicit Refresh/Retry starts further bounded attempts, with
30–300 second failure backoff. There is no unattended retry loop. Copies older
than seven days display as stale. Cache limits are 512 KiB per sanitized body,
200 records and 50 MiB of serialized payload; oldest records are evicted first.
Eviction never removes library links, decisions or source receipts. Up to three bounded raster images are stored inline; unavailable or oversized
images keep their alternate text. Article rendering makes no remote requests.

Mozilla Readability runs against a real DOM inside an isolated WebKit process.
Bundled JavaScript and a sanitizer avoid a server or an installed Node/Python
runtime. Source HTML is inert; source scripts never execute. Extracted article
rendering disables content JavaScript and navigation opens approved web links
externally. X posts use a separate nonpersistent official embed, explicitly
labeled as live, and keep only an embed reference locally. Native structured
rendering through a paid X API remains deferred.

Requests and completions bind to account identity. UI selection generations
reject late results for another link or account. Sign-out clears the visible
reader and cancels active jobs. Each account retains its own cache and pending
library events; a new account cannot inherit another account's content.

Recovery: stop the collector before copying its library directory. Keep SQLite
WAL/SHM files with their database. The content database alone is disposable and
may be removed while stopped; reopen the app and select a saved link to fetch
again. Preserve the library database and all account-selection metadata.
