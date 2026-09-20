# Proposed private CloudKit text payload — approval required

**Not approved. Not implemented. Text-content synchronization remains off.**
This is the exact proposed expansion for review, not a change to the existing
link record schema. Approval would authorize a subsequent implementation and
validation of this payload, not publication to a public database.

Destination: the current signed-in owner's `CKContainer.privateCloudDatabase`,
inside the existing account-scoped `ReadingEvents-<account hash>` custom zone.
New record type: `TextEvent`. Record name: payload `id`. Its sole app-defined
field is `payload` (CloudKit Bytes), containing UTF-8 JSON. CloudKit also manages
its usual record ID, zone ID, change tag, creation/modification timestamps and
creator/modifier system metadata. Existing `ReadingEvent` records stay unchanged.

The exact allowed JSON fields by kind are shown below using **synthetic** values.
Timestamps are integer Unix milliseconds. `sourceMessageID` is the existing
account-keyed opaque HMAC of the source GUID, never the GUID itself. `itemID`
is the stable local text identity. `position` is the zero-based physical line
position before empty lines are removed. The same message's lines share the
opaque source ID and timestamp, preserving grouping and order.

## Imported line

One immutable event per eligible line. `body` is the complete trimmed line,
including its original words, punctuation and emoji. All backfilled lines in the
configured import window would be eligible, including read/dismissed history.
No surrounding message text or omitted blank lines would be included.

```json
{
  "schemaVersion": 1,
  "id": "text-occurrence:<item digest>",
  "kind": "occurrence",
  "itemID": "local-text:<item digest>",
  "sourceMessageID": "<account-keyed opaque message HMAC>",
  "position": 2,
  "occurredAtMilliseconds": 1789776000000,
  "body": "Book haircut ✂️",
  "clock": 0,
  "deviceID": "messages-text-collector-v1"
}
```

## Explicit read, dismiss, or restore

`state` is exactly `read`, `dismissed`, or `unread`. No body or source fields are
repeated. `clock` and opaque `deviceID` use the existing deterministic conflict
ordering. One item is one occurrence, so a decision never clears a resent item.

```json
{
  "schemaVersion": 1,
  "id": "<decision UUID>",
  "kind": "decision",
  "itemID": "local-text:<item digest>",
  "occurredAtMilliseconds": 1789776060000,
  "clock": 42,
  "deviceID": "<opaque device UUID>",
  "state": "read"
}
```

## Undo

```json
{
  "schemaVersion": 1,
  "id": "<undo UUID>",
  "kind": "undo",
  "itemID": "local-text:<item digest>",
  "occurredAtMilliseconds": 1789776120000,
  "clock": 43,
  "deviceID": "<opaque device UUID>",
  "targetEventID": "<decision UUID>"
}
```

There are no other app fields: no conversation ID, handle/contact data, raw
Messages GUID, complete multiline source body, attachment, source fingerprint,
receipt, import boundary, local path, or analytics. Read/dismiss/undo history is
retained under the same immutable-event policy as links; dismissing does not
erase content from private iCloud. Text remains excluded from external AI
services, public publishing, metadata fetches and logs. iCloud storage is an
expansion beyond the current Mac-only boundary; “private database” does not mean
Mac-only storage or establish an end-to-end encryption guarantee.

If approved, existing local decisions would be converted in preserved order to
these immutable events (with conversion-time timestamps, since local decisions
do not record wall-clock time). Source timestamps remain the original dates.
A separate feature implementation must test that conversion, cross-device
conflicts, old-client handling, account changes, and real CloudKit behavior
before enabling sync. No runtime toggle or automatic upload is added here.

References: Apple's [private database](https://developer.apple.com/documentation/cloudkit/ckcontainer/privateclouddatabase)
and [CKRecord fields and system metadata](https://developer.apple.com/documentation/cloudkit/ckrecord).
