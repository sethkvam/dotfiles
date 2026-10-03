# 02: Implement Later’s reading desk on Mac

Category: enhancement
Status: ready-for-agent
State: open
Owner: sethkvam/later
Blocked by: None recorded; confirm during triage.
Legacy ID: GH#24

**What to build:** Implement Later’s reading desk on Mac.

## Imported scope and acceptance criteria

Implementation belongs to `sethkvam/later`; this import preserves a handoff and does not authorize editing Later through the dotfiles checkout.

## Problem Statement

Later's Mac reading list still feels visually dense and mechanically disconnected compared with Things. Small, similarly weighted text, repeated controls, and a persistent diagnostics footer compete with the saved material. Reading replaces the list, so browsing several items requires repeatedly entering and leaving the reader.

The owner selected **B — The reading desk** from the current interactive prototype and accepted five refinements: a remembered resizable divider, quieter reader typography and decisions, distinct selection and keyboard focus, a stable reader toolbar with completion at the article's end, and compact discoverable status.

## Solution

Make the Mac library a stable sidebar, item list, and adjacent reader. Selecting an item shows it immediately in the reader while preserving the list's position. Each pane scrolls independently. Keep Later's Unread Links, Unread Texts, History, and Categories vocabulary.

Give titles and readable content clear visual priority. Keep organization and reading decisions readily available through a stable reader toolbar, with Mark read also at the end of readable content. Place collection and download details behind one compact status control that remains available when the sidebar is hidden.

Retain the same reading, privacy, category, download, and recovery semantics. Selection, viewing, fetching, editing, and searching never constitute a reading decision.

## User Stories

1. As the owner, I want the list beside the reader, so that I can browse without repeatedly returning to another screen.
2. As the owner, I want a stable sidebar, so that Unread Links, Unread Texts, History, and Categories remain familiar destinations.
3. As the owner, I want single-click selection to display an item, so that reading does not require an extra preview step.
4. As the owner, I want selecting an item to leave it unread, so that only my explicit decision completes it.
5. As the owner, I want a clear selected row, so that I can locate the article currently displayed.
6. As a keyboard user, I want focus distinguished from selection, so that I know where the next keystroke will act.
7. As a keyboard user, I want Up and Down to select adjacent visible items while the list has focus, so that browsing feels immediate.
8. As a keyboard user, I want keys in article text and editors to retain their normal meaning, so that navigation does not interrupt reading or writing.
9. As the owner, I want independent list and reader scrolling, so that reading does not move the list.
10. As the owner, I want an article's position restored when I revisit it, so that I can continue where I stopped.
11. As the owner, I want list position retained across temporary dialogs and pane changes, so that I keep my bearings.
12. As the owner, I want to resize the list and reader, so that I can balance long titles against comfortable line lengths.
13. As the owner, I want my preferred divider position remembered, so that reopening Later preserves my layout.
14. As the owner, I want the layout to remain usable in a small window, so that reading and actions never become clipped.
15. As the owner, I want larger, restrained list titles, so that I can scan a populated library comfortably.
16. As the owner, I want long titles to wrap predictably and remain fully available in the reader, so that meaningful text is not lost.
17. As the owner, I want source metadata subordinate to titles, so that repeated domains do not dominate the list.
18. As the owner, I want the reader to use the same summary title or owner-edited title as the list, so that the selected item remains recognizable.
19. As the owner, I want the publisher title and source attribution retained in Details, so that summarization does not erase provenance.
20. As the owner, I want a quieter reader heading, so that article content receives appropriate emphasis.
21. As the owner, I want a stable reader toolbar, so that categories, notes, and further actions stay in predictable places.
22. As the owner, I want Mark read near the end of readable content, so that completion is available where I finish reading.
23. As the owner, I want Dismiss and Restore to remain distinct from Mark read, so that History reflects my actual decisions.
24. As the owner, I want Undo after a decision, so that I can recover from a slip without searching for the item.
25. As the owner, I want a predictable next selection after a decision removes an item, so that I can continue browsing.
26. As the owner, I want incoming links to preserve my current selection and scroll position, so that background collection does not interrupt me.
27. As the owner, I want a newly received occurrence protected from a decision about an earlier occurrence, so that unseen material stays unread.
28. As the owner, I want Quick Find to reveal the result in both panes, so that search takes me directly to the right item.
29. As the owner, I want cancelling Quick Find to restore focus and context, so that exploration does not disturb my place.
30. As the owner, I want category filtering and nested categories preserved, so that the redesign retains my organization.
31. As the owner, I want category drag and drop to preserve reliable clicks and undo, so that organizing does not accidentally open or complete items.
32. As the owner, I want new links, local text, title editing, and notes to remain accessible, so that the layout does not remove existing capabilities.
33. As the owner, I want text and notes to keep their local privacy boundary, so that interface changes do not authorize new synchronization.
34. As the owner, I want saved content to appear without unnecessary retrieval, so that offline reading remains dependable.
35. As the owner, I want unavailable and partial saves clearly described, so that I can distinguish content from retrieval failures.
36. As the owner, I want Retry, Download now, and Open original available when appropriate, so that a failed save does not trap me.
37. As the owner, I want failed refreshes to retain the previous saved copy, so that retrying does not remove readable content.
38. As the owner, I want live X content separately labeled, so that I know what depends on a network connection.
39. As the owner, I want a compact status control, so that operational details remain available without occupying the reading surface.
40. As the owner, I want status problems communicated with a label as well as color, so that failures remain understandable and accessible.
41. As the owner, I want collection and download controls available with the sidebar hidden, so that window layout cannot hide recovery actions.
42. As the owner, I want honest empty, loading, and no-selection states, so that every pane explains what is happening.
43. As the owner, I want immediate feedback and restrained motion, so that repeated browsing feels direct.
44. As a user of accessibility settings, I want readable light and dark appearances and support for increased contrast and reduced motion, so that the interface suits my needs.
45. As a VoiceOver user, I want named panes, selection, controls, and status, so that the reading workflow is navigable without visual interpretation.
46. As the owner, I want account changes to clear old content and transient context, so that one account's material cannot appear in another.
47. As an iPhone user, I want existing phone navigation and reading behavior preserved, so that a Mac redesign does not regress the phone experience.

