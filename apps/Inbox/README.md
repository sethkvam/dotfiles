# Inbox for iPhone and Apple Watch

Native SwiftUI clients for the existing Mac-owned SQLite inbox. The iPhone uses
its configured private HTTPS origin over Tailscale. The watch relays through the
paired iPhone with WatchConnectivity. The Mac remains the only authoritative
inbox; device files contain caches, queued actions, and delivery receipts.

## Open and run

1. Open `Inbox.xcodeproj` in Xcode 26.6 or a compatible newer Xcode. The deployment
   targets are iOS 17 and watchOS 10; no third-party Swift packages are required.
2. Select the **Inbox** scheme for iPhone or **InboxWatch** for Apple Watch. Choose
   an installed simulator and Run. A fresh simulator starts with an empty cache.
3. For physical devices, select your signing team on both app targets. If you
   change bundle IDs, keep the phone ID, watch ID, and the watch's
   `WKCompanionAppBundleIdentifier` aligned. Pair the watch with that iPhone.
4. Follow the existing [Mac setup](../../_docs/imessage-todo-inbox-operations.md).
   Install this checkout's updated `app.py` and `inbox.py` together, then restart
   the service through your existing operator-managed launch process.
5. On iPhone, open **Connection** and enter exactly the Mac app's HTTPS origin,
   e.g. `https://YOUR-MAC.YOUR-TAILNET.ts.net` (include a configured port if used;
   omit any trailing slash or path). Connect Tailscale on the iPhone. The service
   retains its owner, Host, Origin, CSRF, and loopback checks.
6. Open the phone and watch apps. The watch shows up to ten active items from the
   phone's last successful refresh. It can capture a title/workflow using system
   text input or dictation, and queue completion of a recent item.

Xcode is selected per command below; no global `xcode-select` change is needed.
The checked-in project is ready to open. After adding/removing Swift source files,
run `python3 apps/Inbox/generate-project.py` from the repository root. The generator
uses only Python's standard library and overwrites project/scheme files. Preserve
any intentional local project changes before regenerating.

## Everyday behavior

- iPhone capture includes title, notes, workflow (`inbox`, `explore`, `implement`),
  comma-separated labels, and one HTTP(S) link per line.
- Search covers cached titles, notes, and links. Workflow/state filters include
  active, done, archived, and promoted items. Pull to refresh reads the Mac.
- Edit, complete, archive, and reopen use the item's original revision. Promoted
  items retain the backend's state restrictions. Publication stays in the existing
  separately confirmed workflow; these clients have no publication action.
- **Queued on this device** is a successful device-file write, not a Mac receipt.
  **Saved to inbox** appears only after a successful host response has itself been
  persisted locally. Completion haptics follow that confirmation.
- Watch actions remain on the watch until the Mac receipt returns, even after the
  iPhone has accepted the action. Duplicate foreground/background transfers reuse
  the same UUID. Opening the apps or tapping Retry/Refresh resumes delivery.
- Background delivery is best effort. The phone must reach the Mac via Tailscale;
  the Mac must be awake, logged in, and running the service. Opening both apps is
  the most direct way to refresh. There is no background polling service.
- Rejected/conflicting edits remain visible with their original content in Queued.
  Refresh and review the latest item, copy any text to keep, discard the rejected
  action, and create a new edit. A discarded rejection remains a tombstone so an
  old watch transfer cannot resurrect it. If a watch rejection is also present on
  the phone, dismiss it on both devices after review.
- Uncertain actions cannot be discarded in the UI. Retry preserves their identity.
  One pending edit per item prevents later offline edits from silently overwriting
  earlier changes. Captures can be queued independently.
- The Connection origin is fixed after its first successful read. A mistyped,
  unreachable address can be corrected before that point. Moving to a different
  inbox requires operator reconciliation of both device queues first; the app does
  not silently send pending content to a different host.
- The App Shortcut **Capture a thought** opens the capture form. It does not save
  an item until the person taps Save.

## Review 10

On iPhone, **Review 10** selects up to ten oldest active inbox items after attempting
a refresh. Filters do not change the session. Explore, Implement and Archive use
the existing outbox; the screen advances only when the Mac receipt is persisted.
Skip changes no saved data. Previous/Next keep the fixed order, and the finite end
requires explicitly starting another review. Implement only changes the workflow.

