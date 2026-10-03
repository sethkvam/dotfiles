# SQLite inbox and small app

Status: Implemented in `codex/sqlite-inbox-app`; all locally achievable acceptance checks passed.
All four milestones have runnable code and synthetic tests. Personal migration,
Tailscale/LaunchAgent activation, GitHub publication, and live Mac/iPhone acceptance
remain operator steps. See [operations](imessage-todo-inbox-operations.md) and
[shared contracts](imessage-todo-inbox-contract.md). The design below remains the
reference specification; the implementation notes at the end record refinements.

Native-client extension: [`apps/Inbox`](../apps/Inbox/README.md) adds an iPhone app
and watch companion over the same authoritative inbox. Its device queues and
retryable edit receipts are documented in the shared contracts; this plan's
browser release remains the original baseline.

Date: 2026-09-06

## Outcome

Save an approved capture into an owned SQLite inbox, then use a small app to find it, edit it, organize it, complete it, or promote it into repository work. A successful local commit is the capture receipt. GitHub publication has a separate receipt and status.

First release: a responsive browser app hosted on the personal Mac and accessible from that Mac and the iPhone over Tailscale. Both devices can add, search, edit, organize, and promote approved items. The existing terminal picker remains the Messages review surface; browser-based Messages review can follow separately. The app manages approved items without requiring Messages access.

## Current implementation and changes in meaning

- `ingest.py` already implements selected self-conversation discovery, candidate splitting/consolidation, explicit batch confirmation, GitHub/Linear clients, and a metadata-only SQLite decision store.
- `run_review()` currently requires a complete remote issue scan before opening the picker. The local inbox path will instead reconcile against local receipts and captured items.
- `state.sqlite3` currently contains hashes, decisions, failures, and issue URLs. The new inbox will additionally retain the exact approved task content. Pending and dismissed message content will remain in Messages.
- `shortlist.py` currently reads GitHub issues and identifies assessment receipts by issue number. It will need a local reader and stable item IDs before the personal backlog is cut over.
- The existing issue workbench has useful launcher, loopback HTTP, escaped rendering, and request-validation patterns. Its SQLite database is disposable; the new inbox database is authoritative and must have its own lifecycle.

The new meaning of Captured item changes the issue-URL definition in `CONTEXT.md`. The proposed browser app and approved-content retention also replace explicit exclusions in the original ingestion plan. Update those documents during implementation. Preserve ADR 0002's explicit local approval before external disclosure; approval to save locally does not authorize GitHub publication.

## First release experience

1. Run `imessage-todo review --local` from the existing authorized terminal. Review candidates with the current Create / Dismiss / Pending controls and final confirmation. Clearly label this mode as saving to the local inbox.
2. Commit the confirmed batch to SQLite. Show the created item IDs and counts. Canceled and dry-run reviews write nothing. A failed commit reports that the batch was not saved.
3. Run `imessage-todo app` for initial local startup, then install the explicit start-at-login setup for everyday use. Open the app's private HTTPS Tailscale URL on the Mac or iPhone. Its home view shows active items, newest first, with search and the existing inbox / explore / implement filters.
4. Select an item to edit its title, notes, workflow label, and supplemental labels; open its links; or mark it done or archived. Done and archived items remain searchable and can be reopened.
5. Add a manual item through a compact form. The same local capture operation is available through a CLI command that returns a stable ID for agent use.
6. Select Promote to GitHub, choose an explicitly configured repository, and inspect the exact outgoing title, body, and labels. Confirm publication. Show the resulting issue link or a retry/reconciliation status.

Keep the interface to one list, one detail pane, and a promotion preview. On iPhone, the detail pane becomes a separate screen with an obvious return to the list; controls support touch and the onscreen keyboard. The private URL can be bookmarked on the Home Screen. Preserve selection after edits and show empty, loading, failed-save, disconnected, and retry states. Use ordinary text rendering and open only HTTP(S) links. Initial search covers title, notes, and URLs with parameterized SQL; add full-text indexing only if measured search behavior needs it.