## Implementation Decisions

- **Selected direction:** implement B — The reading desk on Mac. This supersedes the earlier A quiet-list presentation for the Mac browsing surface. Keep the domain contracts and existing capabilities. Do not port the browser prototype into the native app.
- **Ownership and seams:** keep the coupled Mac layout, selection, reader presentation, focus, and scroll work under one implementation owner. Reuse LibraryRootView, the existing Mac list presentation, LibraryModel, ReaderContentPane, TextContentPane, category views, Quick Find, and operational-status views. Add only narrowly scoped presentation helpers where needed; no new navigation framework, service layer, or generic state machine.
- **Native split layout:** prefer the existing SwiftUI navigation boundary and supported native split-view APIs. Use a three-column NavigationSplitView if it satisfies the layout and restoration requirements on the project's supported deployment target. A small AppKit split-view adapter is acceptable only if native width persistence cannot be implemented reliably through the existing seam. Verify SDK-compatible official documentation before choosing APIs. No OS-target upgrade is required.
- **Initial dimensions:** use approximately 220 points for the sidebar, 300–340 for the list, and the remaining width for the reader. These are starting measurements, not pixel-lock acceptance criteria. Preserve usable minimum widths and allow the owner to drag the list/reader divider. Persist the preferred width in local UI preferences; clamp its applied width to the available window without overwriting the preference merely because a window becomes small.
- **Compact windows:** when three useful columns do not fit, collapse the sidebar first. If list and reader still cannot coexist, show list or reader with an explicit Back to list action. Widening restores the split layout, selected identity, list position, and current reader position. Include a roughly 720-by-500-point window in native review. Never hide the only reader or leave actions offscreen.
- **Selection behavior:** one click on a row selects it and shows its reader. The Mac split layout has no intermediate inline expansion and requires no Read article click. On a fresh nonempty destination, show the first visible item when no remembered selection exists. Empty destinations show an intentional empty reader. Selection itself never changes read state.
- **Keyboard and focus:** while the list has focus, Up/Down changes selection and the reader immediately; Return transfers focus into the reader. Provide an accessible return-to-list focus action without clearing the selection. Preserve standard scrolling, text selection, typing, Tab navigation, and menu behavior in their own regions. Opening and dismissing dialogs returns focus to the initiating control or a surviving equivalent.
- **Selection appearance:** selected rows retain a clear background when focus is in the reader. Keyboard focus has a separate visible treatment. Use native semantic colors and accessibility state; color alone must not convey selection or an error.
- **Stable identity and scroll:** use item IDs and reading occurrence identity, not row indices, for selection, commands, and restoration. Retain list anchors per destination/filter and reader positions per item and occurrence for the current window session. Returning to the same item restores its position; a different item starts at its own saved position or the top. Saving this browsing history across launches is not required. Divider preferences persist separately.
- **Incoming changes and decisions:** new items may appear in the list without stealing selection or moving the visible anchor. When an explicit reading decision removes the selected item, choose the next surviving item in the previous visible order, otherwise the preceding survivor, otherwise the empty state. Undo restores the prior item and decision according to the existing occurrence-safe contract. If a newer occurrence arrives for the displayed item, never silently retarget a pending decision to it; invalidate the stale decision context and expose that the item changed before another decision is accepted.
- **Async content:** a late reply for an old selection must never replace the new reader. Reuse the existing account-generation and content-request protections. Do not tear down and refetch unchanged saved content on focus, resizing, toolbar updates, or status changes.
- **Typography and density:** use the system font with regular-weight list titles around 14–15 points, a modest weight change for the selected title, and secondary source text around 11–12 points. Allow two title lines in the list and the full title in the reader. Keep headings, rows, and section labels on a consistent alignment. Start the reader heading around 26–28 points and body around 17–18 points with comfortable leading and approximately 55–75 characters per line where space allows. Adapt to supported text sizing and window width. These values guide native review; they are not screenshot-test constants.
- **Reader content and actions:** keep source/summary ownership, title editing, Details, saved content, local text, notes, refresh, removal, and Open original through their existing commands. Put organization controls and further actions in a stable reader toolbar. Use a quieter Mark read control there and repeat Mark read at the end of the saved article/text body, before any separately labeled live embed. Both invoke the same occurrence-bound command. History uses the existing Restore action. Keep recovery and reading decisions available when content is unavailable; prevent duplicate in-flight decisions.
- **Sidebar and categories:** retain Unread Links, Unread Texts, History, All items, Uncategorized, nested category filtering, multiple assignments, creation/management, and existing drag/drop rules. Hovering or cancelling a drag makes no assignment, and dragging must not accidentally select or mark an item read. Do not add category assignment to text items.
- **Search and creation:** keep Command-K Quick Find and existing creation/editing commands reachable. Choosing a result navigates to the correct destination, reveals its row, and displays its reader; cancelling restores context. Retain existing create-item flows. A broader unified tabbed composer or creation-latency overhaul is a separate task.
- **Status:** replace the multi-line always-visible diagnostics footer with one compact status button in a stable window-level location. Healthy state is quiet; work in progress and actionable failures have short truthful labels and accessible descriptions. The attention dot supplements the label. Clicking exposes the existing collection/download details and commands, including setup, last-check outcome, unresolved work, progress, cancellation/retry, and storage/removal where currently available. Keep the control reachable with the sidebar hidden. Do not hide mutation-blocking failures only inside the status popover.
- **Content contracts:** preserve the accepted ADRs for exact-URL links, single-writer ownership, occurrence-bound decisions, private link sync, local text and notes, category identity, and public-content summary titles. Ordinary saved article viewing remains local. Missing/removed copies require the established explicit download behavior. Preserve the ADR-0009 amendment allowing a separately labeled live X embed alongside saved content. No new website requests arise merely from resizing or refocusing the existing reader.
- **Motion and performance:** selection and keyboard navigation have no decorative animation or artificial delay. Respond to pointer-down immediately. Keep occasional popovers short and interruptible; respect reduced motion and reduced transparency. Use lazy/native list behavior for large libraries and avoid loading every reader as part of list rendering.
- **Data boundary:** no reading-store schema, sync payload, collector, extraction, summary-provider, or network contract changes are planned. Store only UI width preferences newly; keep transient restoration state bounded to the current account/window session and clear it on account changes.

