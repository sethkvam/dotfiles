# Manual items and long-form notes

Create New is available in Unread Links and Unread Texts on Mac and iPhone.
Links accept HTTP/HTTPS URLs and use the existing exact-URL grouping, occurrence,
reading decisions, categories, history, undo, and link-sync behavior. A deliberate
second creation of the same URL is a new unread occurrence. Existing notes stay;
new creation notes append to them with a blank line between entries.

A manually created text is one item, including its original paragraphs and
whitespace. It is not run through the Messages line splitter. Each creation
sheet holds one UUID across retries; a new sheet gets a new UUID. The service
commits creation and initial notes in one SQLite transaction. A replay cannot
reset a decision or overwrite later notes. After a save attempt, the form keeps
the submitted values fixed for a safe retry; Cancel closes the draft, but cannot
undo a save that already succeeded before a connection failure.

Both detail panes have a Notes section with Add notes / Edit notes. The native
plain-text editor supports paragraphs, emoji, selection, and normal editing.
Save persists the exact string, including whitespace; Cancel discards edits.
Saving an empty string clears notes. Opening, editing or saving notes does not
mark an item read. Old editors cannot silently replace a newer saved value:
conflicts retain the draft and ask the user to copy it before reopening notes.
Editor account generations stay bound to the account where the draft began.

Notes are attached to the grouped link URL or the unique text item ID. They
survive read, dismiss, restore, later link occurrences and application restart.
Library search continues to search item text/title/URL/domain; notes are loaded
only when an item is opened, not included in the library list/search snapshot.

## Local privacy and persistence

Notes use the existing account-owned `StoreSnapshot.local` map, under
`item.notes.<SHA-256 of item ID>`. No store schema/version change is needed.
They never enter ReadingEvent, CloudKit, metadata enrichment, content extraction,
logs, analytics, or external AI calls. Normal socket snapshots exclude notes;
`notes` returns only the requested item's text. `saveNotes` and `createItem` use
the existing account-bound service and single Mac writer. The phone service
keeps manually authored notes/texts in its own account-local store.

Mac-imported texts remain on Mac. Manual text and notes remain on their authoring
device. Existing link-sync payloads are unchanged; enabling any text/notes sync
requires a separate exact-payload approval. The earlier TEXT-SYNC-PROPOSAL.md
covers imported lines only and does not authorize notes or manual text sync.

## Validation

Synthetic core tests cover long-form persistence, a multiline manual item,
creation replay, intentional repeats, prior decisions/notes, URL admission,
old-editor conflicts, note clearing, restart, account gating, notes-free snapshot
replies, and cloud zone recreation without notes in the upload. Native UI checks
cover creating each kind, editing/saving/canceling notes, and unchanged unread
state. See evidence/2026-09-20-notes for rendered results and remaining owner checks.

Uses the existing Swift 5 language mode and macOS 14 / iOS 17 deployment targets.
Official API guidance checked: [TextEditor](https://developer.apple.com/documentation/swiftui/texteditor/init(text:))
and [Form](https://developer.apple.com/documentation/swiftui/form).
