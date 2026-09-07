# Native app device verification

Verified on 2026-09-06 with Xcode 26.6 and an isolated iPhone 17 Pro simulator running iOS 26.5. The simulator UUID is `D3EB065E-7489-4E8D-B0D9-C372804F991E` (name: `Inbox Verification iPhone`).

All phone UI runs launch the Debug app with `--demo`, which uses `Inbox/demo-state.json`, a synthetic item, and disabled networking/WatchConnectivity. No live inbox, credentials, or Tailscale configuration was used.

## Phone evidence

The initial XCTest run passed two UI tests with zero failures in **49.370 seconds**. The Xcode test phase, including simulator launch, took **87.789 seconds**.

- Browse the seeded item, open its details, inspect notes, open the editor with its existing title, cancel, and return to the inbox.
- Search for a matching title and then a nonexistent title.
- Open capture, verify empty-title Save is disabled, enter a synthetic title, save, and inspect its queued status.
- Terminate and relaunch the app, then verify the same capture remains queued and says “Waiting for confirmation.”

The result bundle is `/private/tmp/inbox-native-ui-tests-final.xcresult`; the command log is `/private/tmp/inbox-native-ui-tests-final.log`. Six screenshots were exported to `/private/tmp/inbox-native-phone-screenshots/`; their descriptive names and test associations are in `manifest.json`. These are local, temporary verification artifacts.

Visual inspection found the initial search empty-state title was obscured by the search field while the keyboard was open. The fix moves search results above the keyboard by hiding the sync/filter/queue sections during a nonempty search. A regression assertion now requires the title to fit above the search field.

The focused browse/detail/edit/search rerun passed with that assertion in **25.167 seconds** (Xcode test phase **119.069 seconds**). The corrected screenshot was visually inspected: the complete empty-state title and description are visible above the search field with the keyboard open, and a matching result is also fully visible. This closes the observed occlusion finding. Normal list, detail, and queued-capture screenshots showed no overlapping or unreadable content at the tested default text size.

Corrected result bundle: `/private/tmp/inbox-native-ui-search-fix.xcresult`. Log: `/private/tmp/inbox-native-ui-search-fix.log`. Four screenshots were exported to `/private/tmp/inbox-native-phone-search-fixed-screenshots/`:

- Empty state: `6B2AF232-43E4-42CD-B9CA-78B67D486D5D.png`.
- Matching search result: `A279C0EF-84AF-4946-879D-AFAA815BBE1D.png`.
- Item details: `6F229069-5F16-494D-B66B-8EC89CCD5F72.png`.
- Inbox with synthetic item and retained queued capture: `D24F7C00-4D43-47A9-992F-D82C61E8C854.png`.

## Repeat the phone tests

From the repository root, select an available iPhone simulator in the destination:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/Inbox/Inbox.xcodeproj -scheme Inbox \
  -destination 'platform=iOS Simulator,id=D3EB065E-7489-4E8D-B0D9-C372804F991E' \
  -derivedDataPath /private/tmp/inbox-native-ui-tests \
  CODE_SIGNING_ALLOWED=NO test
```

The tests append uniquely named synthetic captures to the separate demo queue. Use a fresh dedicated simulator when a clean queue is desired. Sandbox CoreSimulator access was unavailable in this environment; the exact host-capable build/test commands succeeded.

## Evidence limits

These checks prove simulator interaction and local demo queue durability. They do not prove HTTPS authentication, canonical Mac commits, receipt delivery across devices, delayed WatchConnectivity transfers, or background execution. Physical paired iPhone/Watch verification remains necessary for those behaviors, dictation, haptics, signing, and installation. VoiceOver, large accessibility text sizes, and reduced-motion settings were not exercised in this phone run. Complete/archive host acceptance is covered separately by backend/core tests, not by this offline UI run.

Watch simulator results are recorded by the coordinator after its independent run.
