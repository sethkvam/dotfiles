# Local inbox: setup, migration, and recovery

This guide covers the optional personal-inbox application. Its commands apply
when the user chooses that application; they do not configure repository work
tracking or install global agent capture instructions.

The implementation is runnable from the checkout. Repository tests use synthetic
Messages and backlog fixtures. This document is the operator handoff; the agent has
not opened live Messages, migrated personal records, changed Tailscale, installed a
LaunchAgent, published an issue, or activated capture.

## Native iPhone, Apple Watch, and Mac clients

The SwiftUI clients and runnable Xcode project are under
[`apps/Inbox`](../apps/Inbox/README.md). iPhone and native Mac use the same private HTTPS
origin and authentication below; the watch relays through its paired iPhone.
Native edits require this checkout's `edit-receipts-v1` backend capability.
Signing, private-network setup, and physical paired-device acceptance remain
operator steps. Device queues are subordinate to this Mac-owned inbox.

Build the native Mac app with `bash apps/Inbox/scripts/build.sh mac`. Configure its
Connection with the existing HTTPS origin. Its sandboxed cache/outbox is separate
from the host's canonical SQLite database; it uses the same host interface as the
phone. No database migration or new service is needed for this integration.

Phone/Mac scenes refresh on activation and every five seconds after a completed
refresh while active. The watch requests refresh through the phone on that
foreground cadence. Browser tabs refresh while visible, retaining focused or dirty
editors and active review/publication drafts. A read failure retains the last list;
device writes stay queued for acknowledgment. Timings exclude network latency and
suspended background devices.

The watch's visible list comes from dated phone snapshots. A replayed receipt
acknowledges the original transaction without replacing that list. Open the phone
and watch to obtain a current snapshot after receipt delivery.

## Review 10 and saved links

Choose **Review 10** in the browser, iPhone, or Mac app to review up to ten oldest active
`inbox` items. The session keeps its original items and order even when list filters
or saved workflows change. Explore and Implement classify; Archive dismisses; Skip
leaves the saved item unchanged. Implement does not launch work or publish anything.
The queue ends explicitly; choose **Start a new review** for another batch.

A classification advances only after the Mac confirms the save. A lost browser
response shows **Retry save**, which resends the same request. Native actions use
the existing durable device queue and remain waiting until its Mac receipt arrives.
Revision conflicts require reloading and reviewing the latest saved item. Native
rejections also remain in **Queued** for the existing recovery workflow.

One-step **Undo** restores only the workflow/state field changed by the last
confirmed classification. It preserves your position and refuses to overwrite a
newer edit from another device. Previous/Next navigate without classifying. Browser
shortcuts are E/I/A/S/U and the arrow keys while the review dialog is open; typing
in fields and modifier shortcuts are ignored.

Closing review retains its place for this page/app session. Reloading the page or
relaunching the app resets review navigation and Undo. Canonical saves and native
queued actions retain their normal persistence. Resolve uncertain browser saves
before leaving the page; the browser warns while a review request is unconfirmed.

Saved-link cards show the item's saved title, domain and note excerpt for every
link. Cards request no metadata or images; opening a link is an explicit action.

## Launch and local pilot

Use Python 3.11+ and the existing `fzf` for Messages review. The SQLite CLI requires
only the Python standard library. From this implementation checkout:

```bash
export PATH="$PWD/STOWED/agents/.local/bin:$PATH"
imessage-todo add 'Synthetic launch check' --workflow inbox --request-id 00000000-0000-4000-8000-000000000001
imessage-todo list
imessage-todo app-setup
```

The first two commands commit/read the default inbox. For a disposable pilot instead,
set `IMESSAGE_TODO_INBOX` to a private temporary directory before running them. Reuse
the request UUID if a manual add result is uncertain. `add --json-stdin` accepts
`{request_id,title,notes,workflow,labels,urls}` and keeps content out of shell arguments.
Normal launch never installs/downloads packages; `app-setup` is the explicit install
of the hash-locked requirements into `~/Library/Application Support/imessage-todo/app-venv`.

Keep the implementation checkout at a stable path before installing login startup;
the LaunchAgent records absolute source/runtime/config paths. After review, Stow may
expose the same commands from a permanent checkout. Do not remove this worktree while
an installed LaunchAgent still points into it.

## Private HTTPS setup (operator only)

1. Inspect the installed client and current state locally:

   ```bash
   tailscale version
   tailscale serve --help
   tailscale serve status --json
   tailscale funnel status
   tailscale status
   lsof -nP -iTCP:8766 -sTCP:LISTEN
   ```

   Preserve the existing Serve configuration and inspect tailnet access policy in the
   admin console. Confirm the intended Mac/iPhone are personal untagged devices and
   that the owner's exact login is available. Restrict this service's port to the
   intended user/devices. The app enforces owner identity, but device restrictions
   belong in tailnet policy. Use a free HTTPS port and listener; preserve unrelated
   routes and permissions. Never run `serve reset` or enable Funnel for this inbox.

