# Self-text link reading design

Interview started 2026-09-16 using grill-with-docs. The owner authorized the native build on 2026-09-16, including scoped local commits directly on master. That authorization supersedes the earlier confirmation gates recorded during design.

## Settled product decisions

- One unread list, with open, mark read, and dismiss actions. No separate selection stage before reading.
- Prioritize iPhone review and reading, with Mac access too.
- Automatically collect web links from the explicitly selected self-conversation into the private reading list.
- Prioritize keeping up with new links. Start with the past two weeks and make older history available on demand.
- Previously synced links remain usable on iPhone while the collecting Mac is asleep or unavailable. Reading decisions made while disconnected sync later; newly texted links may wait for the Mac to wake.
- Synchronize through the owner's private iCloud/CloudKit database. Surrounding iMessage text stays on the Mac.
- Read supported content inside Later or open the original website. Viewing and fetching leave a link unread until the owner explicitly marks it read. The owner approved in-app reading and a local content cache on 2026-09-19, superseding the original exclusion (ADR-0006).
- Keep one entry per exact URL. A genuinely later self-text returns that link to unread and moves it to the top; replaying the same original message never resets the reading decision.
- Build a custom interface. An existing reading app as the destination was considered and explicitly rejected by the owner.
- Show page title, domain, and latest self-text date; fall back to the URL when the title is unavailable. Leave accompanying message text in Messages.
- Collect automatically within roughly five minutes while the Mac is awake and connected, and catch up after sleep. Normal operation requires no manual export.
- Provide an explicit, repeatable "Import previous month" action for older history. Preserve original dates and existing read/dismiss decisions.
- Keep read and dismissed links in searchable history, with an action to return a link to unread. Marking read or dismissing never permanently deletes the link.
- Deliver a native app for iPhone and Mac, using paid signing for personal installation. Signing and synchronization are separate concerns.
- Present a compact newest-first list with title, domain, date, Open, Read, and Dismiss. Include search, History, immediate Undo, and a small last-collected status that makes collection failures visible.
- Offline reading decisions apply to the occurrence the owner saw. If a later self-text arrives before those decisions synchronize, the newer occurrence remains unread.
- The owner does not yet have a paid Apple Developer membership and accepts obtaining one for this private iCloud approach. No purchase has occurred.
- Accept eventual iCloud delivery. The five-minute target applies to Mac collection, not a guaranteed end-to-end deadline for appearance on iPhone. Show collection and synchronization status.
- Accept periodic renewal of personally installed signed builds. The recommended initial delivery mechanism is direct installation from Xcode onto the paired iPhone, plus a local Mac build; this clarifies the accepted personal-installation recommendation.
- Use a separate Apple Account for developer membership, signing, and developer administration. Keep the existing personal Apple Account on the iPhone and Mac for Messages and private reading-list iCloud data. Account separation reduces developer-credential exposure but does not isolate local app permissions or remove all risk to personal data.

Terms live in `CONTEXT.md`. The distinction between reading collection and approved todo capture is recorded in `docs/adr/0003-separate-link-reading-from-approved-todo-capture.md`.

## Design tree

- Reading workflow: read supported content in-app or open the original website; mark read explicitly; dismiss.
  - Exact-URL grouping and resurfacing on a new self-text: settled.
  - Read/dismiss history is searchable and recoverable: settled.
  - Title, domain, latest self-text date, and URL fallback: settled.
  - Compact newest-first list, search, History, immediate Undo, and last-collected status: settled.
  - A reading action cannot clear an unseen later occurrence: settled.
- Devices: iPhone first, Mac also.
  - Previously synced list and local reading decisions remain usable while the collecting Mac is unavailable: settled.
  - Account-based URL/status sync is allowed; surrounding message text stays on Mac: settled.
  - Custom native iPhone/Mac interface: settled.
  - Paid signing and periodic renewal for personal installation: accepted; direct Xcode installation is the initial recommended mechanism.
  - Private iCloud/CloudKit with eventual delivery: accepted; exact persistence API and conflict behavior need a focused implementation spike.
  - Separate developer Apple Account with the existing personal iCloud account on both devices: settled.
- Source: automatic collection from the selected self-conversation.
  - Automatic collection approximately every five minutes while Mac is awake, with catch-up: settled.
  - Proposed setup: the owner grants the installed collector access locally and explicitly selects the exact self-conversation. Approved in the native build request.
  - Extraction coverage is an implementation validation task: plain text, encoded bodies/rich links, repeated messages, and mirror copies require fixtures and later operator-device checks.
  - Last-collected status makes collection failures visible: settled.
  - Accompanying message text stays in Messages: settled.
