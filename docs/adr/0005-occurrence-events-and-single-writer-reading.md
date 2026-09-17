---
status: accepted
---

# Use occurrence events and one Mac reading writer

The authorized native reading build must preserve unseen newer self-texts through
offline decisions, duplicate scans, account changes, and interrupted sync. A
mutable link row with last-writer-wins cannot express those rules.

Use immutable derived events and a deterministic projection shared by Mac and
iPhone. The original URL spelling is the grouping key; do not canonicalize query
parameters, fragments, path case, trailing slashes, or percent encoding.

An occurrence is identified by account-keyed HMAC of a versioned domain and the
stable Messages GUID. Conversation row IDs and local device IDs are excluded.
This reproduces identities when a fresh Mac store recovers cloud data and
reimports the source. Occurrence events have constant writer/clock fields and
source timestamps rounded to milliseconds. Raw source IDs remain local.

The newest occurrence wins by `(source date, opaque occurrence ID)`. Read,
Dismiss, and Restore reference exactly the occurrence observed. A delayed action
on an older occurrence never changes the newest one's state. Within one
occurrence, order decisions by `(Lamport clock, device ID, event ID)`; the
lexicographically largest tuple wins. A locally created action increments beyond
all observed clocks. Concurrent choices therefore converge independent of arrival
order; the policy does not infer human time from drifting device clocks.

Undo is an immutable cancellation of one exact decision from the same device.
The previous surviving decision becomes effective, or unread if none remains.
Undo arriving before its decision is retained, and cannot cancel another device's
unseen decision or another occurrence. Titles are separate metadata events and
never manufacture reading intent.

SQLite owns one transactional state envelope: events, pending cloud IDs, cloud
change token, and local source receipts/checkpoints. FULL synchronous WAL commits
keep receipt, derived data, and pending work inseparable. The envelope is small
and auditable for one personal library; it trades efficient incremental queries
for simple atomic recovery. Do not compact immutable decisions without a separate
review of cross-device causality and recovery.

Only the bundled Mac collector opens the Mac store or sync engine. The window
uses a same-user Unix socket inside a private directory. A process-wide flock
prevents simultaneous helper writers. SMAppService registers the bundled agent
for owner-enabled login/background operation. Direct demo launch uses the same
helper. iPhone owns its own account store and sync coordinator.

The source scans the admitted interval (fixed initial two-week floor) on each
five-minute wake. Full reconciliation catches late inserts and changed bodies;
receipts and undecodable records remain retryable. Each older-month import
extends that floor one calendar month. Outgoing self-text GUIDs are authoritative:
received mirrors never originate intent, and two outgoing GUIDs are never
collapsed by similar text or close timestamps. A received-only representation
waits for the outgoing copy and is not yet collected.

CloudKit's private database stores only immutable ReadingEvent payloads in an
account-specific custom zone. It never receives conversation IDs, message GUIDs,
raw text, decoding receipts, or source checkpoints. The same coordinator uses a
fixture transport in tests and CKDatabase in signed Cloud builds. Fetch pages
and tokens commit together; per-record acknowledgments remove pending IDs only
after successful writes. Token expiry/zone recovery replay all local events
idempotently. Unexpected payload collisions or deletions stop that sync pass.

Every asynchronous cloud operation checks account identity before and after it;
account-change generations reject stale callbacks. Account-specific zone names
add a guard against in-flight writes after account changes. Each account has its
own SQLite file and queue. Explicit sign-out preserves the last cache read-only;
transient offline status permits local work on the last confirmed account.
Commands also bind to the account shown by the UI. New accounts cannot inherit a
previous account's selected conversation or pending decisions. Demo and unsigned
local data are never silently promoted into cloud stores.

Apple's account switching during a real in-flight CloudKit operation remains a
physical two-account verification boundary. Live private cloud, source schema,
permission attribution, signing, and background registration require owner checks.
See `apps/ReadingList/docs/VALIDATION.md` and `OWNER-SETUP.md`.