Undo restores the last confirmed workflow/state field using that save's revision;
a newer device edit causes a conflict. Your current position stays unchanged. Use
Queued for rejected-action recovery, then reload the saved items before retrying.
Closing the sheet retains the session; app relaunch resets navigation and Undo
while preserving queued actions. Older caches without capture dates require a
successful refresh before classification. Saved-link cards use local title, domain
and notes without fetching remote previews.

## Privacy, persistence, and recovery

Device state is a private, atomically replaced JSON file under Application Support
(`Inbox/device-state.json`), with file protection until first device unlock and
0700/0600 permissions. The folder is excluded from device backup, so pending
captures stay device-local. Keep the apps installed until queues are resolved;
removing an app removes its unsent queue. There is no CloudKit replication,
analytics, shared app-group container, credential storage, or custom TLS trust.

The HTTP client uses ephemeral URL sessions, no URL cache or cookie store, normal
system TLS verification, and rejects redirects. It never supplies a Tailscale
identity header; the authenticated Serve proxy owns that identity. The process
CSRF token is fetched before each write and never persisted. No ATS exception or
public network listener is added.

A damaged/unreadable local state file stops saving and preserves the file. Do not
replace it with empty state to recover. Preserve a device container copy using
Xcode's device tools and reconcile queued UUIDs against the Mac before resetting
an installation. Device receipts/rejection tombstones are retained for replay;
there is no automatic retention pruning in this first version.

Mac edit receipts use `metadata` keys `edit_receipt:<UUID>` in the existing schema.
Each value holds a SHA-256 payload digest and the frozen committed item response.
The receipt and edit commit together. Retrying returns that response without
changing a newer item revision; reusing the UUID with a different payload is a
409. Existing backup/export/restore include the metadata, so no schema migration
or live data operation is needed to adopt the code. Existing restore reconciliation
requirements still apply. The client checks `edit-receipts-v1` capability before
sending an edit, and keeps edits queued against older servers.

## Synthetic verification

Debug builds accept `--demo` as a launch argument. It uses a separate
`Inbox/demo-state.json`, seeds a synthetic item, and disables networking and
WatchConnectivity. This is suitable for UI exploration without a configured Mac.
Release builds ignore the flag. Tests never read the personal inbox or Messages.

`--review-demo` uses its own `Inbox/review-demo-state.json` with twelve synthetic
inbox items and the same disabled networking. Add `--reset-review-demo` to reset
only that fixture. Review UI tests exercise the finite queue and queued-save
behavior; Core tests exercise actual outbox persistence and confirmed receipts.
Add `--review-demo-links` when seeding that fixture to include two synthetic saved
links on its first item for visual checks.

From the repository root:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test \
  --package-path apps/Inbox --scratch-path /tmp/inbox-core-tests

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/Inbox/Inbox.xcodeproj -scheme Inbox \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/inbox-build CODE_SIGNING_ALLOWED=NO build

# Replace the destination with an available iPhone simulator.
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/Inbox/Inbox.xcodeproj -scheme Inbox \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath /tmp/inbox-ui-tests CODE_SIGNING_ALLOWED=NO test

python3 -B _scripts/test-imessage-todo-inbox.py
# Use the explicitly installed, locked web test runtime:
/path/to/inbox-app-venv/bin/python -B _scripts/test-imessage-todo-app.py
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
```

Core Swift Testing covers queue restart, duplicates, receipt loss, failed writes,
corrupt storage, revisions, rejection tombstones, two-device delivery ordering,
origin validation, CSRF headers, and incompatible servers. Backend suites use
real temporary SQLite and loopback HTTP. XCTest checks native phone navigation
and capture persistence using demo state. Watch XCTest checks use the
`InboxWatch` scheme. See [phone results](DEVICE-VERIFICATION.md) and
[watch results](WATCH-VERIFICATION.md) for actual simulator evidence, setup,
automation limitations, and remaining checks.

Before everyday use, verify on a signed physical iPhone/watch pair: initial
Tailscale connection, system dictation, watch capture/completion while the phone
is unavailable, phone/Mac restart with queued actions, eventual receipt delivery,
and one item per request UUID. Also verify VoiceOver, large text, reduced motion,
and haptics on device. Simulator builds and fixture transport tests do not prove
private tailnet access or background WatchConnectivity delivery.

Apple explicitly requires paired-device testing for
[`transferUserInfo`](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo(_:));
its simulator support is limited. The relay uses this for durable delivery and
`sendMessage` for reachable foreground delivery, with
[`updateApplicationContext`](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)
for replaceable recent-item snapshots.
