# Library A native implementation evidence

Captured on 2026-09-19 PDT from the iPhone 18 Pro simulator running iOS 27, with `--ui-testing --demo` and a fresh `/tmp/lrqa-*` root. The app read no personal Messages data and used no iCloud account.

- [Reader](iphone-reader.png): title and source lead into the saved article; duplicate leading fixture heading is omitted, and the two decisions stay below the reading surface.
- [Undo with search](iphone-undo-search.png): Undo remains in reserved space above the list while the search field and keyboard are active.
- [Largest accessibility text](iphone-reader-large-text.png): Close remains in the sheet toolbar and the two decision buttons remain reachable after scrolling.

Focused iPhone UI runs verified direct Links/Texts/History navigation, Read/Dismiss/Undo/Restore, search while Undo was visible, reader refresh, Close after scrolling, category creation/assignment/filter/history/deletion, manual item and long-form notes editing, and empty/search states. The category and notes tests initially exposed inherited accessibility identifiers on disclosure containers; those were removed and the flows passed on rerun. The long-article notes test now scrolls to its action before tapping it.

Mac and iPhone Debug builds and the core Swift tests passed. A focused Mac UI run could not start because the local test runner timed out enabling automation mode; an isolated synthetic Mac launch exposed the three-column hierarchy, scoped search, reader controls, and collection footer. These checks do not establish physical-device behavior, VoiceOver navigation, live X loading, personal collection, or CloudKit sync.
