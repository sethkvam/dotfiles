# Private CloudKit boundary

`AccountStoreSelector.select(using:)` returns the current account's store plus
`canSync` and `canMutate`. Runtime enforces `canMutate` for collection and reading decisions. Cloud work
verifies the account is currently available before every round trip. Temporary network failure reopens the last confirmed store;
explicit sign-out preserves its read-only cache and persists that lock. A new
account opens a different SHA-256-named SQLite file. The selector is local only.

Construct `CloudKitTransport(containerIdentifier:)` only in an explicitly
configured cloud build. Its initializer creates `CKContainer`; demo mode and
tests must never construct it. Run one `SyncCoordinator(store:transport:)` per
selected store. `run(force:now:)` returns and persists `SyncStatus`; regular
wakes respect durable retry deadlines, while explicit retry may use `force`.

The private database contains a custom zone named `ReadingEvents-<account hash>`.
The sole record type is `ReadingEvent`, with a `payload` Bytes field containing
the JSON-encoded immutable event. Record name is the event ID. There are no raw
messages, conversation/source IDs, source receipts, import boundaries, or local
status fields in cloud records. Decisions and undo are additional events.

Every request checks the account before and after asynchronous work, and account
notifications invalidate in-flight generations. Upload never creates a zone;
an account-specific zone prevents an account swap from targeting the other
account's normal zone. CloudKit controls authentication during an in-flight
request; local tests cannot prove service behavior. Run the owner account-switch
matrix with synthetic data before trusting cross-device use.

Incoming pages and their tokens commit together. Record identity conflicts fail
without advancing the token. Successful upload results acknowledge individually;
interrupted acknowledgements safely replay using immutable record comparisons.
Expired tokens replay from the beginning; recreated zones requeue all local
history. The app never deletes remote events; an unexpected remote deletion is
reported as an integrity failure and preserves local history.

Owner provisioning still requires a paid team, an owned iCloud container,
CloudKit entitlements on the phone and collecting Mac helper, the matching
private-database schema/environment, and synthetic real-device tests. No account,
container, entitlement, or schema is provisioned by these sources or tests.

API references verified against the installed Xcode SDK and Apple documentation:
[record zone changes](https://developer.apple.com/documentation/cloudkit/ckdatabase/recordzonechanges(inzonewith:since:desiredkeys:resultslimit:)),
[per-record modification results](https://developer.apple.com/documentation/cloudkit/ckdatabase/modifyrecords(saving:deleting:savepolicy:atomically:)),
[CloudKit setup](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app).

The v3 store also contains Mac-only `localTexts`. This field and all text actions are separate from ReadingEvent and never enter the outbox, including token expiry/zone recreation. See [the unapproved text-sync proposal](../docs/TEXT-SYNC-PROPOSAL.md).
