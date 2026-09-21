# Native Reading Library implementation contract

Authorized 2026-09-16. Lead owns Core, Runtime, project/configuration, integration,
ADRs and delivery. Ingestion agent owns Ingestion and Tests/IngestionTests.swift.
Sync agent owns Sync and Tests/SyncTests.swift. UI agent owns UI and UITests.
Agents do not commit, generate project files, or delegate further.

Swift 5 language mode; macOS 14 / iOS 17 minimum. Foundation, SQLite3, CloudKit,
SwiftUI and ServiceManagement. No remote service or task inbox dependency.
Sources compiled together in Xcode; SPM module is ReadingCore for tests.

## Shared data (Core/Models.swift)

All types Codable/Equatable/Sendable unless noted; public initializers.
ReadingState: unread, read, dismissed.
ReadingEvent: id:String, url:String, kind: EventKind (occurrence, decision, undo,
metadata), occurrenceID:String, occurredAt:Date, clock:Int64, deviceID:String,
state:ReadingState?, targetEventID:String?, title:String?.
LibraryItem: id exact URL, url, title:String?, domain:String, occurrenceID:String,
latestDate:Date, state:ReadingState. displayTitle URL fallback.
LibraryProjection.items(events:[ReadingEvent]) -> [LibraryItem], newest first.
OpaqueIdentity.hash(String) -> SHA256 hex.

Occurrence identity comes from an account-keyed HMAC of the outgoing Messages
GUID. The event ID also incorporates the exact URL, so multiple links in one
message remain separate. Identities survive a fresh installation under the same
account. Local receipt fingerprints use a separate random salt and never sync.
One exact URL is one item; no URL canonicalization. Latest occurrence ordered by date then ID.
Decisions apply ONLY to their occurrence. Order concurrent decisions by Lamport
clock, device ID, event ID, lexicographically largest wins. A causally later
command advances beyond all observed clocks. Undo is an immutable tombstone for
one exact decision, restoring the previous surviving decision. It never targets
another device's unseen action. Arrival order is irrelevant. Metadata does not
create occurrences or change state. Events are immutable and merged by ID;
conflicting payload under same ID is an error, never silently overwritten.

## Durable store (Core/LibraryStore.swift)

LibraryStore is a synchronous final class with an internal recursive lock;
methods serialize SQLite transactions. Init(url:URL, accountID:String).
Read snapshot() throws -> StoreSnapshot.
transaction<T>(_ body: (inout StoreSnapshot) throws -> T) throws -> T.
merge(_ events:[ReadingEvent], enqueue:Bool) throws.
decide(url:String, occurrenceID:String, state:ReadingState,
 requestID:String = UUID().uuidString) throws -> ReadingEvent.
undo(eventID:String, requestID:String = UUID().uuidString) throws -> ReadingEvent.
StoreSnapshot: version:Int=1, accountID:String, deviceID:String, clock:Int64,
events:[ReadingEvent], pendingEventIDs:Set<String>, cloudToken:Data?,
local: [String:String]. `local` stores source IDs, checkpoints, decoder
receipts, status, and explicitly authored device-local item notes. Imported
message bodies use only the separate localTexts records. All receipt/event/outbox/checkpoint
updates must be in the same transaction. StoreSnapshot.insert(event,enqueue)
throws validates event identity and merges idempotently, advancing clock.
Store files are account-isolated. Demo account is never promoted to cloud.
Incoming cloud page and token commit together. Outbox acknowledgment only after
remote success; successful remote writes can safely replay after interruption.

## Ingestion seam

SourceMessage: local ID/GUID, date, direction, plain text, attributed body,
optional rich-link payload; raw bodies are transient.
MessagesSource protocol / SQLiteMessagesSource configured with explicit file URL
and exact conversation ID; picker returns metadata only, never message bodies.
CollectorPipeline(source,store) scans selected range, decodes, extracts,
transactionally records receipts and derived occurrences/pending sync work.
Pipeline never accesses real Messages in tests. Catch unknown encoding and retry.
Prefer outbound self-texts as authoritative intent: received mirrors never create
an occurrence. Never collapse two outbound GUIDs by text/time proximity.
Full reconciliation of admitted date ranges (initial previous 14 days with fixed
floor; older month imports extend floor) detects late rows/body changes regardless
of checkpoint. Pending unknown formats retained/retried. No timestamp-only skip.
Legacy typedstream parsing uses the pinned, bounded Madrid implementation;
secure keyed Foundation and LinkPresentation decoding are separate paths.

## Sync seam

SyncCoordinator owns transport round trips, with mockable CloudTransport and real
CloudKit private custom-zone transport. Account identity MUST be checked before
and after asynchronous work; callbacks from a previous account cannot commit or
acknowledge in another store. Sign-out pauses cloud; preserve offline cached data
for last known account while never uploading it under a new identity. Network
failure may use cached account; an explicit change must isolate/lock old data.
No raw source fields in records. Schema: immutable ReadingEvent payload only.
No last-writer-wins mutable link row. Real cloud path opt-in configured build;
demo/default local path never initializes CKContainer or requires entitlements.
Zone recreation and expired change tokens requeue all local events before retry.

