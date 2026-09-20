# Later design engineering review

Reviewed 2026-09-20 UTC / 2026-09-19 PDT. Native source baseline: master `5f95821a`.

**Recommendation: retain Library and make the content the first thing you see.** Later has a sensible native structure, explicit reading decisions, and useful recovery. The largest gains come from simplifying hierarchy and keeping navigation, search, and recovery reachable.

This is a review and prototype delivery. No native app code, installed app, personal library, Messages access, or CloudKit setting changed. The review lives in the master checkout; experimental code lives on `codex/later-design-review`.

## Scope and evidence

Reviewed all six files under `UI/`, the Mac/Phone app entry points, and the relevant `LibraryModel` presentation behavior. Flows covered: Links, Texts, History, search, selection, saved articles, unavailable/stale content, live X presentation, decisions and Undo, categories, manual creation, notes, collection setup, collection/sync status, and accessibility/motion.

Native visual evidence comes from existing checked-in captures, inspected during this review. These are earlier runs, not fresh native executions. In particular, the 2026-09-20 text/notes sets are newer than the 2026-09-19 reader/category set. Findings below identify code evidence and captured behavior separately. No new native build, simulator run, screen-reader session, or physical-device check was performed.

Sources inspected include:

- [Mac Library](evidence/2026-09-20-texts/mac-unread-sections.png), [phone History with Undo](evidence/2026-09-20-texts/iphone-history.png), and its [validation account](evidence/2026-09-20-texts/README.md).
- [Phone reader](evidence/2026-09-19-reader/iphone-ready.png), [large-text reader](evidence/2026-09-19-reader/iphone-large-text-detail.png), [reader unavailable](evidence/2026-09-19-reader/mac-unavailable.png), [X embed](evidence/2026-09-19-reader/mac-x-first.png), and [recipe content](evidence/2026-09-19-reader/mac-recipe-instructions.png).
- [Manual text detail](evidence/2026-09-20-notes/iphone-manual-text-detail.png), [create link](evidence/2026-09-20-notes/iphone-create-link-notes.png), [Mac notes editor](evidence/2026-09-20-notes/mac-notes-editor.png), and the [notes validation account](evidence/2026-09-20-notes/README.md).
- [Category manager](evidence/2026-09-19-reader/iphone-categories-manager.png) and [Mac collection search](evidence/mac-conversation-search.png). The latter predates the current text-collection wording.

## Before / after review

“After” describes the proposed native behavior, not a claim that it has shipped. P1 is the first usability fix; P2 affects frequent tasks or accessibility; P3 is refinement. Visual judgments are recommendations, not measured usability-study results.