GitHub owns engineering execution after successful promotion. The local item is marked promoted and keeps its receipt; it does not present an automatically synchronized GitHub completion state.

First release excludes notification scheduling, recurring tasks, attachments, automatic URL enrichment, automatic agent dispatch, bidirectional destination synchronization, background Messages scanning, and multi-device database replication. These are separate additions, not prerequisites for a useful inbox.

## Implementation shape

Use Python 3.11+ and its existing `sqlite3` support. Use FastAPI/Uvicorn for the small HTTP application, plus static HTML, CSS, and a small amount of JavaScript. Keep SQL explicit. Pin and lock app dependencies, install them through an explicit setup step, and keep normal launch free of installation or downloads. The existing CLI should remain usable without the web dependencies.

Keep source beside the existing importer under `STOWED/agents/.local/share/imessage-todo/` for the initial release. Add a focused inbox module, a web entry point, and static assets. Extract existing destination clients only where the importer and promotion code actually share them. Keep the existing issue workbench independently usable.

flow:

```mermaid
flowchart TD
    %% source[messages_review]: STOWED/agents/.local/share/imessage-todo/ingest.py
    messages_review["Existing Messages picker"] -->|confirmed content| inbox_module
    %% source[inbox_module]: STOWED/agents/.local/share/imessage-todo/inbox.py
    inbox_module["Inbox module"] -->|atomic writes| inbox_database
    inbox_database["private inbox.sqlite3"]
    inbox_browser["Mac and iPhone browser UI"] -->|private HTTPS| tailscale_serve
    %% source[tailscale_serve]: operator-managed Tailscale Serve configuration for the existing tailnet
    tailscale_serve["Tailscale Serve route"] -->|authenticated proxy| inbox_http
    %% source[inbox_http]: STOWED/agents/.local/share/imessage-todo/app.py
    inbox_http["loopback app"] -->|read and edit approved items| inbox_module
    %% source[local_capture]: imessage-todo add command
    local_capture["local capture command"] -->|explicit capture| inbox_module
    %% source[shortlist_reader]: STOWED/agents/.local/share/imessage-todo/shortlist.py; local reader
    shortlist_reader["local shortlist reader"] -->|read| inbox_module
    inbox_module -->|confirmed promotion| github_delivery
    %% source[github_delivery]: existing GitHubClient in ingest.py; durable promotion wrapper
    github_delivery["GitHub promotion"] -->|issue receipt| inbox_module
```

The Inbox module is shared by the importer, CLI, app, and shortlist. Its interface owns batch capture and source deduplication, item reads and revision-checked edits, promotion preparation and receipts, and backup. Callers never coordinate separate SQL writes to make one capture succeed.

Keep Messages discovery outside that module. The HTTP app receives approved items only and offers neither a Messages-query endpoint nor arbitrary filesystem or shell operations. Reuse the current selected-conversation and candidate semantics through the existing importer.

## Storage and identity

Use a new private file at `~/Library/Application Support/imessage-todo/inbox.sqlite3`. Keep the existing `state.sqlite3` as the legacy migration source. Once local mode is activated, new local decisions and captures live together in the new database; capture does not depend on a transaction spanning two files.

The logical records are:

| Record | Responsibility |
| --- | --- |
| Items | Stable UUID, approved title/notes/URLs, source date, capture date, updated date, revision, workflow label, supplemental labels, and active/done/archived/promoted state. |
| Source receipts | Namespaced source identity, candidate/occurrence hashes where applicable, decision, optional item ID, and legacy receipt URL. Multiple occurrences can map to one item. Dismissal receipts carry no message content. |
| Deliveries | Item ID, fixed destination, operation ID, approved item revision and frozen outgoing draft, status, attempts, safe error category, and returned external ID/URL. |
| Schema metadata | Explicit schema version and completed import/migration bookkeeping. |

