# Mac category drag and drop

A saved link can be dragged from the library list to a parent or nested category.
Assignment adds that category using the same service command as the reader's
category controls. Existing categories and reading decisions stay intact.
Local texts remain outside category assignment.

The drag uses a private, declared data type containing a library-session ID,
account generation, and item identity. Hover validation uses
`DropInfo.hasItemsConforming(to:)`. Apple permits
`DropInfo.itemProviders(for:)` only within `performDrop`; loading starts
synchronously there and completes on the main actor.

A drop publishes the persisted service snapshot. A failed write leaves the
previous displayed assignment intact and reports an error through the existing
status area. The existing undo bar restores the changed category register;
other assignments and read/unread state remain untouched. Duplicate assignment
does not create a mutation or replace the preceding undo action.

Parent category buttons use native spring loading to expand during a drag.
Their drag-time action only expands; it never selects a filter or assigns.
The destination treatment uses both a background and outline, with a stronger
outline for Increase Contrast. Feedback has no custom motion. Reader category
controls remain available to keyboard and VoiceOver users.

## Verification

- Core suite: 110 tests passed on 2026-09-21, including nested assignment and
  its inverse across store reopen for both read and unread items.
- Mac and iPhone builds passed during implementation.
- Desktop interactions passed on the isolated synthetic library: ordinary click
  selection, nested assignment from Uncategorized, immediate removal from that
  filter, Undo restoring the item, adding Parent while Child stayed selected,
  Undo preserving the previous Child assignment, and assigning a read History
  item without changing its read state. A final-build relaunch preserved both
  the unread and read items under Child in their respective library tabs.
- An All items drop produced no assignment or undo. Repeated-drop attempts
  produced no extra stored events, though not every desktop-tool drag reached
  the drop callback.
- The focused macOS UI regression test compiled, but the test runner failed
  before executing it: “Timed out while enabling automation mode.”
- An early demo failed a human drag check. The fix replaced premature provider
  lookup in hover validation with the documented conformance check; subsequent
  native drops reached persistence and the undo UI.
- Sustained-hover spring expansion, edge scrolling, Escape during a held drag,
  crossing several targets, and VoiceOver/contrast settings remain manual checks.
  The desktop tool exposes only a complete start-to-end drag, and XCTest could
  not initialize automation.

Before acceptance, check the final build with an isolated demo library:

1. Click several items, then drag an unread item to a nested category.
2. Hover across several destinations and a collapsed parent. Expansion must
   reveal children without changing the active filter or assignments.
3. Scroll at the sidebar edges while dragging.
4. Cancel with Escape and release over All items or empty space. Neither
   operation should alter assignments, reading state, or undo history.
5. Drop from Uncategorized. The item should disappear immediately and show
   destination feedback; Undo Category Assignment should restore it.
6. Drop while a category filter is active. Existing categories remain assigned.
7. Repeat a drop to the same category; it should be a no-op.
8. Relaunch, filter by the destination, and confirm persistence and reading state.
9. Repeat with a read item from History. Check keyboard and VoiceOver category
   controls, Increase Contrast, and Reduce Motion.

Sources: [SwiftUI drag preview](https://developer.apple.com/documentation/swiftui/view/ondrag(_:preview:)),
[drop provider lifetime](https://developer.apple.com/documentation/swiftui/dropinfo/itemproviders(for:)-93409),
[spring loading](https://developer.apple.com/documentation/swiftui/environmentvalues/springloadingbehavior),
[custom data types](https://developer.apple.com/documentation/uniformtypeidentifiers/defining-file-and-data-types-for-your-app).
The app retains its macOS 14 deployment target.
