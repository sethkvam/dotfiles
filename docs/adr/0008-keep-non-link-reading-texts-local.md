---
status: accepted
---

# Keep non-link reading texts local

The owner authorized automatic import of non-link messages from the same
explicitly selected self-conversation and existing import window, split only by
physical line breaks. Each nonempty trimmed line is an independent reading item
identified by source message and physical line position. Resends remain distinct;
replays and backfills preserve existing decisions.

This extends ADR-0003's link-only collection scope and ADR-0004's assumption that
all bodies remain only in Messages: eligible text lines may now be persisted in
Later's Mac-local account store. It does **not** expand the approved CloudKit
payload. No text content or text decision is synchronized until the owner
approves the exact proposed payload and a separate implementation is validated.

Use an optional local text field in store envelope version 3, committed with
existing source receipts in the single-writer SQLite transaction. Keep the
ReadingEvent schema and cloud outbox unchanged. Reuse native presentation and
explicit read/dismiss/restore/undo behavior, with Unread Links and Unread Texts
sections. Show the Mac-only boundary on iPhone, with locally seeded synthetic
text for UI validation only.

See [local text contract](../../apps/ReadingList/docs/TEXT-COLLECTION.md) and
[unapproved payload proposal](../../apps/ReadingList/docs/TEXT-SYNC-PROPOSAL.md).
