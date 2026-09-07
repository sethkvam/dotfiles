# Inbox implementation contracts

The [cross-platform integration contract](imessage-todo-scaffold-integration.md)
records the shared phone/Mac views and foreground refresh added on 2026-09-07.
It preserves this document's host HTTP/storage and publication contracts.

Lead-owned integration contract, 2026-09-06. Read with the exact SQLite app plan.

## Ownership (one-level delegation)

- Lead: this contract, schema.sql, ingest.py, inbox_cli.py, app.py, launchers,
  dependency lock/setup, app/integration/browser tests, domain/workflow/architecture docs.
- Astra storage: inbox.py, migration.py, _scripts/test-imessage-todo-inbox.py,
  _scripts/test-imessage-todo-migration.py. Own storage implementation and recovery tests.
- Astra delivery: promotion.py, _scripts/test-imessage-todo-promotion.py.
- Luna UI/shortlist: static/*, shortlist.py, _scripts/test-todo-shortlist.py.
- Later independent Astra reviewer: read-only all contributed code.

No agents may delegate. Changes to these contracts require lead agreement.

## Database contract

schema.sql is authoritative version 1, default rollback journal, foreign keys,
5-second busy timeout. Each operation opens/closes its own connection. All writers
and restore use a cooperative advisory lock `<db>.lock`; network publication uses
separate `<db>.publish.lock` and never holds a DB transaction during networking.
Private parent mode 0700; files 0600. Refuse incompatible/nonempty unknown databases.
Source namespace keys `messages:<occurrence_hash>`, `manual:<request_uuid>`,
`github:<canonical_issue_url>`. Exact source identity suppresses recapture; URL
matches warn and require explicit override only in the existing Messages review.

Items expose dict fields: id (UUID string), title, notes, urls (list[str]),
source_date, captured_at, updated_at, revision (positive int), workflow
(inbox/explore/implement), labels (list[str]), state (active/done/archived/promoted),
external_url (nullable). Explicit state edits allow active/done/archived;
promoted is assigned by successful delivery and cannot be reopened as personal work.
Title 1..240 chars, notes <=32000, <=32 HTTP(S) URLs <=2048 chars each,
<=20 labels <=80 chars each. Never retain unapproved candidate text or public previews.

## Inbox Python API

`Inbox(path: Path)` does not create anything; `initialize()` explicitly creates schema.
`default_path()` respects IMESSAGE_TODO_INBOX, otherwise plan's Application Support path.
`transaction()` context manager initializes when necessary, locks and yields sqlite3
connection with Row factory; rollback on exceptions. Promotion/migration may use it.
`read()` read-only context manager; missing database is safe empty for list/receipts;
read must not initialize or modify a database. `get(id)` missing raises NotFound.
`list_items(q='', state='active', workflow='') -> list[dict]` (state='all' supported).
`capture_batch(captures, dismissals=[]) -> list[dict]` atomically creates/reuses items.
Each capture is `{title,notes,urls,workflow,labels,source_date,sources:[receipt]}`.
Each receipt is `{source_key,candidate_hash?,source_hash?,occurrence_hash?,source_marker?,legacy_url?}`.
Dismissals are receipt dicts only, no content. Legacy approved receipts can transition to captured or dismissed after explicit re-review. Duplicate payload retries return existing
item without overwriting later edits. Conflicting identities must fail atomically.
`add(title, notes='', workflow='inbox', labels=[], urls=[], request_id=...) -> dict`.
`edit(id, revision, changes: dict) -> dict` checks revision atomically.
`receipts() -> list[dict]`; `counts() -> dict`; `backup(directory, keep=10) -> Path`;
`restore(backup_path) -> dict` exclusive lock, validate schema/integrity, preserve current
DB, parity check; restore takes publish.lock before db.lock; `export_json(path)` private atomic complete export;
`last_backup() -> str|None`.
Errors: InboxError (safe message), Conflict(InboxError), NotFound(InboxError).

## Promotion Python API

`Publisher(inbox, repositories: list[str], client_factory=...)`.
`preview(item_id, revision, repository) -> dict` pure preview, no delivery write.
Preview shape `{item_id,revision,repository,title,body,labels,operation_id}`;
operation_id deterministic for item/destination, marker included visibly in body.
`confirm(preview: dict) -> dict` validates exact server-recomputed draft AND current
revision, commits frozen queued delivery, then publish. Existing operation returns or
reconciles its frozen delivery regardless of subsequent item edits; never swaps drafts.
`retry(operation_id) -> dict` explicit retry; `get(operation_id) -> dict`.
Delivery shape includes operation_id,item_id,repository,revision,title,body,labels,
status,attempts,error_category,external_url. Unique item/destination.
Queued -> sending -> succeeded/failed/needs-reconciliation. All uncertain network
failures, interrupted sending, invalid receipts or persistence failures require marker
reconciliation. Complete scan with zero matches after ambiguity DOES NOT authorize
another create: remain needs-reconciliation. Only demonstrably pre-send failure can
retry create. One exact match commits receipt; multiple matches require operator.
Reuse existing GitHubClient only where useful; enforce exact repository receipt URL,
bounded timeout and full pagination for marker scan, no raw subprocess errors logged.

## HTTP contract (lead implements)

FastAPI/Uvicorn bound exactly 127.0.0.1. Config exact HTTPS origin and owner login;
every request requires matching Host and Tailscale-User-Login (single header each).
POST requires exact Origin, JSON content type, process random X-CSRF-Token.
No CORS; no-store, CSP self only, no inline script/style, no request/error content logs.
Strict request models extra=forbid, bounded body, fixed routes/assets only.
GET /api/config -> {csrf_token,repositories,last_backup};
GET /api/items?q=&state=active|done|archived|promoted|all&workflow= -> {items};
GET /api/items/{id} -> item with deliveries array (durable publication discovery after reload);
POST /api/items {request_id,title,notes,workflow,labels,urls} -> item;
POST /api/items/{id}/edit {revision,changes:{title?,notes?,workflow?,labels?,urls?,state?}} -> item;
POST /api/items/{id}/preview {revision,repository} -> preview;
POST /api/promotions {confirmed:true,preview:<exact preview>} -> delivery;
POST /api/promotions/{operation_id}/retry {confirmed:true} -> delivery;
GET /api/promotions/{operation_id} -> delivery.
Errors {error: safe_message}, 409 stale/conflicting, 404 missing, 400 invalid, 403 denied.

## UI and shortlist

Responsive list + detail screen, manual capture stable crypto.randomUUID per draft;
keep unsent forms in page memory on failed request, never localStorage/service worker.
Render textContent only, HTTP(S) links only. Show Saved only after receipt. Preview
exact title/body/labels/repository and explicit confirmation; show ambiguous retry state.
Local shortlist opt-in `--local` initially, reads Inbox items and stable UUID receipt
keys in separate local assessment file. Preserve legacy path, limits, explicit model
invocation and public-only model payload. Confirmed mapping translation via external_url
only; never infer from titles. No private content/IDs leak into model request.

## Acceptance

Run fixture suites for importer, inbox, migration, promotion, app and shortlist;
real loopback + desktop/mobile browser fixture checks; Mermaid validator; diff check.
All personal Messages/GitHub backlog data, remote writes, Tailscale modification,
launchd activation and live Mac/iPhone checks remain operator-run.

## Review-driven recovery and cutover refinements

Every restore quarantines non-successful deliveries and writes
`restore_publication_hold=1` into the validated staged database before replacement.
New promotions are held; existing deliveries can reconcile their marker. An explicit
operator `recovery-release --history-reconciled --writers-stopped` releases the hold
only after comparing preserved post-backup history and remote receipts; ambiguous
operations remain quarantined. This avoids treating a missing restored delivery as
proof that it was never sent.

`add` is an explicit local pilot capture. The agent-facing `capture` command additionally
requires an operator-created private activation record matching this host and DB.
`cutover --migration-reviewed --devices-reviewed` backs up then writes that record.
No marker on a remote host means NOT CAPTURED, never an empty second canonical inbox.


## Native client extension (2026-09-06)

`apps/Inbox/` adds SwiftUI iPhone and watch clients; see its README for setup,
delivery semantics, privacy, and operator acceptance. The watch relays through
the iPhone. Devices retain subordinate queues/caches and keep stable request UUIDs.
Only a persisted Mac response permits a saved acknowledgment.

GET `/api/config` additionally returns `capabilities: ["edit-receipts-v1"]`.
POST `/api/items/{id}/edit` accepts optional `request_id` (UUID). Legacy callers
remain revision-only. Native callers always supply the UUID. In the existing
metadata table, `edit_receipt:<UUID>` stores the canonical payload digest and
frozen committed item response in the edit transaction. Identical retries return
that response without modifying later revisions; changed-payload reuse is 409.
Backup/export/restore include these receipts without a schema change. The native
client refuses edits against servers lacking this capability.

Device queues remain visible on failure. Conflicts require explicit review and a
new edit based on the latest revision; retries never silently rebase. Neither
client provides a GitHub publication action. Existing live-data, Tailscale, and
login activation steps remain operator-owned.
