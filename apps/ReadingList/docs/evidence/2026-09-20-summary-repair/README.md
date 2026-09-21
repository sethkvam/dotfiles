# Public X reader repair — September 20, 2026

Native Mac verification used the locally built app at
`/tmp/reading-build/Build/Products/Debug/LaterMac.app`, launched with
`--demo --public-reader-demo --root /tmp/later-summary-repair-ui-2D761E72`.
The root contains only the repository's explicitly authorized public example URLs.
The installed app, personal library, credentials, and private iCloud data were not
used or changed. No OpenAI API request was made during these UI checks.

The corrected Mac build passed in **5.50 seconds**. Native checks began about
16:25 PDT and completed in approximately **two minutes**, excluding build work.

## Verified native interactions

1. The first approved X example (`anshuc/status/2096008086901113339?s=42`)
   displayed the official live post while its saved-copy state was absent.
2. Clicking **Download now** saved an **824-byte** reading copy. The reader
   showed the source heading and a distinct **Downloaded copy** section with
   retrieved text. The live X section remained below it.
3. **Reload live post** recreated and successfully reloaded the official embed.
   The accessibility tree showed the new embed session and the same expected
   post ID. The downloaded text remained available.
4. All **four links remained unread** and **Mark read** remained available after
   downloading, viewing, and reloading.
5. Selecting the second approved X example
   (`joedevon/status/2095996826596024745?s=42`) replaced the live embed with that
   post and removed the first item's saved body. No stale first-post content was
   observed after the selection change.

Public-only evidence:

- `mac-live-x-after-reload.png` and `mac-live-x-after-reload-ax.txt`
- `mac-saved-and-live-x.png`
- `mac-live-x-second-post.png` and `mac-live-x-second-post-ax.txt`

The downloaded text is a short extracted public excerpt; the live post renders
X's separate interactive presentation. This is actual network-backed X embed
evidence, not proof of every post type, offline behavior, or summary generation.

## Layout correction and retry settings

The first check found about 380 pixels of blank space between the short saved
excerpt and the live post (`mac-saved-and-live-x.png`). After the article height
measurement and tweet minimum height were corrected, the Mac rebuild passed in
**8.64 seconds**. A focused native recheck showed the saved excerpt and live embed
together in the initial viewport without that gap. See
`mac-saved-and-live-x-height-fixed.png` and its matching accessibility capture.

Settings now shows **Retry failed titles** with an explanation that earlier
uncertain charges retain their reservations. In the isolated no-key demo, the
button is disabled and the status asks for API-key setup. See
`mac-retry-settings-no-key.png` and its matching accessibility capture. No API key
was entered and no provider-error response was synthesized during this check.

## iPhone live-provider check

An opt-in XCTest UI check, `testPublicXDownloadedCopyAndLiveEmbed`, was added to
`UITests/LibraryUITests.swift`. Ordinary runs skip it. To run against the same
approved public fixture, first `build-for-testing` the LaterPhone scheme for a
disposable simulator. Copy the generated `.xctestrun` beside the original and set
`LaterPhoneUITests.EnvironmentVariables.LATER_PUBLIC_READER_UI` to `1` in that
temporary copy. Run only this test with `test-without-building`; do not enable it
in routine offline validation.

This run used the separate iPhone 17 / iOS 27 simulator
`556A7BBF-73AE-4145-ADA9-564FE6439801`, and each test launched with a fresh
`--demo --public-reader-demo --root /tmp/lrqa-<UUID>` store. The test asserts a
downloaded-copy marker, distinct saved/live web views, a rendered official X
link before and after reload, retained saved content, and four unread items
after closing the reader. Screenshots are inspected separately for actual text
and card rendering.

The initial build-for-testing completed in **6.91 seconds** (build-log elapsed
time). The first live check passed in **42.449 seconds**, with a **78.280-second**
test session including simulator startup. A follow-up test-only scroll captures
the full reloaded card. That final run passed **one test with zero failures in
32.228 seconds**, with **59.864 seconds** of test-session elapsed time. The saved
excerpt and full reloaded live card were visually inspected; no overlap or
cropped card controls were observed. The simulator was shut down afterward.

Final evidence:

- `reader-x-saved-and-live-iphone.png`
- `reader-x-live-reloaded-iphone.png`
- `/tmp/later-public-x-phone-ui-final.xcresult`
- `/tmp/later-public-x-phone-ui-final.log`

Exact final invocation (after the temporary opt-in described above):

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -xctestrun /tmp/reading-phone-build/Build/Products/LaterPhone-public-x-ui.xctestrun \
  -destination 'platform=iOS Simulator,id=556A7BBF-73AE-4145-ADA9-564FE6439801' \
  -resultBundlePath /tmp/later-public-x-phone-ui-final.xcresult \
  -only-testing:LaterPhoneUITests/LibraryUITests/testPublicXDownloadedCopyAndLiveEmbed \
  test-without-building
```

## Remaining checks

Account-switch, offline failure, provider-error settings, and physical-device
checks remain separate. The opt-in live-provider XCTest requires network access
and should not be treated as a deterministic release gate. The earlier
summary-title simulator evidence is separate.
