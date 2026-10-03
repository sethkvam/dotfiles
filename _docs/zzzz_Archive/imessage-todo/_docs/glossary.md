# Retired iMessage Todo glossary

Historical terminology for the project retired on 2026-10-02.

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
