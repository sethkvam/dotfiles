# Local self-texts

Implemented 2026-09-19. Non-link text collection is authorized; sending text
content to iPhone or CloudKit is **not approved and is not implemented**.

The existing Mac collector reads only the explicitly selected conversation and
its existing admitted window. Outgoing GUIDs remain authoritative; received
mirrors never originate items. The Messages query and selection are unchanged.
Every collection reconciles the entire window, including receipts previously
marked decoded by the link-only importer. Import previous month extends the
same floor, for links and texts together.

The existing decoder first inspects plain text, attributed text and rich-link
metadata. Messages containing links stay on the existing HTTP/HTTPS link path;
other detected link types are excluded from text import without changing link
import behavior. Unknown archives retry instead of being classified as link-free.
For eligible messages, use plain text when nonempty, otherwise the decoded
attributed body; never concatenate the two representations. Foundation physical
line enumeration handles LF, CRLF, CR and Unicode line/paragraph separators.
Trim surrounding whitespace, skip empty lines, and preserve all remaining text.
No splitting by character, sentence, or display wrapping occurs.

A text ID is `local-text:` plus SHA-256 of the versioned text namespace,
account-keyed source-message identity, and zero-based physical line position
(including empty lines). The body is not used as identity. Two equal lines have
different positions; a resent message has a different outgoing GUID. Existing
items are immutable on replay, including their decisions; a later edit at an
already imported position does not rewrite the original item. New positions
can be admitted by a subsequent scan. Dates sort descending, then opaque source
identity for ties, then line position ascending within each source message.

## Persistence and privacy

Store envelope version 3 adds optional `localTexts` with records, independent
decisions, and undo receipts. Versions 1 and 2 migrate in the existing SQLite
transaction, preserving events, outbox, token, local receipts, account/device
identity, categories and reading decisions. Text import and source bookkeeping
commit atomically. Existing clients reject version 3 rather than dropping local
texts; stop/relaunch the app and embedded collector together when installing.
Keep an owner-managed backup before upgrading a personal store; no downgrade
conversion is included.

`localTexts` never enters `ReadingEvent`, the outbox, CloudTransport, title
metadata retrieval, article extraction, analytics, or logs. It is readable only
in the account-owned local store and the existing same-user Mac socket. The
store retains its existing directory/file permissions. Text decisions and undo
receipts stay local as well, including during cloud zone recreation and token
replay. Do not export a real store or UI screenshot as a test fixture.

Unread Links and Unread Texts are separate navigation destinations: sidebar
entries with unread counts on Mac, and choices in the view menu on iPhone.
Links retain URL grouping and occurrence decisions; texts list each line
separately. Search filters the selected destination; History includes both.
Category filters apply to links. Choosing Unread Texts clears a category filter;
choosing a category from that destination switches back to Unread Links. Text details use
native selectable text and the existing explicit decision controls. Viewing
never creates a decision or fetches content. iPhone shows the section and the
Mac-only explanation. Its synthetic demo is seeded locally, not synchronized.

## Decoding status

“Not fully decoded (retried each collection)” counts sent messages for which at
least one encoded body or rich-link payload could not be decoded in the last
scan. Decoding already ran; this is not a pending background queue or a count
of missing text items. A message can already have yielded a known link while
another payload failed. Text import waits until all payloads are understood so
an encoded link cannot be mistaken for link-free text.

The collector decodes during startup, every five awake minutes, after wake,
and on Collect now or Import previous month. Refreshing the UI only reads the
snapshot. Retries may keep the same count when the source format is unsupported;
there is no guaranteed completion time. Diagnose with synthetic archives and
aggregate counts, never exported personal message bodies.

## Owner checks

- With the installed collector and existing conversation selection, send a
  synthetic two-line message. Collect, replay, restart, resend, and verify
  independent read/dismiss/undo/restore in History and search. Verify a
  synthetic message in another conversation never appears. Existing source
  GUID/encoding compatibility still needs owner-run Messages proof.
- Confirm texts backfill only within the displayed import floor; existing read
  links and categories retain their state. Keep personal text out of diagnostics.
- Signed CloudKit/account-switch/background collection and a physical iPhone
  remain owner checks. This change does not enable real iPhone text content.
- Review [the exact proposed text payload](TEXT-SYNC-PROPOSAL.md) separately before
  any implementation or enabling of text-content sync.

## Official API guidance

Checked for the existing Swift 5 mode / macOS 14 / iOS 17 deployment targets:
[Foundation physical-line enumeration](https://developer.apple.com/documentation/foundation/nsstring/enumeratesubstrings(in:options:using:)),
[SwiftUI NavigationSplitView](https://developer.apple.com/documentation/swiftui/navigationsplitview),
[SwiftUI badge](https://developer.apple.com/documentation/swiftui/view/badge(_:)),
[SwiftUI Section headers](https://developer.apple.com/documentation/swiftui/section/init(content:header:)),
[SQLite transactions](https://www.sqlite.org/lang_transaction.html).
No dependency upgrades or new third-party libraries are required.
