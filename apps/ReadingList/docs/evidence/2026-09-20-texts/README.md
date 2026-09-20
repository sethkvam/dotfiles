# Synthetic native text validation

Captured 2026-09-20 UTC (2026-09-19 PDT), using Xcode 27 and an iPhone 18 Pro
simulator running iOS 27. All content is the explicit built-in synthetic demo;
each test launches with `--demo --ui-testing --root /tmp/lrqa-<UUID>`.
No personal Messages, existing library, real CloudKit account, or physical device
was accessed by these tests. The phone text rows are local demo data; they do not
demonstrate text-content synchronization.

## Passing iPhone run

After separating Unread Links and Unread Texts into directly selectable views,
two focused XCUI tests passed, with zero failures, in **67.9 seconds**:

- `testEmptyLibrary` (18.7s): switch from empty Unread Links to empty Unread Texts.
- `testUnreadTextSectionsAndIndependentDecisions` (49.2s): texts are absent from
  Unread Links; choosing Unread Texts displays both synthetic lines, which
  retain source order; opening and closing leaves the text unread; explicit read
  removes only that item; Undo returns it; Dismiss places only that item in
  History; Restore returns it to Unread Texts; body search finds the restored item and
  excludes its sibling. Existing demo links remain visible separately.

The test phase including simulator startup took 99.0s. Result bundle and full log
are temporary: `/tmp/reading-texts-phone-nav-final.xcresult` and
`/tmp/reading-texts-phone-nav-final.log`.

The first navigation run passed the empty-state test, but one populated-list
picker tap left its menu open. The helper now waits for the option to be hittable,
captures the open menu, and allows one retry only if the same menu remains open.
Every selection in the passing run succeeded on its first tap; the retry branch
was unused. No production code was changed to obtain this result.

Run from the repository root (choose an installed simulator if this UUID differs):

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/ReadingList/ReadingList.xcodeproj -scheme LaterPhone \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=EC98CF8E-CDC4-49BA-B762-DBC1F84171AA' \
  -derivedDataPath /tmp/reading-texts-phone \
  -only-testing:LaterPhoneUITests/LibraryUITests/testUnreadTextSectionsAndIndependentDecisions \
  -only-testing:LaterPhoneUITests/LibraryUITests/testEmptyLibrary \
  CODE_SIGNING_ALLOWED=NO test
```

## Visually inspected screenshots

Each image was exported from the passing XCUI result and inspected at full size:

- [Navigation menu](iphone-navigation-menu.png): direct Unread Links, Unread Texts, and History choices.
- [Unread Links](iphone-unread-links.png): original link rows in their own selected view.
- [Unread Texts](iphone-unread-texts.png): directly selected text list, original order, preserved emoji.
- [Text detail](iphone-detail.png): readable body and explicit Mark read / Dismiss controls.
- [History](iphone-history.png): dismissed text alongside the pre-existing read link.
- [Search](iphone-search.png): matching text body within Unread Texts.
- [Empty links](iphone-empty-links.png) and [empty texts](iphone-empty-texts.png): independently selected empty-state views.

No text-specific layout defects were observed. The existing floating Undo bar
overlaps the iOS 27 bottom search control while visible, as shown in the History
capture. The earlier combined-section run reached every decision assertion but
could not focus search through that overlay. The passing test closes Undo using its existing
dismiss button before searching. This does not alter the item's restored state.

## Mac runner boundary

The initial Mac build succeeded. Its XCUI runner failed before any test started:
`Timed out while enabling automation mode` (73.6s test-run attempt). Dedicated
DeviceInteraction tools were unavailable; CUA app selection also failed to
return and was aborted. These are automation-environment limits, not passing
Mac UI evidence. Direct Mac visual evidence, when added by the coordinating
agent, is documented separately from this failed XCUI run.

Owner-run Messages selection/backfill, provisioned private CloudKit link sync,
and physical-device checks remain outside this synthetic native run.

## Mac visual and navigation check

The final Mac build succeeded. A separate LaunchServices instance used only
`--demo --root /tmp/later-navigation-ui-6_8jhhli`. Targeted window captures
(not whole-desktop screenshots) were inspected:

- `mac-unread-sections.png`: both sidebar destinations and unread counts are
  visible, with the selected Links list and existing link reader.
- `mac-text-detail.png`: directly selected Texts list in source-line order,
  native selectable text, date, local-only explanation, and explicit Mark read /
  Dismiss controls. No browser or refresh action appears.

Direct Accessibility access became available in this run. Selecting the native outline rows for
Unread Texts / Unread Links changed the
selected list and detail correctly. The first Label/tag sidebar implementation
failed this check; native NavigationLink rows fixed it. This is direct native
navigation and rendered evidence, separate from the unavailable Mac XCUI runner.
Both synthetic text items remained unread after viewing. The real Mac client
also recovered a stale demo collector socket in 1.4 seconds.