2. Substitute the actual node name/tailnet and owner login. Use the same HTTPS origin
   on both devices; no trailing slash. The example assumes unused Serve HTTPS port
   443 and local port 8766. If 443 is occupied, select a supported unused Serve port,
   include it in `--origin`, and use the same port in the Serve command.

   ```bash
   imessage-todo app-config \
     --origin 'https://YOUR-MAC.YOUR-TAILNET.ts.net' \
     --owner-login 'YOUR-EXACT-TAILSCALE-LOGIN' --port 8766
   imessage-todo app
   ```

   In another operator terminal, after reviewing existing routes:

   ```bash
   tailscale serve --bg --https=443 http://127.0.0.1:8766
   tailscale serve status
   ```

3. Open that HTTPS origin on the Mac, then iPhone Safari with Tailscale connected.
   Direct localhost browsing is intentionally denied because it lacks the authenticated
   proxy identity. Do not add a bypass identity setting for convenience. The app trusts
   the owning Mac's local processes; it is not a multiuser-host isolation boundary.

[Tailscale documents](https://tailscale.com/docs/features/tailscale-serve) that Serve
sanitizes identity headers, supplies login identity for untagged tailnet clients,
and also identifies shared-node visitors. The app rejects other logins and missing
identities. [Persistent Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)
survives client restart/reboot with `--bg`; it does not start Python.

## Start at login

Prepare and inspect a plist before activation:

```bash
imessage-todo app-login --output "$HOME/Library/Application Support/imessage-todo/inbox-preview.plist"
plutil -lint "$HOME/Library/Application Support/imessage-todo/inbox-preview.plist"
```

Stop foreground `app` with Ctrl-C before installing the same listener:

```bash
imessage-todo app-login --install
launchctl print "gui/$(id -u)/com.sethkvam.imessage-todo-inbox"
```

The per-user LaunchAgent starts at login and restarts after a crash. It uses an explicit
PATH, no inherited shell secrets, no access log, and mode-0077 umask. After a reboot,
the Mac must be awake, logged in, online, and connected to Tailscale. The tool does not
change sleep settings. Loaded pages retain unsent edits in memory; cold offline opens
may show Safari's network error. Closing/reloading the page loses unsaved drafts.

To stop or update the installed service:

```bash
launchctl bootout "gui/$(id -u)/com.sethkvam.imessage-todo-inbox"
```

Preserve the existing `~/Library/LaunchAgents/com.sethkvam.imessage-todo-inbox.plist`
before replacing it. Re-run `app-login --install` only once that exact old plist has
been moved aside. Never unload unrelated services or reset all Serve routes.

## Enable and verify GitHub promotion

Initially promotion is disabled. Configure explicit repositories only after normal
capture and device checks. Existing destination labels must match the preview labels;
create/review label definitions manually if needed.

```bash
imessage-todo app-config \
  --origin 'https://YOUR-MAC.YOUR-TAILNET.ts.net' \
  --owner-login 'YOUR-EXACT-TAILSCALE-LOGIN' \
  --repository 'OWNER/REPOSITORY' --enable-promotion
```

This checks repository access with `gh` under the same minimal environment/PATH used
by foreground and login app launch. Restart the app after changing config. Inspect one
synthetic item's exact repository/title/body/labels/operation marker, check confirmation,
and Publish. Verify one issue and its saved receipt. This is a separate explicit
publication, independent of capture approval. The local promoted item retains its
receipt and does not synchronize GitHub issue completion.

A failed preflight permits explicit retry. A timeout, invalid receipt, interrupted
sending, or receipt-save failure requires marker reconciliation. Retry scans all
issues in the fixed destination: one marker match records the receipt; zero or multiple
matches stay `needs-reconciliation` and never create again automatically. Keep the
operation ID and original draft. Inspect GitHub manually when ambiguity persists;
there is no force-create button. Preserve unresolved operations for investigation.

## Backlog migration

Stop legacy capture writers while taking the migration snapshot and reviewing cutover.
Migration never queries Messages or modifies GitHub. Keep old intake issues intact.

1. In an operator terminal with GitHub access, create a private export directory and
   save all open/closed issue pages. This is the exact shape accepted by migration;
   do not manufacture a `complete` flag for a truncated export.

   ```bash
   umask 077
   mkdir -p "$HOME/Library/Application Support/imessage-todo/migration"
   gh api graphql --paginate --slurp \
     -F owner=sethkvam -F name=todo \
     -f query='query($owner:String!,$name:String!,$endCursor:String){repository(owner:$owner,name:$name){nameWithOwner issues(first:100,after:$endCursor,orderBy:{field:CREATED_AT,direction:ASC}){nodes{url title body createdAt updatedAt state stateReason labels(first:100){nodes{name} pageInfo{hasNextPage}}} pageInfo{hasNextPage endCursor}}}}' \
     > "$HOME/Library/Application Support/imessage-todo/migration/github-pages.json"
   ```

   Check command success before continuing. Pagination errors, partial final pages,
   repeated cursors, repository mismatches, and incomplete selected-item labels stop
   migration. A concurrent changing remote backlog is not a stable snapshot: stop its
   writers, repeat export, and reconcile counts. Comments and attachments stay at their
   original issue links. The export contains approved private content: keep it local.

2. Dry-run explicit selected issue URLs (repeat `--select-url` for each selected item):

   ```bash
   imessage-todo migrate \
     --legacy-state "$HOME/Library/Application Support/imessage-todo/state.sqlite3" \
     --github-json "$HOME/Library/Application Support/imessage-todo/migration/github-pages.json" \
     --select-url 'https://github.com/sethkvam/todo/issues/123'
   ```

   No selected URLs means receipt-only migration, never implicit import of the entire
   backlog. The report includes all scanned source markers/issue identities, all legacy
   decisions, unmatched receipts, unresolved approvals, labels, ambiguous closures,
   workflow ambiguity, source drift, and receipt conflicts. Review every warning.
   An approved failure without content remains an unresolved hash, not an invented task.

3. Repeat the same exact selection with:

   ```text
   --apply --backup-directory "$HOME/Library/Application Support/imessage-todo/migration/backups"
   ```

   Apply creates a consistent legacy backup first, imports only selected approved content,
   and retains every known receipt, including outside that content selection. Validate
   reported legacy, GitHub, and marker coverage; item counts; source dates; labels;
   open/closed mapping; and a reviewed sample. Re-run the same import: no new items,
   local edits unchanged, external drift reported. Resolve receipt conflicts before going
   further. Legacy source identities remain authoritative even if content was not imported.

4. Local shortlist:

   ```bash
   todo-shortlist --local list
   todo-shortlist --local assess --dry-run
   ```

   Only canonical public X URLs and fetched public previews reach the existing model
   path. Private titles/notes/labels, stable inbox IDs, and query parameters remain local.
   Normal list uses no model; `assess` remains explicit and bounded. Local assessment
   receipts are separate from GitHub numeric receipts. To translate old assessment dates,
   provide a reviewed JSON map of issue number strings to canonical issue URLs and run
   the documented `--translate-legacy --legacy-map PATH` option; only exact imported
   `external_url` mappings qualify. Preserve the legacy receipt file.

## Capture workflow cutover

After migration reconciliation, backup restore proof, and Mac/iPhone smoke:

```bash
imessage-todo cutover --migration-reviewed --devices-reviewed
```

This takes a backup and writes a private activation record matching this hostname and
inbox path. Verify each enabled personal-inbox route below. For explicit personal-inbox CLI capture,
a different host, absent activation, or unavailable inbox returns
`NOT CAPTURED`; preserve the draft and use the authenticated app on the owning Mac.
There is no silent fallback to GitHub or another SQLite file.

| Writer | Chosen behavior after cutover |
| --- | --- |
| Messages picker | Operator runs `imessage-todo review --local`; configured self-conversations and final confirmation remain required. Legacy GitHub/Linear review stays available only as an explicitly separate workflow. |
| Explicit personal-inbox CLI capture | When the user requests this destination, use `imessage-todo capture --json-stdin` with a stable request UUID and matching host activation; returns local item UUID/workflow after commit. |
| Mac/iPhone manual capture | Authenticated private app; Save returns a local receipt. |
| X-bookmark importer | Retained as a separate legacy GitHub workflow; stop using it for canonical personal intake at cutover. Use the app/add command for chosen bookmarks. No automatic sync added. |
| Manual GitHub intake | Stop using it for this personal inbox after cutover. Keep it only for deliberate independent GitHub work. Existing issues remain migration references. |

## Backup, restore, rollback

```bash
imessage-todo backup "$HOME/Library/Application Support/imessage-todo/backups" --keep 10
imessage-todo export "$HOME/Library/Application Support/imessage-todo/export-YYYYMMDD.json"
```

Backups use SQLite's backup API, full record parity, fsync, dated copies, and bounded
retention. Export requires a new file. Choose a dedicated backup folder and a separate
encrypted backup destination as well; another file on the same Mac does not cover loss
of the device. SQLite is not application-level encryption. Keep private folders 0700
and databases/journals/exports/backups 0600; use normal OS/disk protection.

Restore procedure:

1. Stop foreground/login app, Messages local reviewer, and all CLI writers. Export or
   back up current post-cutover data first. Record current publication receipts.
2. Run `imessage-todo restore /ABS/PATH/backup.sqlite3 --writers-stopped`.
3. The tool validates schema/integrity and full records, preserves the replaced DB at
   the returned `preserved_path`, and verifies restored counts. Newer/unknown databases
   are rejected, never rebuilt as an empty inbox. Inspect a sample of items/receipts
   against the backup and retained post-backup history before restarting capture.
4. Restored non-successful deliveries are quarantined before atomic replacement, and
   a publication hold blocks new promotions. Reconcile preserved later operations and
   remote marker receipts before any release. Export the preserved DB with
   `IMESSAGE_TODO_INBOX=/ABS/PRESERVED/PATH imessage-todo export /NEW/PRIVATE/export.json`.
   Keep later captured items and receipts; do not discard them to simplify rollback.
5. After manually reconciling all post-backup publication history, use
   `imessage-todo recovery-release --history-reconciled --writers-stopped`.
   This assertion releases only new-operation hold; existing ambiguous operations still
   require marker reconciliation. If history cannot be reconciled, retain the hold.
6. Restart app, verify records and a small synthetic save/reload, then resume writers.

A personal-inbox workflow rollback means stopping local writers, preserving/exporting
every item added since cutover, moving the activation record aside, and deliberately
choosing the personal-inbox routes to resume. Global agent instructions are outside
this app's recovery procedure. Restoring a pre-cutover database alone is not rollback.
No cleanup command deletes GitHub references or post-cutover tasks.

## Required live device smoke

Record date/device/client versions and each result. These checks remain operator work:

- Mac HTTPS and iPhone Safari over cellular/Tailscale can open the inbox; another login,
  shared visitor, tagged/missing identity, and LAN direct listener access are denied.
- Add from both devices, edit title/notes/workflow/labels/links, search, complete/archive,
  find retained items and reopen. Touch targets and keyboard scrolling remain usable.
- Edit the same revision on both devices: second save conflicts and retains unsent text.
- Sleep/disconnect the host during editing: no false Saved; reconnect and retry. Test
  host app restart, login startup after reboot, and persistent Serve separately.
- Messages dry run and cancel do not write; selecting one link excludes unselected
  siblings; repeat confirmed local review suppresses existing source receipts.
- Review/publish one synthetic GitHub draft and observe exactly one durable receipt.
- Restore a synthetic backup to a separate private fixture DB first, compare counts
  and sample content, then follow the real recovery procedure only when needed.
- Verify every enabled personal-inbox route in the cutover table returns the intended
  local receipt.

## Repeat repository verification

From the checkout after explicit dependency setup, the aggregate command uses the
installed app runtime (override with `IMESSAGE_TODO_APP_PYTHON` for an isolated venv):

```bash
python3 -B _scripts/check.py
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
git diff --check
```

The browser acceptance harness requires a real browser and Playwright CLI. It proxies
only the reserved synthetic origin to the temporary fixture server, supplying test
identity headers. This is a simulation of the Serve boundary, not live tailnet proof:

```bash
"$HOME/Library/Application Support/imessage-todo/app-venv/bin/python" -B \
  _scripts/imessage-todo-app-fixture.py
# Another terminal:
playwright-cli -s=inbox-fixture open about:blank --headed
playwright-cli -s=inbox-fixture run-code --filename _scripts/test-imessage-todo-browser.js
playwright-cli -s=inbox-fixture eval 'window.__inboxSmokeResult'
```

The completed marker must have `passed: true`. The CLI may report the intermediate
unsaved-draft confirmation before the entire asynchronous script has finished; inspect
the final marker. Screenshots are written to `output/playwright/`. Stop the fixture
server with Ctrl-C and close only the `inbox-fixture` browser session afterward.

For Review 10 regressions, start a separate disposable fixture on port 18767 and
run `_scripts/test-imessage-todo-review-browser.js` with the same CLI. This harness
seeds twelve synthetic items, checks stable selection, delayed and lost receipts,
stale reads, revision conflicts, Undo races, keyboard guards and finite completion.
It returns `passed: true` only when all assertions finish. It archives existing
active items in that disposable fixture, so never point it at the personal inbox.

```bash
"$HOME/Library/Application Support/imessage-todo/app-venv/bin/python" -B \
  _scripts/imessage-todo-app-fixture.py --port 18767
# Another terminal:
playwright-cli -s=inbox-review open about:blank --headed
playwright-cli -s=inbox-review run-code --filename _scripts/test-imessage-todo-review-browser.js
playwright-cli -s=inbox-review close
```
