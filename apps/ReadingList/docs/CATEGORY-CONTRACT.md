# Manual categories contract

The accepted design is [ADR-0007](../../../docs/adr/0007-sync-manual-reading-categories.md).

A category has a stable random ID, a name, and an optional color. A saved exact
URL may have multiple categories. Deleting a category retains every link,
occurrence, decision, and history record; it permanently retires that category
ID. Recreating the same name creates a new ID.

Categories use the existing immutable `ReadingEvent` envelope and private
CloudKit record type. The event kinds are `categoryDefinition`,
`categoryDeletion`, and `categoryAssignment`. Category events use
`schemaVersion == 2`; legacy events retain their original nil schema version
and byte shape. Definitions and deletions have empty URL and occurrence fields.
Assignments reference the exact saved URL and have an explicit Boolean register.
Category payloads validate kind-specific fields and bounds before storage or
sync.

The store upgrades envelope version 1 to version 2 atomically while preserving
all existing values, outbox entries, checkpoints, tokens, and device state.
Unsupported versions fail closed before payload rewrite. Category events enter
the existing durable outbox; unsupported cloud pages retain the prior change
token. The separate reader cache is never opened by this migration.

Projection resolves definitions by `(Lamport clock, device ID, event ID)`.
Deletion is an irreversible tombstone regardless of delivery order. A delayed
rename or assignment cannot resurrect a deleted or unknown definition.
Assignments are one Boolean register per `(exact URL, category ID)` and the
greatest tuple wins; removal is not implicitly stronger than assignment.
Assignments received before their definition or saved occurrence remain stored
but are not visible until both dependencies exist. Projection ordering is
deterministic by category name/ID and exact URL.

The store operations are:

```swift
setCategory(id:name:color:requestID:) -> ReadingEvent
deleteCategory(id:requestID:) -> ReadingEvent
assignCategory(url:categoryID:assigned:requestID:) -> ReadingEvent
```

Request-ID replay checks compare the complete payload before current existence
or deletion checks. A replay returns the original receipt and does not append
new work. Account checks, queue recovery, and cloud page/token atomicity remain
in force.

The service carries category fields in `ServiceRequest` and returns
`categories: [Category]` and `assignments: [ItemCategory]` in every ordinary
snapshot and mutation reply. `LibraryModel` exposes the projected values and
generation-bound methods:

```swift
await model.setCategory(id:name:color:expectedGeneration:)
await model.deleteCategory(_:expectedGeneration:)
await model.assignCategory(_:to:assigned:expectedGeneration:)
```

The UI filters All, Uncategorized, or one category across Unread and History.
The manager creates, renames, and deletes categories with confirmation that
links remain. The reader supports multiple assignment toggles per exact URL.
Mutation failures remain visible and account/busy guards disable the controls.