- History: new links first; initial two weeks; older history on demand.
  - Repeatable previous-month import with original dates and preserved decisions: settled.
- Implementation sequence and validation: approved below; implementation details are recorded in ADR-0005. Exact persistence API is an engineering investigation, not an assumed product change.

## Current source findings

Read-only discovery found reusable URL extraction functions, but no verified end-to-end reading product:

- `STOWED/agents/.local/share/imessage-todo/ingest.py` skips encoded-only messages and implements task-oriented approval semantics.
- `/Users/kvams/__projects/imessage-db/build-derived-dbs.py` has a small extractor with a heuristic encoded-body fallback; this is not a complete encoded-message decoder.
- Existing tracked validation leaves real Messages access and daily device use unverified. No private message content or live Messages database was inspected during this interview.

These findings guide investigation; they do not commit this design to an existing implementation.

## Distribution clarification

Apple's free Personal Team provisioning profiles expire seven days after issuance, requiring a rebuild and reinstall. A private synchronization server changes where data is stored, not how the iPhone app is signed. Paid Developer Program distribution is a separate choice; TestFlight builds also have a finite lifetime (90 days).

Sources: [Apple developer account guidance](https://developer.apple.com/help/account/basics/about-your-developer-account), [Developer Program enrollment](https://developer.apple.com/programs/enroll/), [TestFlight guidance](https://testflight.apple.com/).

Native delivery, private iCloud sync, and paid signing for personal installation are accepted. No membership purchase has occurred.

For the first version, deliver the iPhone app directly from Xcode on the owner's Mac using the paid team and automatic signing. Pair the phone and enable Developer Mode during setup; install updates or renewed builds through the same path. Run/install the Mac app locally. Record the actual signing expiry during setup rather than promising an unverified renewal interval.

TestFlight is an optional later distribution choice with convenient over-the-air updates and a 90-day build expiry. App Store distribution would require a separate publication decision and review. Ad hoc distribution is another registered-device option, but exporting and installing an IPA adds no necessary capability for the initial one-owner Xcode workflow.

Sources: [Apple registered-device installation](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices), [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device), [Ad hoc distribution](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile).

## Accepted private iCloud direction

Use a local reading store on each native device and synchronize only reading links, display metadata, and reading decisions through the owner's private CloudKit database. The Mac collects from the explicitly selected Messages conversation; raw messages and accompanying notes remain in Messages. This avoids operating a separate hosted synchronization service or inventing an app login.

Apple provides local-store mirroring through Core Data with CloudKit. The exact persistence/sync API is not selected yet: exact-URL deduplication and occurrence-bound offline decisions need focused validation, not reliance on default conflict behavior.

The five-minute collection target must be distinguished from delivery to iPhone. Apple's automatic synchronization is system-scheduled and does not promise a five-minute end-to-end deadline. The owner accepted this trade-off.

Sources: [Core Data and CloudKit](https://developer.apple.com/documentation/coredata/mirroring-a-core-data-store-with-cloudkit), [Apple synchronization timing guidance](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer).

## Authorized build brief

Build a small personal native reading-list app for iPhone and Mac. A Mac collector automatically extracts web links from the owner's explicitly selected self-conversation. The reading list works locally, mirrors through private iCloud, opens original websites, and retains searchable read/dismiss history. A later self-text resurfaces a URL, while replayed messages and delayed decisions never erase newer reading intent.

### Proposed ingestion architecture and data flow

This boundary is now implemented locally. See `apps/ReadingList/README.md` and its evidence record for verified behavior and owner-only live checks.

```mermaid
flowchart TD
  messages["Messages database on owning Mac"] -->|"read-only selected conversation"| collector["Bundled Mac collector"]
  collector -->|"decode and extract URLs"| library["Reading library rules"]
  library -->|"atomic save plus source receipt"| macStore["Mac local reading store"]
  macUI["Mac interface"] <-->|"read state and submit actions"| library
  macStore <-->|"derived reading records"| cloud["Private CloudKit database"]
  cloud <-->|"eventual synchronization"| phoneStore["iPhone local reading store"]
  phoneStore <-->|"shared reading rules"| phoneUI["iPhone interface"]
```

- **Mac process ownership:** a bundled background component owns ingestion, the Mac reading store, and Mac cloud synchronization. The Mac window queries it and submits commands over a local interface; there is one Mac writer/sync owner, not competing sync engines in the window and helper. Final helper packaging and permission attribution require a real Mac check.
- **Shared reading library:** both platforms use the same rules for exact-URL identity, new occurrences, read/dismiss/restore, and delayed actions. It has no dependency on Messages access.
- **Messages source adapter:** reads only the configured conversation and requested range using a read-only connection; obtains stable message identity, date, and decoded link-bearing text. It does not modify Messages. Reading the live database is an OS-dependent integration, not a supported Messages ingestion API.
- **Initial/incremental discovery:** initial two-week scan; subsequent checkpointed scans with reconciliation for late-arriving content and retries for undecodable records; explicitly requested older months use the same pipeline. A timestamp-only cursor is insufficient. Exact reconciliation details must follow observed fixture/source behavior.
- **Local commit:** one transaction records source receipts, derived links/occurrences, and durable pending cloud work. Only then advance the relevant checkpoint. Recovery after a crash can replay discovery without resetting decisions; iCloud availability does not gate collection.
- **Mirror handling:** distinguish the sent self-text from any received mirror. Prefer stable source/direction evidence and test real mirror fixtures; do not equate close timestamps with a new or duplicate user intent.
- **Enrichment:** save the URL first, then fetch an optional title asynchronously. Metadata retries never create a new occurrence or change reading state.
- **Source bookkeeping stays local:** selected conversation identifiers, message identifiers, checkpoints, decoding/retry status, and import boundaries. Raw message bodies and notes are decoded transiently and remain stored only in Messages.
- **Derived cloud records:** exact URL and logical link ID, title/domain, latest self-text date, an opaque occurrence identity needed to scope reading actions, and those reading actions. No source conversation identifiers or raw message bodies are uploaded.
- **Resend semantics:** discovery of the same original occurrence is a no-op; a genuinely later self-text creates renewed reading intent. A delayed read/dismiss action refers to the occurrence seen, so it cannot clear an unseen newer occurrence. Importing older history cannot roll the latest occurrence backward.
- **Operational behavior:** read-only source failures leave saved links available, preserve retry state, and show a collection warning. Background registration uses Apple's supported Service Management API. Sleep delays collection; iCloud delays delivery independently.

The first ingestion proof must show extraction of a plain URL and an encoded/rich-link message, repeated-scan idempotency, distinct resends, mirror handling, restart recovery, and collection while the Mac window is closed. Fixture results will be reported separately from operator-run live Messages results.

Sources: [Apple background helper registration](https://developer.apple.com/documentation/servicemanagement/smappservice), [Apple CloudKit sync engine state](https://developer.apple.com/documentation/cloudkit/cksyncengine-4b4w9). These support helper/sync mechanisms, not the private Messages database schema.

### Proposed setup and operational defaults

- One owning Mac runs collection. Setup uses an on-device conversation picker and operator-granted Messages access; it does not give the development agent access to personal Messages or Full Disk Access.
- Keep Messages reads read-only. Collect the initial two weeks, then new arrivals and explicitly requested older months. Message bodies and notes are not copied to the reading store or cloud.
- Fetch available page titles without needing signed-in browser sessions; a failed title lookup leaves a usable URL entry. Title fetching never blocks capture.
- Register a background collector through the supported macOS mechanism so collection can continue while the UI is closed. Check roughly every five minutes while awake and catch up after sleep.
- Show collection failures and sync status in the app. Keep saved links usable when the collector, network, or iCloud is unavailable.
- Scope local cloud caches and queued decisions to the signed-in iCloud account; pause cloud work on sign-out and never move one account's data into another account.
- Preserve the existing todo/inbox workflow. This reading app does not migrate, publish, or reinterpret existing approved tasks.

### Implementation sequence

1. **Runnable local slice before membership:** native iPhone simulator and Mac interface with synthetic links, local persistence, search/history, read/dismiss/undo, and the resend rule. Add focused extraction fixtures and local state-merge tests.
2. **Private iCloud proof:** once membership is active, configure signing/container ownership and prove synchronization using synthetic data, including offline relaunch, delayed updates in both arrival orders, and account isolation. Select the simplest supported persistence/sync approach that satisfies the accepted behavior; do not replace the resend rule with default last-writer-wins behavior.
3. **Real collection and personal installation:** prepare the local source picker, narrowly scoped collector, background registration, and setup instructions. The owner grants access and runs the first live import. Install on the real iPhone and Mac, verify sleep/wake catch-up and offline usage, and record signing expiry and renewal steps.

### Evidence required for completion

- Fixture coverage for plain and encoded URL-bearing messages, multiple URLs, repeated scans, distinct resends, and sent/received mirrors.
- Persistent local reading decisions survive restart. Old historical imports and repeated scans preserve decisions; a genuinely newer occurrence remains unread after delayed older decisions.
- Rendered native UI checks on Mac and iPhone simulator, followed by real-device confirmation of collection and sync before claiming daily-use readiness.
- A fresh installation can recover synced reading data; normal collection never requires a manual export. Clear evidence distinguishes local tests, live CloudKit tests, and operator-run Messages checks.

The interview itself performed no implementation or provisioning. The subsequent native build request authorizes implementation; membership purchase, personal Messages import, and physical-device/cloud verification remain owner-operated steps.

## Throwaway UI comparison

The owner explicitly requested a UI prototype after the architecture discussion. The prototype is captured in local commit `6262a18b` on branch `codex/prototype-reading-ui`, under `apps/ReadingList/prototype/`, in worktree `/private/tmp/dotfiles-reading-ui-prototype-20260917`.

Run `python3 /private/tmp/dotfiles-reading-ui-prototype-20260917/apps/ReadingList/prototype/serve.py` and open `http://127.0.0.1:8769/?variant=A`.

- **A / Library:** a familiar sidebar, list, and detail view on Mac; list and detail sheet on iPhone.
- **B / Daily:** an editorial chronological list with inline reading actions.
- **C / Focus:** one link at a time with an upcoming queue.

All three include interactive reading decisions, search/history, Undo, and simulated resend/offline controls, using synthetic data entirely in memory. They are browser-rendered native layout studies, not SwiftUI applications or proof of Messages/iCloud integration. The browser interactions and both device compositions were checked.

**Selected: A — Library.** The owner explicitly chose Library for Mac and iPhone, without requesting elements from the other variants. Native implementation will use the Mac sidebar/list/detail layout and the iPhone list/detail sheet. Preserve explicit Read and Dismiss, Undo, searchable History, and collection/sync status. Preserve all studies in `apps/ReadingList/prototype/` on master, excluded from native targets, as the owner requested. The selected Library direction is implemented by the native app.

The follow-up Library polish applies the requested Apple Design and Emil Design Engineering guidance: stronger text hierarchy and contrast, system typography, generous phone row targets, labeled reading actions in the detail sheet, press feedback, and keyboard focus handling. The updated prototype is preserved on master under the same reference directory and route. Its README records the review and browser checks; the refined presentation is ready for owner review.

## Native implementation record

The build lives in `apps/ReadingList/` on master alongside this design and the ADRs.
The original prototype history was inspected: `6262a18b`, `a2262bcd`, and
`dff5036a` change only its three reference files. Those files were copied from
`dff5036a`; only their README provenance was updated. No other worktree was
deleted or reset.

- SQLite transactions commit immutable occurrence/decision/Undo events, source
  receipts, pending cloud work, and checkpoints together. ADR-0005 defines the
  deterministic occurrence and conflict policy.
- A bundled Mac collector owns its store and CloudKit work. A mode-0600 Unix
  socket exposes commands/snapshots; the native window owns neither writer.
- iPhone shares the reading rules and persists offline decisions locally.
- Real CloudKit uses a private custom zone and immutable event payloads; fixture
  tests exercise the same coordinator with an in-memory transport. Demo builds
  never instantiate CloudKit.
- Local Debug and demo stores are separate from cloud account stores and never
  automatically promoted. Cloud configuration is explicit after paid signing.
- Foundation and the pinned bounded Madrid parser decode synthetic plain, keyed
  attributed, legacy typedstream, and rich-link metadata fixtures. Unknown private
  Messages formats remain visible retries. Live source compatibility requires
  the owner's first import.

Builds, native screenshots, test results, remaining signing/device steps, and
known limits are in `apps/ReadingList/docs/VALIDATION.md` and `OWNER-SETUP.md`.
This is a runnable local implementation, not a daily-use readiness claim.

## Owner-confirmed collection (2026-09-19)

The owner confirms live Mac collection works after selecting the phone-number
self-conversation rather than the email conversation. The selected conversation
and existing library must be preserved. No phone number, source messages or
personal library export is recorded here. This is owner-reported evidence, not
an agent inspection of Messages.

## Manual categories (approved 2026-09-19)

The owner approved multiple manual categories per exact URL after content
reading. Categories have stable IDs, names and optional colors. Create, rename,
delete, assign/unassign and All/Uncategorized/category filters work across Unread
and History. Assignments survive reading decisions and resends. Categories save
offline and use the private CloudKit event path; article bodies remain local.
Deletion never deletes links and cannot be undone by delayed rename/assignment
records. No AI classification, nested hierarchy or task integration is included.
See ADR-0007 for migration, compatibility and deterministic concurrent changes.