## UI / runtime seam (Runtime/LibraryModel.swift)

@MainActor @Observable final class LibraryModel:
items:[LibraryItem], collectionStatus:String, syncStatus:String,
errorMessage:String?, undoEventID:String?, undoMessage:String?, isBusy:Bool,
isDemo:Bool, conversations:[ConversationChoice], selectedConversationID:String?
ConversationChoice Identifiable: id:String, title:String (metadata only).
func refresh() async; func decide(_ item:LibraryItem, state:ReadingState) async;
func undo() async; func clearUndo(); func importPreviousMonth() async;
func collectNow() async; func loadConversations() async;
func selectConversation(_ id:String) async; func enableBackground() async;
func seedDemo() async; func simulateFailure() async.
func open(_ item:LibraryItem) opens original URL without a decision.
LibraryRootView(model:LibraryModel) is app root view. UI owns no persistence.
Lead places LibraryModel in Runtime to avoid ownership collision.
Mac runtime sends JSON command requests to one bundled helper over a mode-0600
Unix socket inside mode-0700 Application Support directory. Helper holds flock
for its lifetime; no UI/sync writer in Mac process. SMAppService agent supports
window closed operation. Dev/demo can launch same embedded helper directly.
Phone owns its local store and sync coordinator. UI refresh does not rewrite data.

## Validation

swift test --package-path apps/ReadingList --scratch-path /tmp/reading-tests
uses pure/synthetic fixtures, no personal Messages, no real cloud.
Lead generates Xcode project and builds LaterMac / LaterPhone, launches native
Mac and iPhone simulator, runs XCUI tests/captures. Cloud membership, signing,
Messages permissions and physical device validation are owner-only gates.

## Local content (2026-09-20)

ADR-0009 supersedes ADR-0006's on-open fetch, eviction, stale-age, and live
embed behavior. The account-owned content database stores durable local copies
and queued work. Opening never changes a reading decision. New URLs queue automatically; existing
library URLs wait for Download all. Bulk includes History and skips saved and
partial copies. Explicit cancellation persists; interrupted work resumes.
Transient errors retry up to three attempts. Storage failures pause downloads
without removing usable content. Removal suppresses automatic redownload.

Each device owns its content. Ordinary snapshots, CloudKit records, and library
events contain no article bodies. The service admits only saved exact URLs,
limits retrieval concurrency to two jobs, verifies account identity after
asynchronous work, and never creates reading decisions. Sanitized saved HTML
uses inline images only. Unsupported public sources, including inaccessible X
posts, show an unavailable download state. Under the owner's 2026-09-20 amendment,
supported X post URLs additionally load a separately labeled live embed. The
existing saved copy remains above it. Live reload changes no reading/download
state; failed online embeds leave saved text available. The two WebViews use
separate nonpersistent contexts, and summary requests use saved text only.

## Manual categories (2026-09-19)

See CATEGORY-CONTRACT.md and ADR-0007. Store envelope version 2 is an atomic
upgrade of version 1 with every existing value preserved. Legacy event kinds
retain their original nil schema version and validation. New category event
kinds require schemaVersion 2 and validated kind-specific fields. All category
operations enter the same immutable private-cloud outbox, and fetched pages with
unsupported records retain the prior token. Category bodies/assignments do not
enter the content cache. Tombstones permanently retire category IDs; assignment
registers use the existing Lamport/device/event total order and exact URL keys.

## Local non-link text extension (2026-09-19)

[TEXT-COLLECTION.md](TEXT-COLLECTION.md) supersedes the earlier no-local-body assumption for non-link text lines only. Envelope version 3 adds optional localTexts and migrates v1/v2 atomically. ReadingEvent and its cloud wire schema remain unchanged. Texts use local immutable line records and independent ordered decisions/undo receipts. LibraryItem adds optional textBody, sourceMessageID and linePosition for the native presentation. Only synthetic demo text appears on iPhone until explicit payload approval and a separately validated sync implementation.


## Manual items and notes (2026-09-20)

See MANUAL-ITEMS.md. `createItem` atomically inserts a regular link occurrence or
one local text record, plus local notes. A stable request UUID makes creation
replay-safe; new requests are intentional occurrences. `notes` returns one
item's device-local notes separately from snapshots. `saveNotes` compares the
editor's original value to avoid losing a newer edit. Notes remain in the existing
local map and never enter events/outbox/content. UI drafts bind their initial
account generation and save explicitly. No new CloudKit fields or store schema.

## Summary titles (2026-09-20)

[SUMMARY-CONTRACT.md](SUMMARY-CONTRACT.md) defines version 4 title events and store
migration, owner-action precedence, Mac-only public-source generation, and the
separate machine-local settings/accounting database. CloudKit now accepts validated
version 3 category-parent records as well as version 4 summary records. Publisher
metadata remains separate; private text and notes do not enter provider requests.
