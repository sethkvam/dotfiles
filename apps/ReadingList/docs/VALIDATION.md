# Reader delivery work — 2026-09-19

The owner confirms live Mac collection works after choosing the phone-number
self-conversation rather than the email conversation. This supersedes the earlier
unresolved collection note below. No number, Messages database or personal link
library was inspected for this implementation.

Content-stage evidence:

- Baseline: 32 package tests passed in 3.51s.
- Integrated package run: 13 XCTest tests and 42 Swift Testing declarations,
  with three host-WebKit cases intentionally skipped in the sandbox; 5.93s total.
- Explicit host-WebKit extraction suite: all 14 declarations passed; build 3.34s,
  tests 0.488s. Synthetic DOM, sanitizer, paragraphs/headings/links/images, short
  pages, request limits, redirects, cancellation, timeouts and image bounds.
- Cache/service tests cover populated-envelope preservation, interruption,
  account isolation, exact query identity, concurrent reading decisions,
  last-good-copy retention, invalid completions and snapshot payload separation.
- Mac and iPhone native targets built (10.18s and 4.78s initial integrated runs).
- Updated architecture Mermaid renders successfully. Owner schemes are preserved.

Public-network evidence is separate from deterministic tests. The actual native
fetcher retained event description/date/location for the exact supplied query URL,
and recipe ingredients, instructions, times and inline photo. Final extraction
smoke: 1.94s. See `../Content/THIRD-PARTY.md` and its opt-in public-smoke script.

The two exact supplied X posts both rendered with official widgets.js/createTweet
in an isolated native WebKit probe; pixels were inspected (46.76s two-post run).
The first official embed truncates the longer post behind X's Show more; the
second displays its quoted-link card. This is live embed evidence, not offline
native tweet extraction, and it precedes final app-pane verification.

The initial Mac native UI runner timed out enabling automation after 70.988s;
no test case ran. This is not a passing Mac UI suite. Direct native and simulator
pane validation continues for final integrated delivery. Historical evidence
below applies to its dated implementation, not automatically to the new reader.

# Native delivery evidence — 2026-09-17

## Follow-up: blank sidebar and missing status (September 18)

The owner's rendered window showed an entirely blank sidebar while native
accessibility still exposed Unread, History and the saved collection status.
Thus accessibility existence alone did not establish visual correctness.
Collection status now occupies a window-wide footer outside the sidebar's
List. The footer remains available when the sidebar is collapsed, and its
long messages wrap across the window instead of the narrow navigation column.

A new native test fails against the old layout when the sidebar is hidden.
The final regression checks status bounds inside the window, plus the existing
Collect now / confirmed Import flow. Mac test launches explicitly reopen a
window if macOS restores a closed-window state. Static text clickability is
not used as a visibility assertion; rendered output is inspected separately.
Direct native inspection confirmed both Unread/History and the footer render,
with sidebar shown and hidden, using an empty synthetic library.
[Synthetic native footer](evidence/mac-status-footer.png).
Both native targets build; no persistence or ingestion behavior changed.
The installed owner's window was reopened and visually verified: navigation
and the full saved status are rendered. The new hidden-sidebar regression
passes in 9.409s (`/tmp/reading-footer-results.xcresult`). The additional
collection-command automation did not pass in that run: its native menu item
could not be found after opening the menu. This is not recorded as a passing
command-flow run; previous command-flow results above remain historical.

The live import remains unresolved: the owner's saved diagnostic reports no
messages in the selected range, while the owner confirms recent links exist in
Messages on this Mac. This UI repair does not establish the source-selection
cause. No personal Messages database was inspected by the agent.

## Follow-up: collection appeared to do nothing

Owner reported “Collected” with an empty library after selecting a conversation
and importing history. Read-only inspection of **Later's own aggregate
bookkeeping** found zero source receipts and zero decode retries; no Messages
source database, message bodies, conversation identifiers or private URLs were
inspected. This narrows the live issue to source selection/range/outbound rows,
but does not establish which one. Owner live verification remains pending.

Collection now commits a visible report with its receipts and checkpoint:
messages scanned, messages sent by the owner, links found, newly saved link
occurrences, date range, and pending decoding count. Empty scans and
received-only scans have distinct guidance. Source failures return safe typed
errors to the caller and remain visible in the persisted collection status
through polling/relaunch. The Mac shows in-progress feedback and disables
collection commands while another command is running.

Three new service tests first failed against the old behavior, then passed
against the fix using temporary synthetic SQLite databases and the actual
`ReadingService`/adapter/pipeline. Coverage includes empty, received-only,
link-free, historical, duplicate-replay, restart, missing-selection, schema
failure and recovery outcomes. The package suite now passes **32 tests**
(19 Swift Testing, 13 XCTest; test phases 0.084s and 0.128s; build 2.27s).
Both native targets build. Collector process smoke passes in 0.20s.

