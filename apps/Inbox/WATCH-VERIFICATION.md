# Watch simulator verification

The `InboxWatch` scheme includes `InboxWatchUITests`. The UI test runs the
Debug app with `--demo`, which uses synthetic local data and disables HTTP and
WatchConnectivity. It opens a recent item, queues completion, checks explicit
pending status, and enters text with the system watch keyboard. Screenshots and
accessibility hierarchies are retained as XCTest attachments.

Run on a dedicated watch simulator with a fresh Inbox app container:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild -project apps/Inbox/Inbox.xcodeproj -scheme InboxWatch \
  -destination 'platform=watchOS Simulator,id=YOUR_DEDICATED_WATCH_SIMULATOR_UUID' \
  -derivedDataPath /private/tmp/inbox-watch-ui-tests \
  CODE_SIGNING_ALLOWED=NO test
```

The tests retain their demo queue across runs. Completion taps Mark done when
enabled and verifies the pending state on subsequent runs. The existing-queue
and pending-item tests expect the completion test to have run previously. Run
the complete suite on a dedicated simulator, or seed completion first when
selecting individual tests. Never clear an operator device or the canonical Mac
inbox to prepare a test.

## Observed evidence, 2026-09-06

Device: dedicated Apple Watch Series 11 (46 mm), watchOS 26.5 simulator,
`0503EBBD-14A0-4D88-9D95-5A1694C1740D`, built with Xcode 26.6.

Final suite: **4 tests passed**, 0 failures, 52.3 seconds test runtime
(55.4 seconds test session). Result bundle:
`/private/tmp/inbox-watch-ui-tests/Logs/Test/Test-InboxWatch-2026.09.06_21-34-37--0700.xcresult`.
Exported screenshots and hierarchy attachments:
`/private/tmp/inbox-watch-ui-verified/`, with labels in `manifest.json`.

- Recent-item navigation and Mark done interaction succeeded. The item remained
  active while its completion was pending, and repeat completion was disabled.
- The pending completion survived termination and a simulator shutdown/reboot.
  The same request UUID `272FEBE8-E694-49DF-8A29-BB10779D885E` remained in local
  storage, with no Mac receipt. A subsequent UI test displayed its queued
  `Set status to done` and `Waiting for confirmation` labels.
- The item detail now also explains `Waiting for Mac confirmation` beside the
  disabled completion action. This status is asserted by the UI suite.
- The native keyboard accepted a synthetic draft through its system TextView.
  Done returned that text to the capture form and enabled Save. Empty drafts
  kept Save disabled. Tapping Save dismissed capture and placed the unique
  synthetic title in Queued; the first full capture flow passed in 17.5 seconds.

The initial explicit `XCUIApplication.terminate()` test failed after 60 seconds.
Exported Xcode diagnostics show a SIGTERM death notice for the app immediately
after the termination command, while XCTest continued reporting the stale
`Running Foreground` state. The default suite therefore avoids that explicit
termination call; restart durability was verified separately after reboot.

Inspected screenshots showed readable native controls without overlapping app
content at the default text size. Scrolling content underneath the system
navigation blur is expected. Other text sizes and VoiceOver require further
device checks.

Simulator verification does not prove physical-device dictation, haptics,
WatchConnectivity delivery, signing, or private-network authentication. Those
require the operator's paired iPhone and Watch with the configured owning Mac.
