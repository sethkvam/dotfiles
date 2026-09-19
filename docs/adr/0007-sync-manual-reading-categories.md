---
status: accepted
---

# Synchronize manual reading categories

The owner approved manual categories after local content reading on 2026-09-19.
A category has a stable random ID, name and optional color. A link may belong to
multiple categories. Assignments reference the exact saved URL, including query
parameters; they survive every reading decision, Undo and later self-text.
Deleting a category never deletes reading links or occurrence history.

Use three additional immutable ReadingEvent kinds in the existing private
CloudKit record type and durable pending queue: categoryDefinition,
categoryDeletion and categoryAssignment. Definitions contain name/color;
assignments contain an explicit true/false register. Definition/deletion records
have no URL or occurrence identity. Category records contain no source receipts,
Messages metadata or article content. Each device persists offline changes in
its own account store before acknowledging them to the UI.

Concurrent renames and assignment/removal changes resolve by the existing total
order `(Lamport clock, device ID, event ID)`. A causally later operation advances
past observed clocks. A concurrent removal is not inherently stronger than an
assignment; the greatest tuple wins, consistently in either delivery order.
Any deletion permanently tombstones its category ID, regardless of timestamp or
clock. Delayed renames and assignments cannot resurrect it. Creating the same
name again makes a new ID. Immutable tombstones are retained without compaction.
Assignments delivered before their definition or saved occurrence are retained
but become visible only when both dependencies exist. Projections sort by stable
names/IDs and exact URLs, independent of locale or arrival order.

The store migrates envelope version 1 to 2 in its existing atomic transaction.
Events, device identity, clocks, source selection, receipts, checkpoints, outbox
and change token keep their decoded values. The separate content cache is not
opened by migration. Unsupported envelope versions fail without rewriting their
payload. SQLite may still open WAL/create its table metadata before detection.

Only new category event kinds carry schemaVersion 2. Legacy events keep their
original wire shape and nil version; adding an ignored optional version to them
would break equality after older-client re-encoding. Category payloads validate
kind-specific shape and bounds. Future schema versions fail before cloud page
and token commit. Old apps reject the version-2 local store or unknown category
kind in the same CloudKit record type, preserving the prior page token. Upgrade
all clients before using category synchronization. No new live cloud schema is
provisioned by this change.

Request-ID replay checks happen before current category existence/deletion
checks, with full payload comparison. A retry of a previously accepted operation
returns its original receipt even after deletion; it does not append new work.
Account isolation, per-round-trip cloud identity checks and queue recovery remain
unchanged. Fixture transport tests establish replay/convergence locally; real
CloudKit delivery and physical-device account switching remain external checks.

Recovery: back up the full stopped library directory with WAL/SHM files. Reopen
with this or a newer app after migration. An older app cannot operate on the
upgraded envelope. To downgrade, restore a complete pre-upgrade backup while
stopped; that loses later local changes, so prefer upgrading the other client.
Do not delete category tombstones, outbox entries or tokens to resolve sync.
