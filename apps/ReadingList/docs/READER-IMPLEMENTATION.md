# Saved reader contract

[ADR-0009](../../../docs/adr/0009-save-reading-content-before-opening.md) owns the
current download behavior. ADR-0006 remains the source for account isolation,
exact URL identity, bounded retrieval, and reading-decision separation.

The account-owned content SQLite database stores readable snapshots and durable
download intent. Existing library links form the upgrade baseline. New collected,
manual, and synced URLs queue automatically. Opening reads the local record only.
Download now and Refresh request retrieval explicitly; Refresh preserves the
prior usable copy on failure. Download all includes History, skips saved copies,
and supports cancellation and retry. Canceled work stays canceled after restart.

Saved copies remain until Remove download or Remove all downloads. Storage usage
is shown in the library. Storage errors pause writes without evicting copies.
Automatic work waits for an unmetered network; bulk cellular use requires an
explicit choice. Mac work continues in the collector and phone work resumes
when the app runs again.

The reader renders sanitized, inline-only HTML in an isolated WebKit view with
no remote subresource loads. Partial readable saves identify missing media. X
posts follow the bounded public retrieval path and are shown only when readable
content is extracted; unsupported or inaccessible sources are reported as
unavailable. Video is opened online through Open original. No content enters
CloudKit or a reading decision.
