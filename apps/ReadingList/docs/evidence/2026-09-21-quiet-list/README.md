# Quiet list native validation

Implementation baseline: `3e16e75b` on `master`, with an unrelated pre-existing
Codex configuration edit preserved. One agent owns the Mac UI implementation.
The selected Variant A is rebuilt in SwiftUI; no prototype files are build inputs.

## Implementation

- The Mac split view has a sidebar and one main region. Row expansion and reader
  presentation are independent. The mounted, hidden list retains its scroll
  offset while the full reader is displayed; it is excluded from hit testing,
  keyboard actions, and accessibility during reading.
- Back restores row focus. Projection changes choose the next surviving stable
  identity, falling back to the last remaining item. A changed occurrence closes
  the old reader. Account-generation changes clear transient selection and sheets.
- Inline previews call the existing local `content` command and render saved
  text without WebKit. The existing reader owns explicit downloads, refresh,
  saved HTML, and the separately labeled live X surface.
- Quick Find uses current in-memory items and category assignments across Unread
  Links, Unread Texts, and History. Results expand in the destination list. A
  separate action applies its query to the current filtered list. Cmd-K opens it;
  Escape dismisses it and restores list focus.
- Existing category, creation, notes, title, download, collection, decision, and
  Undo commands are reused. No core, collector, cloud payload, persistence, or
  deployment-target changes are part of this feature.

