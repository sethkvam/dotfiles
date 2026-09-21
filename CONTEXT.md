# Dotfiles

Personal configuration and provisioning sources for repeatable local and remote development environments.

## AI usage accounting

**Credit**:
The provider-defined unit used to measure AI consumption after applying model and service-tier rates to token usage.

**Usage event**:
A metadata-only record of one metered model invocation, identified by its source and native event ID.
_Avoid_: Prompt, request

**Usage ledger**:
The machine-local collection of usage events used to calculate credit estimates without retaining work content.
_Avoid_: Token ledger, account meter

**Rate card**:
A versioned mapping from model and service tier to input, cached-input, and output credit rates.

**Allowance window**:
An estimated 1,000-credit interval that begins with its first priced usage event and lasts 168 hours.
_Avoid_: Calendar week, rolling week

**Credit estimate**:
The locally calculated allowance consumption and remaining balance produced from the usage ledger and rate card; it is not authoritative provider accounting.
_Avoid_: Credit balance, exact usage

**Partial estimate**:
A credit estimate whose allowance window includes unavailable native history or an unsupported source schema.

**Unverified source**:
A usage source whose populated native records and token semantics have not yet passed a source-specific validation check.

**Unpriced usage**:
Token usage that cannot be converted to credits because its model or service tier is absent from the active rate card.

**Calibration**:
An explicitly reviewed comparison between a credit estimate and an observed quota boundary, used to correct future estimates without silently rewriting history.

## Durable todo ingestion

**Source conversation**:
An exact Messages conversation explicitly selected as containing messages sent to or from the owner. One ingestion setup may include more than one source conversation.
_Avoid_: Self handle, self contact

**Initial review window**:
The fixed two-calendar-month historical span used to seed the first review of a configured self-conversation; it does not move after that review begins.
_Avoid_: Rolling window

**Candidate message**:
A nonempty message from the configured self-conversation that is eligible for local review. Its content remains local unless part of it is explicitly approved for capture.

**Message candidate**:
A candidate message carrying a recognized todo, explore, or implement prefix and therefore reviewed as one whole item even when it contains links.

**Link candidate**:
One HTTP or HTTPS link extracted from an unprefixed candidate message and reviewed independently, even when the message contains other links.

**Repeated link**:
Multiple occurrences of the exact same URL represented by one link candidate, using the newest accompanying note and retaining an occurrence count.
_Avoid_: Duplicate candidate

**Pending candidate**:
A candidate for which neither capture nor dismissal has been chosen. Pending candidates remain available for later review.
_Avoid_: Unselected, skipped

**Dismissed candidate**:
A reviewed candidate occurrence explicitly excluded from capture and future review. A newly received occurrence of the same link is a new candidate.

**Approved candidate**:
A candidate explicitly selected for capture but not yet confirmed as durably saved.

**Device queued action**:
An approved native-app capture or edit stored on the iPhone, watch, or Mac client with a stable
request UUID, awaiting a confirmed Mac transaction. A device queued action is not
yet a captured item or a committed edit.

**Edit receipt**:
The frozen response and payload digest committed alongside an item edit, allowing
an identical request UUID to replay its acknowledgment without editing twice.

**Captured item**:
An approved task saved with a stable UUID by a committed local SQLite transaction.
Legacy GitHub/Linear captures retain their durable external issue receipts.
_Avoid_: Submitted item

**Already captured**:
A candidate whose exact source receipt suppresses recapture. Exact URL matches are
reviewable duplicate warnings and require explicit override to create another item.

## Link reading

**Reading source conversation**:
The self-conversation explicitly selected by the owner for automatic collection of web links and non-link text lines into their private reading list.

**Reading link**:
A web link collected from the reading source conversation for later reading. Collection does not make it an approved task.
_Avoid_: Captured item, todo item

**Reading list**:
The owner's collection of reading links and local text items, with Unread Links and Unread Texts sections and separate read and dismissed states. Links group by exact URL; text lines retain independent identities.