Apply unique constraints to source identities, imported external identities, and one promotion per item/destination. Exact source identities suppress recapture; exact URL matches are reviewable warnings with the existing explicit override. Repeated links continue to preserve occurrence receipts. A new occurrence of a dismissed link can be reviewed again.

Use foreign keys, short transactions, a bounded busy timeout, and separate connections per operation. Start with SQLite's default rollback journal and serialize importer batches with the existing lock pattern; measure before enabling WAL. Concurrent stale browser edits fail with a reload prompt instead of silently overwriting newer edits.

Capture inserts approved items and their source receipts, and records confirmed dismissals, in one transaction. An interrupted or repeated submission returns existing items for already committed source identities. Manual capture uses a stable request ID so a retried click or CLI request does not add another item.

## Promotion and failure recovery

The first publisher is GitHub, through the existing client. Keep legacy Linear mode available during transition; a new Linear publisher is a later addition.

Before sending, commit the exact approved draft and operation ID. Edits after confirmation do not silently change that outgoing draft. Run one publisher at a time under a lock, without holding a SQLite transaction across a network request. Explicit Publish or Retry runs it on demand; a scheduler is unnecessary.

Use queued, sending, succeeded, failed, and needs-reconciliation states. A successful issue creation records the validated URL and marks the item promoted in one local transaction. A timeout, lost response, interrupted sending state, or failure to save a returned receipt requires remote reconciliation by the stable operation marker before another create.

GitHub creation and the local commit cannot form one atomic transaction. Do not promise exactly-once delivery from a local uniqueness constraint. If reconciliation cannot resolve an ambiguous outcome, keep it visible for operator resolution rather than blindly creating again. A failed promotion leaves the captured item available and editable.

## Mac and iPhone access

The personal Mac owns SQLite and runs the app bound to `127.0.0.1`. Tailscale Serve exposes that listener through a private HTTPS URL. Both browsers use that URL, keeping one configured browser origin. This plan uses Serve's tailnet-only access; public Funnel access is outside scope.

Restrict network access to the intended user/devices and have the app allow only the configured owner's Tailscale user identity. Serve supplies and sanitizes identity headers. Trust them only on the loopback listener behind Serve; require a valid expected identity for browser requests. Shared-node visitors and missing identities fail closed. User identity headers are absent for tagged clients, so verify that the intended Mac and iPhone support this identity-based path before installation. Local processes under the owner's account remain trusted, as they already have access to the database.

Configure the exact HTTPS Host and Origin; keep CSRF protection for mutations and trust proxy information only from the local Serve path. CLI operations call the Inbox module directly. They do not need a browser identity or access to Messages for manual capture.

Provide an explicit macOS LaunchAgent setup that starts the app at login and restarts it after a crash. Keep a foreground launch mode for diagnosis. Configure persistent Serve separately: Serve persistence does not start the Python app. Before changing setup, inspect installed Tailscale/Serve capabilities, HTTPS availability, current Serve routes, free listener ports, and existing tailnet access policy. Preserve unrelated routes and permissions. Verify GitHub credentials in the installed app's actual launch context before enabling browser promotion.

The Mac must be awake, logged in after reboot, and connected to Tailscale. Phone access is not available while that host is asleep or disconnected; Tailscale does not remove that dependency. Show connection loss in an already loaded app, retain an unsent edit in page memory, and report Saved only after a server commit receipt. A cold open while the host is offline may show the browser's connection error. Offline phone capture and cross-device database replication are deferred. Make the host availability limitation explicit in setup rather than silently changing sleep settings.

## Data protection and recovery