Apple API references checked for the existing macOS 14 target:
[NavigationSplitView](https://developer.apple.com/documentation/swiftui/navigationsplitview),
[scrollPosition(id:anchor:)](https://developer.apple.com/documentation/swiftui/view/scrollposition(id:anchor:)),
and [FocusState](https://developer.apple.com/documentation/swiftui/focusstate).
Native SDK builds also check availability; no deployment target was raised.

## Reproduction

Build from the repository root:

```sh
bash apps/ReadingList/scripts/build.sh mac
bash apps/ReadingList/scripts/build.sh phone
```

For UI tests, use the host XCTest workflow in
[VALIDATION.md](../../VALIDATION.md#mac-xctest-execution-workflow), with
`-only-testing:LaterMacUITests/LibraryUITests/<case>` for the cases below.
All test libraries are synthetic, disposable, and created by the existing
`launch` helper. Do not substitute a personal library root.

## Execution boundary

The first sandboxed compile could not launch Swift's macro implementation.
Host compilation succeeded. The first host UI run then timed out enabling
UI automation (77 seconds; zero tests executed). Filtered `testmanagerd` logs
confirmed operator authentication was required. After the owner approved the
macOS prompt, XCTest executed normally. No security-setting changes were made.

Direct native inspection also exercised preview/reader/Back, History and text
Quick Find, Restore/Undo, category-name filtering, and category dragging. These
are agent-driven native interactions, not human acceptance or live-provider proof.

The architecture diagram is unchanged: package, provisioning, target, and
validation relationships remain the same. Core/persistence code is unchanged,
so the full core suite is not a gate for this presentation change.

## Results

Mac build passed in 5 seconds; iPhone simulator build passed in 4 seconds.
The later native runs rebuilt the current source and tests. Sixteen distinct Mac
cases passed across focused runs; this is not a claim that the entire suite ran
in one invocation.

| Native Mac case | Test elapsed | Log batch |
| --- | ---: | --- |
| `testCategoryCreateAssignFilterHistoryAndDelete` | 35.867s | `QfTyLh` |
| `testCollectionCommandsShowAnOutcome` | 12.833s | `QIX869` |
| `testCollectionStatusSurvivesHiddenSidebar` | 16.206s | `QIX869` |
| `testCreateItemsAndEditLongformNotes` | 42.723s | `lXLwfV` |
| `testDownloadControlsKeepFixtureReadingDecision` | 25.629s | `CDFyjO` |
| `testDragCategoryAssignmentUndoAndRelaunch` | 37.307s | `QfTyLh` |
| `testEmptyLibrary` | 14.552s | `QIX869` |
| `testHistoryRestore` | 14.643s | `CDFyjO` |
| `testQuietListExpansionReaderReturnAndQuickFind` | 28.878s | `QfTyLh` |
| `testReaderActionsStayAboveCollectionStatus` | 16.062s | `QIX869` |
| `testReaderCachedArticleSurvivesRelaunch` | 31.585s | `QIX869` |
| `testReaderFailedRefreshRetainsBody` | 19.597s | `QIX869` |
| `testReaderUnavailableKeepsDecisionsAvailable` | 18.020s | `QIX869` |
| `testSummaryTitleEditingPreservesSourceAndUnreadDecision` | 24.326s | `lXLwfV` |
| `testUndoAndDismiss` | 10.365s | `CDFyjO` |
| `testUnreadTextSectionsAndIndependentDecisions` | 28.825s | `CDFyjO` |

Log batches are private temporary directories under
`/private/var/folders/qq/h3qyjxx95f3d9sh6x16b8p4r0000gn/T/later-check.<batch>/output.log`.
Build logs: `x9kgpk` (Mac), `2J8tg8` (phone). The main regression batches took
335s (`QIX869`), 246s (`CDFyjO`), and 186s (`QfTyLh`). Those batches exposed
outdated Mac test interactions, so they contain failures as well as the passes
listed above. Corrections use mouse `click`/drag, the actual disclosure target,
and sheet-scoped confirmation controls. The final authoring batch `lXLwfV`
passed both selected cases with zero failures in 83s. Selectable SwiftUI text
retained the original AX value on its outer element; the native text child
provided the current rendered value. Assertions now inspect that child.

Apple's [mouse drag API](https://developer.apple.com/documentation/xcuiautomation/xcuielement/click(forduration:thendragto:withvelocity:thenholdforduration:))
was checked against the installed SDK. Touch `press` did not perform Mac drag
assignment; mouse `click(forDuration:thenDragTo:)` did and the existing
assignment/Undo/relaunch journey passed.

The affected iPhone flow also passed: `testUnreadTextSectionsAndIndependentDecisions`,
one test with zero failures, 41.058s test / 88s total (`mIqzXp`). It rebuilt the
shared root and exercised the existing phone destinations, text reading, and
independent explicit decisions. Command scope:

```sh
source apps/ReadingList/scripts/check-log.sh
later_check 'Later iPhone unchanged text navigation regression' \
  env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project apps/ReadingList/ReadingList.xcodeproj \
  -scheme LaterPhone -configuration Debug \
  -destination 'platform=iOS Simulator,id=556A7BBF-73AE-4145-ADA9-564FE6439801' \
  -derivedDataPath /tmp/reading-phone-build CODE_SIGNING_ALLOWED=NO \
  -parallel-testing-enabled NO \
  -only-testing:LaterPhoneUITests/LibraryUITests/testUnreadTextSectionsAndIndependentDecisions test
```

`git diff --check` and evidence-link checks passed. No production source changed
after the final Mac interaction batch began; subsequent changes corrected test
selectors/assertions and recorded evidence.

### Native images inspected

- [Dark expanded text](dark-text-preview.png): local-only scope, compact preview,
  explicit reading and decision actions, sidebar and footer.
- [Dark compact edited title](dark-compact-edited-title.png): current heading
  immediately after saving, in the final passing authoring run.
- [Dark full reader](dark-reader.png): sidebar retained, explicit unavailable
  content state, fixed Back and decision controls.
- [Light compact list](light-compact-list.png): 720 × 512-point window, long title,
  expanded actions and status remain reachable.
- [Light compact reader](light-compact-reader.png): independently scrolling body,
  source Details, Back, decisions, and footer remain visible.

The dark list and full-reader images come from
`Test-LaterMac-2026.09.21_16-56-19--0700.xcresult`; the light images come from
`Test-LaterMac-2026.09.21_17-03-07--0700.xcresult`, both under
`/tmp/reading-build/Logs/Test/`. The light run's authoring assertions initially
failed on the stale outer AX values described above; these images are visual
evidence, not a claim that that run passed. System appearance was restored to
the original dark setting after light inspection. Final passing authoring bundle:
`Test-LaterMac-2026.09.21_17-06-33--0700.xcresult`.

### Remaining acceptance boundaries

Keyboard expansion/collapse, Cmd-K, Return, Escape, focus restoration, query and
category retention, stable scroll position, named controls, and accessibility
expansion values are exercised by XCTest. Spoken VoiceOver output and the full
Mac enlarged-text, Reduce Motion, Reduce Transparency, and increased-contrast
settings matrix have not been manually accepted. The new list uses immediate
transitions and native adaptive surfaces; increased contrast strengthens the
expanded outline. Source support is not rendered proof for every setting.

Live Messages, CloudKit, title-provider requests, live X availability, and
physical iPhone behavior were not exercised. Existing reader/X and domain
implementations remain unchanged. No personal library was used, no installed
app was replaced, and no commit, push, or deployment was performed.