| Before | After | Why |
| --- | --- | --- |
| **P1 · Undo covers phone search.** The existing History capture shows the collision; its validation notes say search required closing Undo. The current root still applies Undo outside the `NavigationStack` using a bottom inset. [LibraryRootView.swift](../UI/LibraryRootView.swift), lines 94, 183–204, 304–307. | Give Undo reserved space within the phone navigation content, separate from system search. Keep it available until dismissed or superseded. Prototype A demonstrates an inline placement. | Recovery must not block the next task. Native validation must cover the actual supported OS search placement; a browser mockup cannot establish the correct SwiftUI composition. |
| **P2 · Close scrolls away.** Both readers place the phone close button inside their scrolling header. [ReaderContentPane.swift](../UI/ReaderContentPane.swift), lines 24–37 and 65–82; [TextContentPane.swift](../UI/TextContentPane.swift), lines 11–22. | Put Close in a persistent sheet toolbar. Preserve reading position on return. | A long article or text should not require scrolling back to leave it. This is source-supported; swipe-to-dismiss is still an existing alternate exit. |
| **P2 · Reader chrome overwhelms large text.** The captured accessibility-size reader gives much of the screen to the title/byline and three stacked bottom actions. The current footer still uses this three-action fallback. [ReaderContentPane.swift](../UI/ReaderContentPane.swift), lines 194–217. | Keep Mark read and Dismiss reachable; move Refresh to a secondary menu. Let metadata wrap under a shorter title style while retaining Dynamic Type. | Reading should retain usable vertical space. Do not solve this by capping the user's accessibility size. |
| **P2 · Search promises a wider scope than it searches.** “Search links and texts” is used in both layouts, but `filteredItems` first restricts results by tab, state, and category. [LibraryRootView.swift](../UI/LibraryRootView.swift), lines 18–35, 134, 189. | Use “Search unread links”, “Search unread texts”, or “Search history”, with the active category visible and a clear-filter action. | A missing item should not look lost because the search scope is implicit. Searching notes would be a separate feature, not an assumed capability. |
| **P2 · Reader management precedes reading.** Title, byline, domain/date, full URL, fetch date, Open original, categories, and Notes all precede the article. Duplicate article headings are visible in the demo captures. [ReaderContentPane.swift](../UI/ReaderContentPane.swift), lines 26–32, 65–119. | Start with title, source, and content. Put optional notes behind a disclosure and URL/fetch metadata under Details. Suppress only a confidently matching duplicate leading article heading; preserve meaningful content headings. | Reduce the distance from selecting a link to actually reading it. Prototype A tests this hierarchy. Duplicate headings are observed in fixtures; frequency on real extraction remains unknown. |
| **P2 · Normal status occupies prime phone space.** `phoneStatus` always shows sync and collection; demo adds another line. The list is preceded by status, filter, and a repeated section title. [LibraryRootView.swift](../UI/LibraryRootView.swift), lines 184–189, 210–242, 275–282. | Show one compact status summary with details on demand. Expand actionable offline, permission, account, or collection errors near a relevant recovery action. | Preserve truthful status without giving routine operation equal weight to content. The larger demo banner is deliberate; normal builds still show two status lines. |
| **P2 · Category-filtered empty unread lists look like a globally empty library.** The unread branch says “No unread links” when the query is empty, even if an active category excludes everything. [LibraryRootView.swift](../UI/LibraryRootView.swift), lines 218–233. | Distinguish “No links in this category”, “No matches”, and “No unread links”; offer Show all or Clear search. Add New link/New text to true empty states. | Explain what happened and give a direct next step. Avoid implying collection has no items when only the filter is empty. |
| **P2 · Full notes require editing.** Notes preview has `lineLimit(6)` and the only full-text route is the editor. That route is disabled when `canMutate` is false. [ItemEditingViews.swift](../UI/ItemEditingViews.swift), lines 13–34. | Offer Show all/Read notes separately from Edit. When account policy intentionally prevents loading, explain that state instead of leaving an unexplained disabled Load notes button. | Long-form notes deserve a reading path. Preserve account isolation; this recommendation does not authorize loading another account's data. |
| **P2 · Plain close buttons have no explicit touch region.** Reader/text use an image with `.buttonStyle(.plain)`; Undo dismiss is also plain. [ReaderContentPane.swift](../UI/ReaderContentPane.swift), lines 75–81; [TextContentPane.swift](../UI/TextContentPane.swift), lines 16–18; [LibraryRootView.swift](../UI/LibraryRootView.swift), line 306. | Prefer native toolbar controls, or give custom controls at least a 44×44pt hit region without enlarging the icon. Let the Undo message wrap. | Apple recommends generous touch regions. This is a code-level risk, not a measured failure of every native hit target; verify with hierarchy bounds at regular and accessibility sizes. |
| **P2 · X exposes two refresh concepts.** The shared Refresh button calls `loadContent`; the live web view reload is controlled by local `retry` and appears only after failure. [ReaderContentPane.swift](../UI/ReaderContentPane.swift), lines 238–242; [XEmbedView.swift](../UI/XEmbedView.swift), lines 11–26. | Give live posts one clear Reload live post action tied to the embed. Keep saved-copy Refresh for articles. | These actions refresh different resources. Source indicates the shared action does not recreate an unchanged live web view; confirm with native interaction before implementing. |
| **P2 · Empty category assignment is a dead end.** The item menu says “No categories yet”; creation lives elsewhere in Library actions. [CategoryViews.swift](../UI/CategoryViews.swift), lines 183–219. | Include New category in the assignment flow, then return to the same item and allow assignment. | The point of need is the most useful place to create a category. Keep the existing manager for rename and deletion. |
| **P3 · List metadata competes with titles.** Each row uses a generic icon, bold title, domain plus full timestamp on one line, and a chevron even in the Mac split view. [LibraryRootView.swift](../UI/LibraryRootView.swift), lines 345–352. | Use a quiet source line and relative date in the list; show the exact timestamp in Details. Keep full-row selection and remove redundant Mac chevrons. | More room for meaningful titles, particularly raw-URL fallbacks. This is a visual recommendation; do not alter exact URL identity. |
| **P3 · Phone destinations hide behind a menu.** A top-leading picker exposes Links/Texts/History only after opening it. [LibraryRootView.swift](../UI/LibraryRootView.swift), lines 192, 274. | Compare directly visible destinations, as in A. Use adaptive native navigation if three labels cannot fit at large text. | Frequent navigation benefits from visibility. This remains a design choice; the existing menu is functional and was validated in earlier runs. |
| **P3 · Category color choice lacks a color preview.** Picker options all render `circle.fill` without using `categoryColor`. [CategoryViews.swift](../UI/CategoryViews.swift), lines 149–155. | Pair each color name with its corresponding swatch. Keep the text label. | The appearance should predict the result without depending on color alone. |
| **P3 · Reader status animates the entire surface.** `.animation(.snappy(duration: 0.25), value: status)` wraps the full reader. Reduced Motion is already respected. [ReaderContentPane.swift](../UI/ReaderContentPane.swift), line 61. | Scope a short fade to status feedback; keep article reflow and keyboard navigation immediate. Retain native button feedback. | Whole-reader implicit animation can move content while a fetch completes. This is a source-level motion risk; no dropped-frame or timing failure is claimed. |

