# Source collection boundary

`SQLiteMessagesSource` opens the explicitly supplied file with `SQLITE_OPEN_READONLY`,
checks `sqlite3_db_readonly`, and binds the exact selected chat ROWID in each
message query. The picker reads only chat metadata. SQLite's normal WAL handling
is retained; `immutable=1` would hide live updates and is deliberately absent.
This private Messages schema is an integration assumption, not a supported Apple
Messages ingestion API. Missing schema produces a visible failure.

`CollectorPipeline.collect` fixes its initial floor at 14 days before the first
successful scan. Every subsequent scan reconciles that entire admitted range;
`importPreviousMonth` extends the floor one Gregorian calendar month in UTC only
when the entire library transaction commits. Repeating a scan is safe. Repeating
the explicit history action imports the next preceding month. Sent rows are the
authoritative source of intent; a received-only mirror is excluded until its sent
row appears. Different sent GUIDs never collapse by text or timestamp proximity.

The transaction stores salted opaque receipts, derived occurrence events, outbox
IDs and boundaries together. A changed body can add a previously missing link to
its original occurrence; it never creates a resend or deletes a previously saved
link. Unknown formats remain marked for retry and all admitted rows are decoded
again, allowing a later body update or decoder improvement to recover them.
Eligible non-link physical lines now persist in the Mac-only localTexts field;
text never enters cloud events or logs. Source GUIDs and decoder diagnostics
remain transient. See [local text collection](../docs/TEXT-COLLECTION.md).

Occurrence identity uses an HMAC-SHA256 of the stable source GUID, keyed by the
account's stable opaque identity and a versioned domain. It is independent of
local installation salt and chat ROWIDs, so reinstall/cloud restore followed by
source replay preserves decisions. Different accounts produce distinct identities.
Outgoing rows without a GUID pause collection rather than falling back to an
unstable SQLite row number. Source events always use clock zero and the fixed
`messages-collector-v1` device marker; their original source date is rounded to
the nearest millisecond to stabilize SQLite/Date/JSON representation. Repeated
imports therefore reconstruct identical event payloads. This assumes the source
GUID and timestamp themselves remain unchanged; a genuine source timestamp edit
is not silently rewritten. The separate random local salt protects body receipt
fingerprints and does not participate in synchronized identity.

## Decoding

Plain text uses Apple's `NSDataDetector`, retaining the exact matched URL spelling.
Encoded attributed bodies use secure keyed Foundation decoding or a pinned,
bounded pure Swift typedstream parser from Madrid. Legacy archives never invoke
`NSUnarchiver`; archived class names remain data. Only an attributed-string root
and its explicit link attributes are accepted. The archive size cap is 2 MiB;
the Swift parser also bounds recursion, references and type declarations. An
Objective-C exception boundary protects the secure keyed path. Damaged or
unsupported data returns retry status. LinkPresentation's secure `LPLinkMetadata` decoder
extracts the original page URL (or URL fallback), excluding preview image URLs.
Unknown Messages-specific rich-link wrappers remain retryable rather than being
searched as arbitrary bytes. Plain links are saved even if another payload needs
retry. There is no string-slicing or regex-over-binary fallback.

The vendored parser's exact commit, MIT license and small local hardening patch
are recorded in `TypedStream/PROVENANCE.md`. Synthetic malformed-size, depth,
truncation and mutation tests exercise its boundary; they are not exhaustive
fuzzing or complete real-world Messages format coverage. Unknown legacy archive
types remain retryable. No archived Objective-C class is instantiated on the
legacy path, including rejected roots.

Reviewed sources (2026-09-16):

- [SQLite open flags](https://www.sqlite.org/c3ref/open.html)
- [SQLite read-only connection check](https://www.sqlite.org/c3ref/db_readonly.html)
- [Apple NSDataDetector](https://developer.apple.com/documentation/foundation/nsdatadetector)
- [Madrid standalone TypedStream](https://github.com/mattt/Madrid/tree/11ec80cb67700e47948f90cef6de38bce4dbfb12/Sources/TypedStream)
- [Apple secure keyed decoding](https://developer.apple.com/documentation/foundation/nskeyedunarchiver)
- [Apple LPLinkMetadata](https://developer.apple.com/documentation/linkpresentation/lplinkmetadata)
- [Apple CryptoKit HMAC](https://developer.apple.com/documentation/cryptokit/hmac)
- [python-typedstream](https://github.com/dgelessus/python-typedstream) was considered;
  a Python runtime and cross-language packaging were unnecessary with the
  standalone Swift parser.

Tests use only generated SQLite databases and Foundation archives. No personal
Messages database, access permission, provisioning or CloudKit account is used.
