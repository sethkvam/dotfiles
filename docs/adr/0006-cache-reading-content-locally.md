---
status: accepted
---

# Cache reading content locally

On 2026-09-19 the owner approved in-app reading and a local content
cache, superseding the initial exclusion of an article reader.
[ADR-0009](0009-save-reading-content-before-opening.md) supersedes this decision
for retention, download timing, retry, bulk download, and X presentation. Opening, fetching,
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

ADR-0009 now governs download timing, retries, retention, storage failure,
and bulk/removal controls. Selection reads a local snapshot or its download
status without starting a request. Saved copies remain until explicit removal.
Bodies still obey the 512 KiB sanitized-body bound and bounded inline raster
image retrieval.

Mozilla Readability runs against a real DOM inside an isolated WebKit process.
Bundled JavaScript and a sanitizer avoid a server or an installed Node/Python
runtime. Source HTML is inert; source scripts never execute. Extracted article
rendering disables content JavaScript and navigation opens approved web links
externally. X posts follow the same bounded public retrieval path. An inaccessible post
is reported as unavailable; an old embed reference is not a saved copy.
Video remains an explicit online action through Open original.

Requests and completions bind to account identity. UI selection generations
reject late results for another link or account. Sign-out clears the visible
reader and cancels active jobs. Each account retains its own cache and pending
library events; a new account cannot inherit another account's content.

Recovery: stop the collector before copying its library directory. Keep SQLite
WAL/SHM files with their database. The content database contains durable downloads and queue state. Preserve it
with the account directory; deleting it removes saved copies and pending work. Preserve the library database and all account-selection metadata.
