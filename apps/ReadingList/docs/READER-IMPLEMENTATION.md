# Local reader contract

This document records the shipped reader boundary. The design decision is
[ADR-0006](../../../docs/adr/0006-cache-reading-content-locally.md).

`ContentSnapshot`, `ContentFetch`, and `ContentReply` in
`Core/ContentModels.swift` are the content wire types. Article snapshots contain
sanitized HTML; tweet snapshots contain only the exact saved URL used by the
official live embed. Content is keyed by the account and exact URL, including
query parameters.

Content lives in a separate account-owned SQLite cache. It is not part of the
immutable reading-event envelope, ordinary library snapshots, CloudKit records,
or sync payloads. The cache is disposable and may be rebuilt without changing
links, decisions, receipts, checkpoints, outbox entries, or change tokens.

The service admits only URLs already saved in the library. Content requests
return one bounded `ContentReply` under `ServiceReply.content`; ordinary
`snapshot` replies contain no article body. Retrieval is asynchronous and
bounded, with at most two jobs per service. Loading resumes through polling;
failed refreshes retain the last usable snapshot and expose a stale state.
Failure backoff is bounded and there is no unattended retry loop.

`LibraryModel` exposes `content` and `contentURL`. Selection-bound calls use the
current account generation:

```swift
await model.loadContent(for: item, refresh: false, expectedGeneration: generation)
model.clearContent()
```

`loadContent` accepts a result only when account, exact URL, selection, and
generation still match. Sign-out clears visible content and cancels the active
selection. Reading and refresh never call `decide` or create an occurrence.

Article rendering uses an isolated WebKit process with content JavaScript and
remote content requests disabled. Sanitized HTML may contain bounded inline
raster images. HTTP(S) links open externally. X posts use a separate
nonpersistent official embed, are labeled live, and are never treated as an
offline cached article. No paid X API is required.

The content cache has bounded body, record, payload, and image limits. Cache
eviction never removes library links. Recovery copies the stopped library
directory with its SQLite WAL/SHM files; the content cache alone may be removed
and regenerated. Synthetic demo fixtures and explicit short test roots are the
only test inputs; personal Messages data is out of scope.
