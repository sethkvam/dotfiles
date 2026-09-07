# PR #17 preservation assessment

Reviewed 2026-09-06. Recommendation: close PR #17 without merging its application;
retain the source references below for a focused review feature in the new inbox.
The source assessment below is historical; see the implementation follow-through
for the current status.

## Implementation follow-through — 2026-09-07

Implemented locally against `master` at `9683db0`: Review 10 in the web and native
iPhone clients, fixed oldest-first queues, quick classification and keyboard
controls, confirmed-save advancement, revision-checked Undo, explicit completion
and Skip, and compact cards using every saved link's domain plus local title/notes.
The existing API and native outbox remain the write owners; no schema migration
or additional canonical store was introduced. Review navigation is session-local.

Regression coverage lives in `_scripts/test-imessage-todo-review-browser.js`,
`apps/Inbox/Tests/ReviewSessionTests.swift`, and native UI tests. See the
[validation record](../imessage-todo-inbox-validation.md) and
[operations](../imessage-todo-inbox-operations.md#review-10-and-saved-links).
Remote metadata/images remain deferred. The pinned source map below preserves
that follow-up's implementation and adversarial-test references.
PR #17 was closed without merging on 2026-09-07, with its original head unchanged.

## Comparison and evidence

- Old application: [PR #17](https://github.com/sethkvam/dotfiles/pull/17), exact head
  `e28fcf376d1af99e0a48fd6b121721ed0d8cba65`.
- New application: dotfiles `master` at
  `0347eeae4ee7292427e708c73b15f06543b88f77`, plus the current local inbox backend
  edits and untracked `apps/Inbox` iPhone/Watch client. Native observations refer
  to work in progress, not a released or committed client.
- Read the old implementation, its design/runbook and regression tests; compared
  the current web UI, storage API, native list/detail views and outbox.
- Source-level assessment only. No browser/device checks, tests, private inbox
  access, GitHub mutations, or application edits were performed for this review.

## Preserve first: one finite review flow

The inbox currently supports capture, search, workflow/state filtering, editing,
completion, archiving and controlled publication. The web UI uses a list and
editor; the native client uses a list, detail and editor. Neither inspected client
provides a finite classification session with automatic advancement and Undo.

Add a single **Review 10** entry point, initially selecting up to ten oldest active
`inbox` items. Freeze their IDs and order for that session. Show the current item,
notes and saved links, progress, and explicit actions for Explore, Implement,
Archive and Skip. Finish at the end instead of wrapping or silently refilling.
Ten is a proposed starting size, not an inherited requirement.

Changing workflow should write through the existing revision-checked inbox edit
API. Keep labels and other fields unchanged. Implement remains a classification;
publication and agent execution remain separate actions.

| Preserve | Value | Adaptation for the inbox |
| --- | --- | --- |
| Focus with stable item order | Turns backlog review into a task with an end | Keep session IDs separate from live list filters; a workflow change must not remove the next item or reorder the session |
| Quick actions and keyboard navigation | Avoid opening an editor for every classification | Use the inbox's existing workflow/state names; keyboard actions must ignore text fields, dialogs and modifier shortcuts |
| Save, then advance | A failed request must not make an item disappear from attention | Advance after the Mac confirms the revision; retain selection and show failure otherwise |
| One-step Undo | Makes fast classification recoverable | Restore only changed workflow/state fields using the saved revision; reject a conflict instead of overwriting another device's edit |
| Item-specific controls and stale-response handling | Clicking one row must never change a different selected row | Pass the exact item UUID; disable that item's duplicate actions; use current revisions and existing outbox ownership |
| Session completion and Skip | Allows intentional review without inventing permanent states | Track reviewed/skipped IDs in the session; do not infer completion from `workflow != inbox` |

The old Daily algorithm uses ten oldest pending, ten recently updated pending,
and five staged items. Preserve its deterministic ordering and deduplication
principles, not that exact composition: staged GitHub changes have no corresponding
place in the new canonical inbox.

Native adaptation requires care. Its durable outbox already distinguishes queued
actions from Mac-confirmed saves. For an initial review mode, advance after server
confirmation. A future offline session could explicitly count queued actions, but
must not call them saved or reviewed successfully. Undo must not cancel an action
whose delivery is uncertain; offer it after confirmation and perform a fresh edit.

## Preserve later: link recognition

PR #17's cards combine a domain, preview title, short description and optional
image. This is useful for recognizing saved reading material without reopening
every URL. The current web/native inbox presents saved URLs as links. The existing
shortlist code already has a narrower public-X-preview path, so account for that
before introducing another fetcher.

Start with a compact card showing the saved item's title, domain and note excerpt;
that needs no remote request. Treat remote title/description/images as an optional
follow-up, fetched only with deliberate preview enablement or an explicit action.
Keep the user's title primary, cached metadata secondary, and retain useful content
when an image or preview fails. Preserve all saved links rather than adopting the
old single-primary-URL item model.

The old preview fetcher and its adversarial tests are useful reference material:
public-address checks, pinned connections, redirect revalidation, response bounds,
restricted image types and local image delivery. They are not a security approval
for transplantation into a Tailscale-accessible service. The old sync fetches
multiple candidate previews when enabled; do not inherit that network behavior
implicitly. Preview cache remains disposable and separate from canonical notes.

## Defer or discard

- **Four permanent modes:** combine Focus and the finite batch into one review
  feature first. Keep Grid as an optional future link-browsing presentation.
- **Five-lane board:** adds another navigation surface without a demonstrated
  need. Current workflow filters already cover the core grouping.
- **Agent / Personal / Pending taxonomy:** use Explore/Implement, existing labels,
  and explicit Skip. Personal is not a workflow; Pending already describes native
  delivery state. Dismiss maps to Archive, not Done or a GitHub issue closure.
- **GitHub read model, sync IDs and batch-apply engine:** superseded by the
  canonical SQLite inbox, item revisions and separate publication receipts.
- **GitHub comments, issue numbers and importer-marker parsing:** source-specific
  assumptions, not requirements for manual or locally captured inbox items.
- **Unread and arbitrary stale filters:** need explicit semantics and trustworthy
  metadata before adoption. Oldest-first review is a smaller useful starting point.
- **Fixture artwork, Font Awesome bundle and the entire stylesheet:** reference
  material rather than dependencies the inbox needs. Keep its existing visual system.
- **Disposable database reset instructions:** apply only to the old workbench;
  never transfer them to the canonical inbox database.

## Exact source preservation map

All links below pin the PR head, so they do not follow later branch changes.

| Source | What to retain |
| --- | --- |
| [Review session and mutation coordination](https://github.com/sethkvam/dotfiles/blob/e28fcf376d1af99e0a48fd6b121721ed0d8cba65/STOWED/agents/.local/share/todo-workbench-web/static/app.js#L183-L337) | `beginReviewSession`, `reviewOutcomeStaging`, `reviewCoordinator`; behavior reference, not a wholesale JS copy |
| [Keyboard handling](https://github.com/sethkvam/dotfiles/blob/e28fcf376d1af99e0a48fd6b121721ed0d8cba65/STOWED/agents/.local/share/todo-workbench-web/static/app.js#L392-L413) | Explicit item targeting, typing guards and bounded navigation |
| [Daily selection](https://github.com/sethkvam/dotfiles/blob/e28fcf376d1af99e0a48fd6b121721ed0d8cba65/STOWED/agents/.local/share/todo-workbench-web/app.py#L1441-L1467) | Pure bounded selection with deterministic tie-breaking; replace GitHub issue-number ties with UUIDs |
| [Preview implementation](https://github.com/sethkvam/dotfiles/blob/e28fcf376d1af99e0a48fd6b121721ed0d8cba65/STOWED/agents/.local/share/todo-workbench-web/app.py#L519-L711) | Metadata parser, pinned HTTP connections and bounded fetcher, plus preceding URL/address validation helpers |
| [Browser regressions](https://github.com/sethkvam/dotfiles/blob/e28fcf376d1af99e0a48fd6b121721ed0d8cba65/_scripts/test-todo-workbench-web-outcome.spec.mjs#L344-L738) | Correct target; per-item saving; stale detail; failure; stable session; Undo races; no wrap at end |
| [Digest and preview tests](https://github.com/sethkvam/dotfiles/blob/e28fcf376d1af99e0a48fd6b121721ed0d8cba65/_scripts/test-todo-workbench-web.py#L280-L292) | Determinism/bounds test; preview adversarial cases begin at line 359 |
| [Design contract](https://github.com/sethkvam/dotfiles/blob/e28fcf376d1af99e0a48fd6b121721ed0d8cba65/_docs/todo-workbench-design.md) | Interaction rationale and historical design reference |

Implementation entry points in the new app are
`STOWED/agents/.local/share/imessage-todo/static/app.js` (`renderList`, `save`),
`inbox.py` (`list_items`, `edit`), and the native `InboxListView`,
`ItemDetailView`, `InboxModel` and `Outbox`. Keep canonical writes behind those
existing owners. A session can initially be client-local; persistence across
devices or restarts is a separate requirement, not a reason to add review tables now.

## Acceptance scenarios worth carrying forward

1. An inline action changes its row's UUID even when another item is selected.
2. Save failure or revision conflict retains the current item and permits recovery.
3. A stale list/detail response cannot overwrite a newly confirmed classification.
4. Successful classification advances once; a late completion cannot hijack a
   different session the user has since opened.
5. Refresh, filtering and newly captured items do not change a running batch's IDs.
6. Undo restores the previous classification without rewinding selection; an old
   Undo response cannot consume a newer Undo. Another-device edits cause a conflict.
7. Skip leaves canonical content unchanged; completion stops at the finite end.
8. Native queued actions are never presented as server-confirmed changes.
9. Optional previews fail independently of review; remote metadata never replaces
   private notes or executes as content.

Existing inbox tests already cover capture retries, revision conflicts, draft
retention and publication receipts. Reuse them; port only the new session/Undo
scenarios when the corresponding feature is implemented.