- Serve only fixed static assets and declared routes. Keep item content out of request/error logs, external assets, and browser persistent storage; use no-store responses and escaped rendering.
- Keep private directories mode 0700 and database, journal, and backup files owner-only. Existing OS access and disk protection apply; SQLite is not application-level encryption.
- The browser app does not request Full Disk Access. The existing user-run Messages importer retains its current permission requirement. Access to arbitrary conversations remains outside the app's interface.
- Provide explicit Backup and JSON export commands. Create consistent SQLite backups with the backup API, retain dated copies with bounded retention, and display the last successful backup. Recommend a separate encrypted backup destination; a second file on the same disk does not cover device loss.
- Restore with writers stopped. Validate the backup and schema version, preserve the replaced database, and verify item/receipt counts plus sample records before resuming. A newer database must be rejected by an older binary, never rebuilt as an empty inbox.
- Keep SQLite on its owning Mac. Phone requests operate on approved items through the application interface; neither the live database file nor raw Messages is exposed through Tailscale.

## Migration and ownership cutover

1. Build and verify with synthetic Messages, GitHub, and database fixtures. Do not inspect live Messages or private state through an agent.
2. Provide an operator-run dry-run migration report. Read legacy local decisions and explicitly selected GitHub intake records; classify captured receipts, dismissals, unresolved approvals, and unmatched records. Incomplete remote pagination blocks migration completion.
3. Back up legacy state. Import selected GitHub issue content as local items and preserve canonical issue URLs, timestamps, labels, and open/closed state. Report unmapped labels and ambiguous closed reasons. Existing GitHub content was already approved for publication; this import does not read surrounding Messages. Initially leave comments and attachments at their original links and state that limitation in the report.
4. Import all known source and dismissal receipts, including receipts for GitHub records outside the selected content import. This prevents offline review from recreating known captures. A legacy approved failure without content remains unresolved until the operator can review its source again. Never fabricate a captured item from a hash alone.
5. Make imports idempotent by canonical external identity. Re-running migration must preserve subsequent local edits and report source drift. Reconcile record counts, receipt coverage, dates, labels, and a reviewed sample before enabling local capture.
6. Migrate `todo-shortlist` to local item reads and UUID assessment receipts while retaining its current public-only model input policy. Translate old assessment receipts only through confirmed issue-to-item mappings. Existing limits and explicit model invocation remain in place.
7. Inventory every active writer: `imessage-todo`, `add todo:` / `add explore:` / `add implement:`, the X-bookmark importer, and manual GitHub capture. Update supported local writers to return local receipts; disable or explicitly retain other routes as separate workflows. Record the chosen cutover instead of silently maintaining two personal backlogs.
8. Keep old GitHub intake issues intact as migration references. Any eventual closure or archival is a separate reviewed cleanup. Repository engineering issues remain in GitHub.

The current global capture instructions still require a GitHub URL and apply across devices. Local mode does not silently replace them. During implementation, revise that contract for supported hosts and state the remote-host limitation: when the inbox host is unavailable, report NOT CAPTURED and preserve the draft instead of claiming a local save or silently falling back to another canonical store.

Rollback means stopping local writers and preserving/exporting all post-cutover items before returning to the old workflow. Restoring a pre-cutover database alone would discard newly captured tasks and is not an acceptable rollback.

## Delivery order and acceptance

| Milestone | Deliverable | Evidence needed |
| --- | --- | --- |
| 1. Durable local capture | Inbox module, local review mode, add/list commands, backup/restore, migration dry run. | Offline capture; source and request deduplication; canceled/dry-run no-write behavior; interrupted batch recovery; restored item and receipt parity. |
| 2. Useful Mac and iPhone app | Foreground and start-at-login launchers, private Tailscale HTTPS setup, responsive list/detail views, manual capture, editing, done/archive/reopen. | Browser fixture checks plus real iPhone Safari over cellular/Tailscale; allowed-owner and denied-other-user checks; touch/keyboard use; stale edits; escaped hostile text; foreign-origin rejection; restart persistence and sleep/wake recovery. |
| 3. Explicit GitHub promotion | Exact draft preview, destination selection, durable delivery state, retry/reconciliation. | Synthetic success, known failure, ambiguous timeout, crash after remote create, and duplicate-click scenarios; separately record the operator's live publish/retry smoke. |
| 4. Personal backlog cutover | Reconciled import, local shortlist, updated capture instructions and operator docs. | Migration rerun preserves local edits, full source-receipt coverage, shortlist input privacy checks, real backup restore, and operator verification of each enabled capture route. |