## Testing Decisions

- Prefer observable behavior at the existing native LibraryUITests seam with synthetic disposable stores. Reuse its launch fixtures, stable accessibility identifiers, and native interaction helpers. Assert selected content, enabled actions, reading counts/state, visible controls, focus destinations, and restored context rather than SwiftUI view structure or exact layout numbers.
- Prior art includes the quiet-list/reader/Quick Find test, explicit-read and Undo/History tests, title-editing tests, category assignment/drag tests, compact reader-action tests, hidden-sidebar status tests, and saved-copy/unavailable/failed-refresh tests. Update the Mac interaction helpers to select directly; retain independent iPhone expectations.
- Cover direct selection and keyboard selection without a reading decision; focus moving between panes; independent scroll and return-to-item restoration; resize, compact fallback, widening, and divider preference restoration after relaunch. Use native visual inspection where pixel/scroll assertions would be brittle.
- Cover a decision removing the selected row, predictable next selection, Undo, a new insertion above the viewport, a newer occurrence arriving for the selected item, rapid selection with delayed content replies, and an account change. Reuse existing controllable fixtures; extend those fixtures narrowly only when a scenario cannot already be driven.
- Cover Quick Find selection/cancellation, category filtering and drag cancellation, local text/notes, both Mark read placements invoking the same behavior, disabled/repeated actions, unavailable content, retained content after failed refresh, and status/recovery access with the sidebar hidden.
- Use existing CategoryTests and ContentCacheTests only for touched category/cache behavior; use existing occurrence/account tests if the implementation changes those contracts. No new low-level presentation test framework or duplicate tests for each view helper.
- Native visual and interaction review must include a realistic populated list with mixed title lengths, dark and light appearances, compact and wide windows, divider dragging, keyboard-only use, increased contrast, reduced motion, and a focused VoiceOver pass. Compare against selected B while applying the accepted refinements. Inspect long lists and rapid selection for visible stalls; no new benchmark framework or invented performance threshold.
- Run a Mac build and the focused native Mac tests affected by the change. If shared reader/control code changes, also build iPhone and check its affected flows. If core behavior changes, follow the repository's focused-then-full core-test guidance. Do not run unrelated suites as blanket gates.
- Record elapsed times, results, fixture scope, and omissions. Browser prototype checks prove design behavior only; they do not prove native rendering, VoiceOver, persistence, live collection, CloudKit, or device behavior. If automation is blocked by the environment, report the missing evidence and retry only after a concrete environment change.
- The owner confirmed reusing the existing native LibraryUITests with synthetic data. Supplement this seam with existing category/cache/core tests only where behavior changes; do not introduce new testing infrastructure.

