# Reading UI prototype — throwaway

Question: which layout makes reviewing self-texted links feel natural on Mac and iPhone?

These are browser-rendered studies of native app screens. They do not implement SwiftUI, Messages access, CloudKit, persistence, background collection, or real website opening. All examples are synthetic, use reserved `.example` domains, and remain in memory. Reload or Reset demo restores the initial data.

## Run

From this worktree:

```sh
python3 apps/ReadingList/prototype/serve.py
```

Open <http://127.0.0.1:8769/?variant=A>. The standalone HTML also opens directly from disk. The development server binds only to localhost and refuses `NODE_ENV=production`.

## Compare

- `?variant=A`: **Library** — Mac sidebar/list/detail and an iPhone list with detail sheet.
- `?variant=B`: **Daily** — chronological editorial lists with inline reading actions.
- `?variant=C`: **Focus** — one link at a time and an upcoming queue.

The floating bottom bar and left/right arrow keys switch variants. Arrow keys do not switch variants while typing. Optional `&view=mac` or `&view=iphone` isolates a device. On a narrow viewport, Both stacks the iPhone study above a horizontally scrollable Mac canvas. The Mac option isolates that desktop canvas.

All variants share state so a comparison preserves the same links. Read, Dismiss, Restore, Undo, Search, and History work. Open simulates a browser launch and preserves reading state. The lab controls simulate a resend or offline mode. The state inspector renders the complete dataset, pending simulated actions, selection, and last action; the console also logs state on render.

## Design contract

One unread list; explicit read/dismiss; original website reading; searchable recoverable history; title/domain/date; newest first; later self-texts resurface exact URLs; rescans do not reset decisions. A new occurrence prevents Undo from clearing newer intent. Offline controls demonstrate visible UI states only; they do not prove persistence or conflict-safe synchronization.

This new product has no existing reading-page route, so the prototype is a standalone route next to the intended `apps/ReadingList` location. It is separate from the existing approved-task Inbox app.

## Capture and verdict

Source branch: `codex/prototype-reading-ui`, inspected at `dff5036a` (three scoped commits: `6262a18b`, `a2262bcd`, `dff5036a`). Copied intact before this provenance update; excluded from all native build targets.

Verdict: **A — Library selected by the owner** for both Mac and iPhone. This settles the layout question: Mac uses a sidebar, reading list, and detail pane; iPhone uses a reading list and detail sheet. The owner explicitly chose Library without requesting elements from the other variants. No additional rationale was supplied.

All three studies are preserved here on master as reference-only artifacts. The owner explicitly authorized consolidation. Use Library as the visual reference for proper native implementation. The selection validates the layout direction; it does not validate native behavior, persistence, Messages collection, or iCloud sync.

No implementation issue was provided or created. This README is the local context pointer; link the captured branch from an implementation issue if one is later created.

## Verification

Browser-driven checks covered all three Mac/iPhone compositions, Read and Undo counts, Dismiss and History recovery, simulated Open preserving state, Focus navigation, search and explicit clearing, phone detail sheets, resend, offline pending counts, reconnect, and keyboard switching without capturing arrows while typing. No browser runtime errors appeared in the final check.

The desktop comparison and narrow phone view were visually inspected. Browser viewport overrides do not establish physical-device sizing or touch behavior. No native simulator, real iPhone, Messages, or CloudKit validation is claimed. No automated test suite was added for this throwaway study.

## Library polish review

Question: can the selected Library layout become easier to scan and operate while keeping the same reading workflow?

| Before | After | Why |
| --- | --- | --- |
| Small, pale metadata | Larger, darker text and system-font detail heading | Strengthen hierarchy and legibility. |
| Small Read/Dismiss icons on every phone row | Full-row detail target and labeled 48px actions in the sheet | Reduce accidental decisions and visual clutter. |
| Bare detail sheet | Dimmed background, focus containment, Escape, and focus return | Make the modal boundary and exit predictable. |
| No press feedback | Instant active states, short pointer-only sheet fades | Confirm input without slowing repeated keyboard actions. |
| Nine-second Undo timeout | Undo remains until dismissed or superseded | Allow recovery without a countdown. |
| Duplicate sync status | One collection/sync line on the phone | Separate reading content from operational status. |

Library keeps the same sidebar/list/detail structure on Mac and list/detail-sheet structure on iPhone. CSS scopes the visual refinement to A. Shared prototype improvements include descriptive Mark read labels in A, decorative icon semantics, focus/scroll preservation, and persistent Undo feedback. B and C remain available for comparison. The prototype switcher hides while the Library sheet is open so it cannot cover the reading actions.

The selected structure is accepted; this refinement is ready for owner review. Browser checks covered Read/Undo, Dismiss/History/Restore, empty search, sheet focus cycling and Escape return, plus a 390px viewport with no horizontal overflow. Phone detail controls measured 44px for Close and 48px for reading actions. Reduced-motion, reduced-transparency, and increased-contrast styles are included; real-device touch and assistive-technology validation remain unverified.

Implementation references: [MDN Web Animations API](https://developer.mozilla.org/en-US/docs/Web/API/Element/animate) and [MDN inert](https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Global_attributes/inert).
