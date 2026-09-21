# Variant A — Compact dialogs

Selected by the owner on 2026-09-20. Implemented as native macOS SwiftUI
presentation. Reference: `codex/later-utility-ux` at `adfd4544`,
`/private/tmp/later-utility-ux/apps/ReadingList/prototype/README.md`, and
`http://127.0.0.1:8775/?variant=A`. The isolated prototype was inspected without
merging or copying its replacement HTML into this checkout.

## Presentation

- A 440-point category sheet switches between manager and editor. Category paths
  and colors distinguish the hierarchy; the list scrolls with New category and
  Done outside it. Deletion appears inside editing, with a native alert spelling
  out link retention, promotion of subcategories, and permanent category removal.
- The editor has Name, Inside, and Color, named swatches with checkmarks and
  accessibility selection values, and a live sidebar preview. Name receives
  initial focus. Return saves; Escape and Cancel return to the manager, or close
  standalone creation back to the reader. Fields scroll independently of the
  action row. Service errors have a separate bounded scrolling area above actions.
- Collect is a labeled toolbar action. Category management stays beside the
  sidebar categories. Overflow separates Collection setup/import from Status.
- The footer opens separate Downloads and Collection popovers. Batch saved
  counts, current queued work, saved-copy storage, failed work, cancelled batches,
  and unresolved source messages retain separate meanings. Failed refreshes may
  coexist with saved copies. Retry work can be cancelled even when the previous
  batch is marked cancelled. Collection diagnostics expand to show the full
  service report, sync state, and collection context.

All actions reuse existing model operations and account-generation guards.
Historical import, removal of downloaded copies, and category deletion retain
confirmation. Source selection and permission setup are unchanged. Opening,
refreshing, downloading, category edits, and viewing status do not mark links
read. Exact-URL assignments, cache ownership, and ingestion/sync logic are
unchanged by this work. The iPhone presentation uses its existing manager,
editor, toolbar, and status controls.

No dependencies, deployment-target upgrades, or decorative animations were
added. Existing summary/reader work was preserved. The repository architecture
diagram requires no update: package, provisioning, target, and validation
relationships are unchanged.

## Verification — 2026-09-20

| Check | Result |
| --- | --- |
| Final normal Mac build | Passed, 4.89s; macOS 14 deployment target, local ad-hoc signing |
| iPhone simulator build | Passed, 5.37s; iOS 17 deployment target |
| Existing core suite | 109 Swift Testing tests and 13 XCTest tests passed, total command 3.04s |
| Collection presentation assertions | Five passed against the extracted production helper: summary counts, unresolved messages, failure action, unknown warning retention, and missing setup |
| Focused Mac UI test target | Compiled; execution failed before test cases because XCTest timed out enabling automation mode; 76.04s total |
| Whitespace validation | `git diff --check` passed |

Native interaction evidence came from the built app and the computer-use tool's
rendered screenshots/accessibility trees, with disposable `--demo --ui-testing`
stores. It is separate from browser prototype evidence. Normal-build checks:

- Empty and populated manager; 21-category scrolling list with pinned controls.
- Initial Name focus, Tab to Inside, Return save, parent selection retained after
  closing its menu, hierarchy shown after save, and Escape back to the manager.
- Named Blue selection and live preview; standalone creation cancelled back to
  the reader. Empty and overlong names disable saving; long content scrolls.
- Deletion consequences fully readable. Deleting a synthetic parent retained its
  child at top level and kept all library links.
- Light and dark appearance; native top-half window layout. The original Dark
  system appearance was restored after checking Light.
- Direct Collect and grouped overflow; historical import and storage removal
  confirmation dialogs; separate status popovers and expandable diagnostics.
- Synthetic download batch completed. A larger batch cancelled at 34/45 saved,
  retaining 34 local copies. Two fixture failures were retried through the real
  model/service operation. Collection showed seven fixture unresolved messages
  separately from download failures, with the full report in Diagnostics.
- A demo permission failure stayed visible with the sidebar hidden. No permission
  was granted and no personal Messages or live cloud data were used for QA.

A temporary native font-stress build compiled in 24.19s from a copy under
`/tmp/later-compact-large-text-qa`, with a distinct bundle identifier and an
initial 1000 × 560 window. It enlarged inherited fonts to 22 points and the
changed views' caption/callout fonts to 20/22 points. The manager, editor,
validation, and long preview were rendered; scrolling kept Cancel/Create visible
and Escape returned to the manager. These overrides are absent from production.
This is native layout stress evidence, not a claim that macOS's preferred reading
size setting supports Later; System Settings listed only its supported apps.

Native checks found and corrected two draft/focus problems: initial focus during
manager replacement, and on-appear initialization resetting a parent choice
when a native menu closed. Draft state now initializes once, and the editor uses
SwiftUI's exit-command handler to keep Escape within the current presentation.
A focused regression test covers initial typing, parent-menu draft retention,
Return, and Escape. Existing Mac status tests were updated to the new controls;
unrelated in-progress tests were preserved.

## Limits and local artifacts

Mac XCTest automation remains unverified because of the host runner startup
failure. Direct native checks succeeded. VoiceOver speech, older OS runtime
execution, live Messages/CloudKit, network/storage failures on a real account,
and physical iPhone testing were not performed. iPhone evidence for this change
is compilation and preserving its existing view paths.

The model supplies collection status as a string. Presentation condenses known
report clauses and preserves the full result in Diagnostics; unknown warnings
remain in the summary. A future change to the report wording should revisit this
presentation mapping. No new service protocol was introduced for this UI change.

Build/test logs: `/tmp/later-compact-mac-build.log`,
`/tmp/later-compact-phone-build.log`, `/tmp/later-compact-tests.log`,
`/tmp/later-compact-mac-ui-tests.log`, `/tmp/later-compact-large-build.log`.
The local app is `/tmp/reading-build/Build/Products/Debug/LaterMac.app`.
The installed owner app was not replaced. No commit, push, publication, or merge
of the prototype branch was performed.

## API references checked

Guidance was checked against current Apple documentation and the installed SDK's
availability declarations for macOS 14 / iOS 17:

- [Default focus](https://developer.apple.com/documentation/swiftui/view/defaultfocus(_:_:priority:))
- [Return and Escape shortcuts](https://developer.apple.com/documentation/swiftui/keyboardshortcut)
- [Exit command](https://developer.apple.com/documentation/swiftui/view/onexitcommand(perform:))
- [Content-dependent scrolling](https://developer.apple.com/documentation/swiftui/scrollbouncebehavior/basedonsize)
- [Native popovers](https://developer.apple.com/design/human-interface-guidelines/popovers/)