Two targeted Mac UI tests pass in **14.777s**: Collect now / confirmed Import
produce visible outcomes, and collection failure keeps existing links visible.
These UI tests use demo data; they do not perform real collection. Native
accessibility and rendered failure state were also inspected in a separate QA
bundle. [Synthetic native failure display](evidence/mac-collection-feedback.png).
Local evidence: `/tmp/reading-collection-ui-final.xcresult`,
`/tmp/reading-collection-tests.log`, `/tmp/reading-collection-mac.log`,
`/tmp/reading-collection-phone.log`. The installed Mac bundle was updated and
its ad-hoc signature verified without changing the owner's library or selection.

## Follow-up: conversation picker overflow

The first owner live attempt exposed an unbounded macOS Form: loading hundreds
of conversations made the sheet taller than the display, with no scroll area.
The earlier one-conversation demo did not cover this condition.

Reproduced with 301 synthetic conversations, then replaced the Mac form with a
560-by-560-point sheet containing a native List. Search, Close, loading state,
errors and setup actions remain outside the scroll region. A failed selection
keeps the sheet open. The iPhone setup explanation remains platform-specific.

Direct native checks verify scrolling, empty search, finding the final row by
search, selection and sheet dismissal. The new targeted Mac XCTest
`testLargeConversationPickerStaysBoundedAndSelectable` passes in 13.614s with
zero failures. Its temporary root is explicitly short enough for a Unix socket;
XCTest's long default temporary path previously prevented its collector from
connecting. Both native targets build, and the collector smoke passes in 0.13s.
The initial full Mac UI-suite timeout recorded below is historical; this new
targeted Mac test ran successfully. The full Mac suite was not rerun.

[Synthetic picker after the fix](evidence/mac-conversation-search.png).
Local test result: `/tmp/reading-picker-ui-final.xcresult`.
The reproduction used a separate QA bundle ID and synthetic store. No personal
Messages database was inspected and the owner's conversation was not selected
by the agent.

The local Mac and iPhone apps are runnable. The Messages adapter and private
CloudKit transport are implemented, with synthetic integration tests. **Live
Messages, provisioned CloudKit, physical-device behavior, and login registration
remain owner checks. This is not a daily-use readiness claim.**

## Environment and results

Xcode 27.0 (27A266a), Apple silicon Mac, iOS 27 iPhone 18 Pro simulator.
Deployment targets: macOS 14 and iOS 17. Minimum-version devices were not tested.
Commands use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

| Check | Result and evidence boundary |
| --- | --- |
| Package suite | 29 tests passed: 16 Swift Testing tests (including two parameterized tests), plus 13 async XCTest sync tests. Final rebuild 10.27s; test phases 0.056s and 0.100s. Synthetic stores/sources/transport only. |
| Mac native target | `LaterMac` and embedded `ReadingCollector` build successfully with local ad-hoc signing. |
| Phone native target | `LaterPhone` builds successfully for iOS Simulator. |
| iPhone native UI suite | 7/7 passed, zero failures, 85.686s test runtime; 109.354s Xcode test session. Screenshots below are from that run. |
| Mac direct native UI | Open, Read, Dismiss, Undo, History/Restore, search, empty library, failure preservation, keyboard action and Escape dismissal exercised through native accessibility controls. |
| Collector process smoke | Passed in 0.14s using the bundled executable and real local socket: same-account gate, mode-0600 socket, exclusive writer, stable request replay, kill/restart, Undo and visible failure preservation. |
| Repository architecture | Mermaid overview renderer passed: one diagram. |
| Real Messages | Not accessed. No agent Full Disk Access grant. |
| Real private CloudKit | Not run: no paid-team provisioning/container. Tests use the production coordinator with a fixture transport, not a fake cloud implementation in the app. |
| Physical iPhone/signing | Not run. No actual provisioning profile expiry is available to record yet. |

The Mac XCTest runner initially failed ad-hoc library validation. Its test-target
configuration now disables hardened runtime for the local UI runner; the next
attempt loaded the bundle but macOS timed out enabling automation mode after
60 seconds (69.333s session). No Mac XCTest cases passed in that attempt. Direct
native accessibility interaction subsequently worked and supplied the Mac
evidence above. It is not reported as an automated Mac test-suite pass.

The final Mac build is installed at `~/Applications/LaterMac.app`; deep/strict
code-signature verification passes with an ad-hoc identity and no team. Its
collector still served all five synthetic links after Cmd-W closed the window.
The final phone build is installed and launched on the named simulator. No
background login item was registered and no live source was selected.