## What already works well

Preserve the separation between opening and marking read, recoverable History, occurrence-aware decisions, and durable Undo semantics. The native app already uses real controls and sheets, large explicit decision buttons, a Reduced Motion check, and immediate row press feedback. Adding animation to every row or keyboard action would reduce the quality of this frequently used interface.

Manual link/text creation and notes use straightforward native forms, explicit Save/Cancel, local-only copy, and visible error states. The existing collection sheet keeps search and Close outside its scrolling conversation list. Keep these foundations. A dirty-draft confirmation on Cancel is worth considering for long notes, but current Cancel behavior is explicit and was tested; it is not classified as a persistence defect here.

Recipes preserve lists and instructions in the inspected capture. Saved content and live X are visibly distinguished. Keep those distinctions when reducing reader metadata. Setup should continue explaining one selected self-conversation and device-local texts; this review proposes no expansion of collection or synchronization.

## Prototype delivery

Three new variations occupy the existing `apps/ReadingList/prototype/index.html` route on local branch **`codex/later-design-review`**. Captured in local commit `b1cec5b`. Worktree: `/private/tmp/later-design-review`. The existing reference prototype in master remains intact.

- [A / Library](http://127.0.0.1:8773/?variant=A) — recommended: established structure, quieter metadata, direct phone destinations, reading first.
- [B / Journal](http://127.0.0.1:8773/?variant=B) — date-grouped list with inline reading; more list movement and scrolling.
- [C / Focus](http://127.0.0.1:8773/?variant=C) — prominent reader and upcoming queue; slower to find an arbitrary saved item on phone.

Switch using the bottom arrows or left/right keys; typing retains normal arrow behavior. Add `&view=phone` or use the Preview selector. All variants share the current in-memory items. The inspector exposes the full state. Reload or Reset restores the fixtures.

Restart from the prototype worktree with:

```sh
READING_PROTOTYPE_PORT=8773 python3 apps/ReadingList/prototype/serve.py
```

This is a standalone browser study of a native app, using its existing prototype route. No production route, dependency, or native target was added. The existing development server refuses production mode. No implementation issue was supplied; this report is the local branch pointer. No issue was created and nothing was published.

**Verdict:** A is the recommended direction; B and C clarify the tradeoffs. No owner selection of these new studies is assumed, and none was promoted into native code. Final native delivery remains `master` when a direction is implemented.

## Validation and next implementation slice

Browser interactions verified Read/Undo, Dismiss/History/Restore, search with Undo visible, phone reader actions, Focus Next without a reading decision, two-paragraph text creation, and notes editing without changing unread state. All three variants were inspected at desktop and/or phone compositions. At an actual 390px browser viewport, A/B/C reported no horizontal document overflow. A's larger-type and dark list were also inspected. ArrowRight while typing retained variant B. A clipped phone footer found during inspection was corrected and rechecked.

Browser evidence is stored with the prototype branch under `apps/ReadingList/prototype/evidence/`. No native test result is inferred from these checks. Live X loading, actual keyboard presentation, native text scaling, VoiceOver, account transitions, collection, and CloudKit remain outside this review's executed checks.

Implement the confirmed Undo/search collision and persistent reader Close first, then simplify the reader header/footer. Verify with focused native interactions: search with Undo present; scroll a long article/text and close; read/dismiss/restore; largest Dynamic Type with all actions reachable. Follow with hierarchy refinements and category affordances. Preserve the single-writer and occurrence contracts throughout.

## Official references consulted

The project targets macOS 14/iOS 17; this review does not require an SDK upgrade. Check API availability before any native implementation.

- [Apple: Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) — native states and touch-region guidance.
- [Apple: safeAreaInset](https://developer.apple.com/documentation/swiftui/view/safeareainset(edge:alignment:spacing:content:)) — reserve space within the correct navigation composition.
- [MDN: modal dialog](https://developer.mozilla.org/en-US/docs/Web/API/HTMLDialogElement/showModal) — the prototype uses native dialog modality.
- [MDN: reduced motion](https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/At-rules/@media/prefers-reduced-motion) — suppress pointer press movement when requested.
