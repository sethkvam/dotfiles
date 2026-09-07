# Inbox cross-platform integration

Implementation contract, 2026-09-07. Reference root:
`/Users/kvams/Documents/ChatGPT/scaffold` (read-only). Target: this repository.

Implemented and locally verified. See the [verification record](../apps/Inbox/SCAFFOLD-VERIFICATION.md)
for commands, review findings resolved, and remaining operator/device checks.

## Adopt, adapt, retain

| Decision | Reference path | Target path | Purpose |
| --- | --- | --- | --- |
| Adapt shared Apple modules | `apple/TodoShared/Sources/TodoCore/` | `apps/Inbox/Core/`, `apps/Inbox/Shared/` | Preserve durable Inbox semantics; concentrate foreground synchronization behind a small testable interface. |
| Adapt shared views | `apple/TodoShared/Sources/TodoUI/` | `apps/Inbox/UI/` | Phone and Mac share capture, detail, review, and connection views. Watch keeps compact views. |
| Adopt a Mac entry point | `apple/Apps/` | `apps/Inbox/macOS/`, `apps/Inbox/generate-project.py` | Add native macOS to the existing project and existing host interface. |
| Adapt foreground refresh | `web/`, `apple/TodoShared/Sources/TodoCore/` | `static/app.js` under the existing imessage-todo source; `apps/Inbox/Core/`, `Shared/InboxModel.swift` | Refresh active clients automatically without discarding drafts, receipts, or offline actions. |
| Adopt reproducible checks | `scripts/` | `apps/Inbox/scripts/`, `_scripts/` | Build all Apple targets and exercise a disposable real backend. |
| Retain backend | `backend/` is reference only | `STOWED/agents/.local/share/imessage-todo/` | Keep Python/FastAPI, authoritative SQLite, CLI, capture gate, and publication/recovery contracts. |
| Retain watch relay | Reference watch uses direct networking | `apps/Inbox/Shared/WatchBridge.swift` | iPhone remains the watch's private-network relay and durable receipt carrier. |

## Interface and lifecycle decisions

- Keep the HTTP and database schemas compatible. No new canonical store, automatic
  migration, or snapshot-revision counter. Item revisions check edits, request UUIDs
  identify durable actions, and client request generations order asynchronous reads.
  A revision is not a global clock or proof that a restored server is newer.
- A newly completed authoritative read can replace an older cache even when item
  revisions decrease after operator restore. Late requests must not overwrite a
  newer read or a local receipt. Operator stop/reconcile-before-resume procedures
  remain required after restore. The existing restore hold protects publication;
  it is not an automatic client edit/capture quarantine.
- Poll phone/Mac and visible browser clients every five seconds after a request
  completes. Read immediately on activation. Serialize refresh/delivery. Stop
  polling when inactive; preserve any uncertain mutation UUID for retry.
- Watch refresh remains relay-based and best effort. No background timing promise.
- Local capture/edit queues and rejection tombstones remain durable. A receipt
  becomes visible as saved only after local persistence succeeds. Refresh preserves
  the original item revision and text in an open editor or review session.
- Mac uses a single application-owned model and private cache/outbox, HTTPS through
  the existing configured origin, system TLS, and no fabricated identity headers.
  It does not open the authoritative database directly.
- Keep the existing source-based Xcode generator and Swift package. Add meaningful
  shared view directories rather than an additional package/build-system migration.

## Ownership for this implementation

- Lead: this contract; project/package configuration; app entry points;
  WatchBridge platform compilation; backend integration fixture/probe; scripts;
  glossary/architecture/operations docs; builds, review, and final acceptance.
- Apple synchronization: `Shared/InboxModel.swift`, new Core synchronization files,
  and focused Swift synchronization tests. No project or view edits.
- Apple views: move phone views (except `InboxApp.swift`) to `UI/`, adapt those views
  to iOS/macOS. No project, Core, model, or app entry-point edits.
- Browser synchronization: existing `static/app.js` and a focused browser refresh
  test. No backend, shared fixtures, or existing review test edits.

## Completion evidence

1. Baseline and design (15%): inspect both implementations and run cheap checks.
2. Integrated code (45%): Mac target, shared UI, automatic refresh with retained
   queue and draft guarantees, reproducible scripts.
3. Verification (30%): focused Swift/backend/browser checks, real HTTP integration,
   affected builds and UI inspection, including concurrency and recovery cases.
4. Review and delivery (10%): resolve supported findings, update operating docs and
   architecture, record exact commands and external device checks.

Use synthetic data throughout. Personal data, live service activation, cutover,
Tailscale changes, signed devices, and external publication remain operator steps.
No commit or push is requested.