The final provisioning-fixture addition passed the full package suite and both
native builds. It is gated on the explicit Cloud configuration and
`--cloud-fixture`; local/demo UI does not execute it. The final Mac-only width,
detail accessibility identity, and setup wording changes were rebuilt and
inspected separately from the iPhone UI run.

## What the tests establish

- Exact URL grouping retains query/fragment differences. Duplicate source replay
  preserves state; distinct outbound GUIDs resurface; received mirrors do not.
  Earlier imports cannot replace a later occurrence.
- Plain, secure keyed attributed, legacy typedstream and rich-link fixtures
  extract multiple URLs. Synthetic SQLite queries read only the selected chat.
  Malformed, truncated, oversized and deeply nested archives fail into retries.
- Receipts, events, outbox and admission floor commit together. Failed scans do
  not advance admission; relaunch and process interruption replay safely.
- Old offline actions cannot clear a newer occurrence in either arrival order.
  Concurrent decisions and Undo converge under the documented total order.
  Undo targets one decision; metadata cannot change reading intent.
- Account changes isolate stores and pending queues; late async account answers
  are rejected. Explicit sign-out locks the old cache. Partial cloud success,
  retry deadlines, change-token expiry and zone recreation preserve/requeue work.
- The owner-only cloud seed has a stable account-bound identity, enters the real
  outbox and preserves a decision when replayed on the same or fresh local store.

## Native screenshots

All screenshots show synthetic `example.com` links. No prototype/browser capture
is counted as native evidence.

| Mac | iPhone simulator |
| --- | --- |
| [Library and selected detail](evidence/mac-library.png) | [Library](evidence/iphone-library.png), [detail sheet](evidence/iphone-detail.png) |
| [Read with Undo](evidence/mac-undo.png) | [Read with Undo](evidence/iphone-undo.png), [Undo restored](evidence/iphone-restored.png) |
| [History and Restore](evidence/mac-history.png) | [History](evidence/iphone-history.png) |
| [Search empty state](evidence/mac-empty-search.png) | [Search empty state](evidence/iphone-empty-search.png) |
| [Empty library](evidence/mac-empty-library.png) | [Empty library](evidence/iphone-empty-library.png) |
| [Failure preserves links](evidence/mac-failure.png) | [Failure preserves links](evidence/iphone-failure.png) |
| Native labels, current selected detail, Cmd-Shift-R and Escape checked | [Accessibility XXXL library](evidence/iphone-large-text-library.png), [scrollable detail](evidence/iphone-large-text-detail.png) |

Native system controls provide focus and sheet behavior. Explicit actions have
accessible labels, the selected row is visible, and large text wraps. Custom
press feedback has no interpolated animation; no essential interaction depends
on motion. Full VoiceOver and a device-level Reduce Motion audit remain owner
checks. The agent did not change the owner's system accessibility settings.

## Reproduce

From the repository root:

```sh
apps/ReadingList/scripts/build.sh test
apps/ReadingList/scripts/build.sh mac
apps/ReadingList/scripts/build.sh phone
python3 apps/ReadingList/scripts/collector-smoke.py
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
```

For native UI tests, select an installed simulator UUID with `xcrun simctl list`
and use it in this command (the recorded run used iPhone 18 Pro):

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/ReadingList/ReadingList.xcodeproj -scheme LaterPhone \
  -configuration Debug -destination 'platform=iOS Simulator,id=SIMULATOR_UUID' \
  -derivedDataPath /tmp/reading-phone-build \
  -resultBundlePath /tmp/reading-phone-ui-new.xcresult CODE_SIGNING_ALLOWED=NO test
```

Original local results: `/tmp/reading-phone-ui-delivery.xcresult`,
`/tmp/reading-phone-ui-delivery.log`, `/tmp/reading-delivery-tests.log`,
`/tmp/reading-mac-delivery-build.log`, `/tmp/reading-phone-delivery-build.log`.
Temporary logs may disappear; the source tests and screenshots are tracked.

## Deliberate limits and owner gates

Messages schema and body formats are private OS integrations. Unsupported forms
stay visible as decode retries; this is not a claim of universal rich-link
coverage. Received-only copies wait for the outbound authoritative occurrence.
Full reconciliation and a transactionally stored event envelope favor simple
recovery over very-large-history performance; there is no history compaction.

Cloud delivery is eventual and phone sync is foreground-only. Mac collection
checks every five awake minutes and on wake; SMAppService login recovery and
permission attribution require the installed signed helper's live check.
Optional title enrichment contacts the original website after the URL is saved.
It may fail while the URL and reading state remain usable.

Follow [OWNER-SETUP.md](OWNER-SETUP.md) for the separate developer Apple Account,
paid team/container, actual profile expiry, synthetic private sync, owner-only
Full Disk Access/conversation selection, and paired-phone installation. No push,
purchase, publication, TestFlight or App Store submission was performed.