## Out of Scope

- iPhone layout redesign or new cross-platform navigation architecture.
- Replacing Later's vocabulary with Things' task taxonomy.
- Shipping prototype HTML, the A/C alternatives, a permanent variant switcher, or a new design-mode setting.
- Collection, synchronization, download-engine, extraction, summary-generation, budget, or storage-policy changes.
- Automatic read-on-selection, read-on-scroll, or completion inferred from reader visibility.
- New text/notes synchronization, expanded Messages access, personal-data fixtures, or external transmission of private library material.
- A new tabbed creation workflow, broad latency investigation, multi-select/bulk triage, or additional gestures.
- Cross-launch article-position history, generalized workspace persistence, new telemetry, or a test/benchmark framework.
- Installing/replacing the owner's app, publishing a release, pushing the local prototype branch, or changing live account/permission settings as part of specification.

## Further Notes

The owner explicitly chose **B** and accepted the proposed refinements on 2026-09-22. The earlier recommendation of A is superseded by this selection.

Primary design source: local throwaway branch **codex/later-feel-prototype**, prototype snapshot **992f1e519f4ac3e1a6a8717e4c9ec77194410b31**, variant **B — The reading desk**. The local review URL is **http://127.0.0.1:8783/?variant=B**. This URL and commit are local references, not remotely published artifacts; an implementing agent needs the local branch to inspect them. The spec is self-contained for implementation intent.

The snapshot demonstrates the split list/reader direction with synthetic data. It does not implement all five accepted refinements: native resizable/persistent widths, final focus/selection treatment, final toolbar placement, end-of-content completion, and compact status still require implementation and native verification.

The production baseline inspected for this spec is the existing Mac quiet-list UI at **b0e2befd**. Preserve unrelated working-tree changes. Keep the full prototype on its throwaway branch and implement the chosen behavior through the native app's existing seams.

Official API references: [NavigationSplitView](https://developer.apple.com/documentation/swiftui/navigationsplitview) and [column width preferences](https://developer.apple.com/documentation/swiftui/view/navigationsplitviewcolumnwidth(min:ideal:max:)). Apple documents widths as preferences that the presentation environment may adjust; verify the actual resizing and persistence behavior on the supported macOS version.

## Source

- [Original GitHub issue #24](https://github.com/sethkvam/dotfiles/issues/24).
- Original labels: ready-for-agent. Original state: open; reason: none.
- Created: 2026-09-22T23:44:54Z. Updated: 2026-09-22T23:44:54Z. Closed: not closed.
- Original metadata and body preserved in the migration source snapshot.

## Comments
