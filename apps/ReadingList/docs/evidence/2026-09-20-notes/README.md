# Synthetic native manual-item and notes validation

Captured 2026-09-20 UTC (2026-09-19 PDT) using Xcode 27 and the iPhone 18 Pro
simulator on iOS 27. Tests launch with `--demo --ui-testing` and fresh
`/tmp/lrqa-<UUID>` roots. All URLs, text, and notes are synthetic. No personal
Messages, real CloudKit account, existing library, or physical device was used.

## Results

The first run passed both focused tests with zero failures. No test or production
code changes were needed for this run.

- `testCreateItemsAndEditLongformNotes`: **56.5s**. Blank link disables Create;
  a manually entered link and two-paragraph notes are saved; the notes editor
  saves an inserted note; editing notes leaves the link unread. Creating text
  containing two paragraphs yields exactly one item, with its notes displayed.
  Cancel in that item's notes editor discards the unsaved draft.
- `testUnreadTextSectionsAndIndependentDecisions`: **49.1s**. Direct navigation
  to the separate text list, original imported line order, viewing without
  marking read, independent read/dismiss, Undo, History, Restore, and search all
  passed after adding the notes UI.

Total test execution: **105.6s**. Runner startup plus tests: **143.6s**.
Incremental build: approximately **8s**; whole command approximately **2m 32s**.
Temporary result bundle: `/tmp/reading-notes-phone-ui.xcresult`.
Temporary complete log: `/tmp/reading-notes-phone-ui.log`.

After this UI run, the editing sheets were changed to pin their opening account
generation, and core creation gained request-kind reuse rejection and preservation
of existing notes when creating an already-known URL. The final iPhone simulator
build compiled those changes successfully in **8s**, with log
`/tmp/reading-notes-phone-final-build.log`. The UI tests and screenshots above
precede those guards; the final compile is separate evidence, not a repeated UI run.

## Visual evidence

All four captures were inspected at full size. Native form fields, keyboard,
Create/Save/Cancel controls, notes preview, and explicit reading controls were
readable. No new overlap, clipping, or unreachable control was observed.

- [Create link with paragraph notes](iphone-create-link-notes.png)
- [Edit saved notes with keyboard](iphone-notes-editor.png)
- [Create a single text with two paragraphs and notes](iphone-create-text-notes.png)
- [Manual text detail and saved notes](iphone-manual-text-detail.png)

The notes-edit test taps into the editor without choosing its end. The captured
edit therefore inserts at the beginning, as shown, and the assertion verifies
the inserted content persists. This is evidence of editing and saving, not an
append-at-end operation. The test uses short paragraph samples; very large notes,
accessibility text sizes, and physical keyboard behavior were not tested here.
The existing iOS 27 Undo overlay is dismissed before searching, as documented
in the separate [text validation](../2026-09-20-texts/README.md).

## Reproduce

From the repository root, using an installed simulator identifier:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/ReadingList/ReadingList.xcodeproj -scheme LaterPhone \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=EC98CF8E-CDC4-49BA-B762-DBC1F84171AA' \
  -derivedDataPath /tmp/reading-texts-phone \
  -only-testing:LaterPhoneUITests/LibraryUITests/testCreateItemsAndEditLongformNotes \
  -only-testing:LaterPhoneUITests/LibraryUITests/testUnreadTextSectionsAndIndependentDecisions \
  CODE_SIGNING_ALLOWED=NO test
```

This run proves local simulator behavior. Mac visual verification, persistence
and protocol tests, owner-run Messages checks, and provisioned CloudKit checks
are separate evidence. Notes and manually created phone texts in this run did
not leave their disposable local demo store.


## Mac validation and installation

An isolated `--demo --root /tmp/later-notes-ui-<random>` instance was driven via
native Accessibility. A synthetic URL and paragraph notes were entered and
created through the form. Editing Notes saved three paragraphs and emoji.
Creating a two-paragraph text with notes produced exactly one unread item;
service reads verified the exact synthetic values. No real library was used for
these actions. Captures were inspected:

- [Create link](mac-create-link.png): final URL label, notes editor, native Create/Cancel controls.
- [Edit notes](mac-notes-editor.png): three paragraphs and emoji with explicit Save/Cancel.
- [Create text](mac-create-text.png): separate long-form text and notes fields.
- [Manual text detail](mac-manual-text-detail.png): one text item with its saved notes.

The URL field label was clarified to “URL” after the original iPhone run. Both
platforms compiled that final label; the final Mac link-form capture reflects it.
Other Mac interaction captures precede the account-generation state guard;
that guard was compiled for both platforms separately.

The final Mac build was installed and reopened in **1.42s**, retaining the prior
app under `~/Library/Application Support/LaterBackups/20260919-210628-notes`.
An aggregate-only comparison verified every pre-existing item/occurrence decision
was preserved: 266 unread links, one dismissed link and 113 unread texts.
No production item bodies, URLs or notes were printed or copied into fixtures.
The existing Messages permission requirement is independent of local creation
and notes; actual CloudKit/account switching and physical-device checks remain
owner-run. No text or notes sync was enabled, and nothing was committed or pushed.