Milestones 1 and 2 produce the useful small app. Complete 3 and 4 before claiming it replaces the existing workflow. Run the focused importer and shortlist suites as their interfaces change; fixture passes do not prove Messages permissions, remote publication, or personal-device usability.

Update `CONTEXT.md`, the affected workflow documents, capture instructions, and `_docs/architecture/system-overview.md` as each implemented path becomes real. Validate the updated overview with the tracked Mermaid validator. This planning document does not change the current system overview or accepted runtime behavior.

## Supporting references

- [Current ingestion workflow](imessage-todo-ingestion.md)
- [Current shortlist behavior](todo-shortlist.md)
- [Existing loopback workbench](../../issue-workbench/docs/agents/issue-workbench-web-sqlite.md)
- [Local approval ADR](../../../../docs/adr/0002-require-local-approval-for-imessage-todo-capture.md)
- [Python sqlite3 interface and backup support](https://docs.python.org/3/library/sqlite3.html)
- [SQLite backup API](https://www.sqlite.org/backup.html)
- [FastAPI application and static/template support](https://fastapi.tiangolo.com/advanced/templates/)
- [Tailscale Serve access and identity headers](https://tailscale.com/docs/features/tailscale-serve)
- [Serve persistence and restart behavior](https://tailscale.com/docs/reference/tailscale-cli/serve)


## Implementation and material refinements

- Inbox schema version 1 is separate from the legacy metadata-only state DB. Explicit
  SQL owns items, source receipts, frozen deliveries, imports, and metadata; all local
  mutations share a bounded lock and transactions, with a separate publisher lock.
- The CLI adds `add`, `capture`, `list`, `backup`, `restore`, `export`, `migrate`, app
  setup/config/login, `cutover`, and `recovery-release`. `capture` requires a matching
  operator-created host activation record; `add` remains available for a local pilot.
- FastAPI/Uvicorn and transitive dependencies are hash-locked. The browser uses a fixed
  owner HTTPS origin, strict request models, CSRF and identity checks, no persistent
  storage, and an in-memory editor. Delivery records are discoverable after reload.
- Restore adds a publication hold and quarantines pending deliveries in the staged DB
  before replacement. This review-driven addition closes a duplicate-publication risk
  when a backup predates a remote create. Backup receipts are committed after fsync.
- Migration accepts native fully paginated `gh` GraphQL exports and explicitly selected
  URLs; it imports every known source/dismissal receipt, including receipt-only records.
  Selected content retains source links for the local shortlist. Ambiguous closure and
  label/workflow mappings are reported for operator review. GitHub identities normalize
  repository case. Later local edits survive reruns; receipt association drift conflicts.
- The X-bookmark importer and legacy GitHub/Linear commands remain separate legacy
  workflows. The cutover runbook explicitly stops their use as canonical personal intake;
  no second publisher or bidirectional synchronization was added.
- Local shortlist assessment dates use separate UUID receipts. Public model requests
  use ephemeral IDs and canonical public X URLs; private notes and query strings stay local.

Live acceptance is a release boundary, not missing repository implementation. Follow
all operator checks in the runbook before treating this as the daily capture workflow.


## Acceptance status

All four milestones are implemented and synthetically verified. The repository
aggregate, real loopback/foreground restart tests, and desktop/mobile browser fixture
flows pass; independent Astra review has no outstanding material findings. See the
[validation record](imessage-todo-inbox-validation.md) for commands, counts, timing,
review fixes and the precise live-verification boundary. Operator setup and cutover
remain pending; this implementation does not activate itself.