**Unread link**:
A reading link awaiting the owner's decision to read or dismiss it.

**Read link**:
A reading link the owner has explicitly marked as read. Opening the original website alone does not mark the link as read.

**Dismissed reading link**:
A reading link the owner has chosen to remove from the unread list without marking it as read.

**Resent reading link**:
An existing reading link received in a later self-text, returning it to unread at the top of the list. Processing the same original message again does not count as a resend.

**Reading occurrence**:
A particular self-text containing a reading link. A read or dismiss decision applies to the occurrence the owner saw and does not clear an unseen later occurrence of that link.

**Reading history**:
Read and dismissed reading links retained for search and recovery. Returning a link from reading history to unread restores it to the reading list without requiring another self-text.

## Todo prioritization

**Todo item**:
An existing approved item in the personal backlog, owned by SQLite after local cutover.
A legacy todo issue is a GitHub or Linear representation retained during transition.
_Avoid_: Candidate message, link candidate

**Public source content**:
Publicly retrievable material at a saved link, distinct from the owner's private
notes about that link.

**Suggested shortlist**:
A proposed subset of todo items relevant to the owner's current focus and a
useful near-term action; inclusion is not a commitment to implement.

**First step**:
A concrete useful action toward an idea that can fit within a two-hour session,
even when completing the idea requires more work.

**Unassessed issue**:
A todo issue for which the available public evidence has not supported an
assessment; it is not necessarily irrelevant or low value.

**Assessment batch**:
Up to 20 previously unassessed eligible todo items considered together, ordered
newest first.

**Assessment receipt**:
A record that a todo item received a completed assessment, identified by the
local UUID (or legacy issue number) and assessment date; it does not record an implementation commitment.
_Avoid_: Capture receipt, completed task

**Reassessment**:
An explicitly requested new assessment of a todo issue, regardless of its prior
assessment receipt.


**Promotion draft**:
The exact repository, title, body, labels, operation ID, and approved item revision
reviewed before GitHub publication; later item edits never rewrite this snapshot.

**Delivery receipt**:
A validated external issue URL committed with a successful delivery state. Capture
and publication have separate receipts and separate approval boundaries.

**Promoted item**:
A local item whose GitHub publication succeeded. GitHub owns engineering execution;
the local item retains its receipt without synchronizing remote completion.

**Publication hold**:
A restore safety state that blocks new promotion operations until the operator
reconciles preserved post-backup history. Ambiguous deliveries remain quarantined.

**Reading content snapshot**:
A saved readable copy of public content for one exact saved URL, including
retrievable text and images. Each device owns its copy; saving or viewing it
never changes a reading decision or creates a reading occurrence.

**Live reading embed**:
A view that retrieves content from its source website when displayed. A stored
reference to an embed is not a reading content snapshot.

**Download all**:
An owner-requested download of missing reading content snapshots for all links
on the current device, including reading history. It skips existing saved
copies and supports progress, cancellation, and retry.

**Reading category**:
An owner-created label with a stable ID, name and optional color. A reading link
may belong to multiple categories. Deletion retires the category ID permanently
and leaves links and reading history intact.

**Reading category assignment**:
An offline-persisted association between an exact saved URL and a category ID.
It survives Read, Dismiss, Restore, Undo and later self-texts of that URL.

**Reading text item**:
One nonempty trimmed physical line from an outgoing non-link message in the reading source conversation, or one manually authored text with its paragraphs intact. Imported items use the source message and line position as their stable identity; manual items use a creation request identity. Text content, notes, and independent reading decisions stay on their owning device until specific sync approval.

**Partial reading snapshot**:
A saved readable copy whose text is available but some media could not be
saved. It counts as downloaded and identifies the unavailable media.

**Removed reading download**:
A reading content snapshot explicitly removed by the owner while its library
entry and reading history remain. It stays absent until an explicit download.

**Summary title**:
A concise description of a reading link's main point, grounded in its retrieved
public content and used as its list heading. It is distinct from the source's
original title and from the owner's private text or notes.
