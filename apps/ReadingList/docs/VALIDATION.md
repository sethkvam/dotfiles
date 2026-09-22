# Mac XCTest execution workflow

Quiet-list implementation and focused native results are recorded in the
[2026-09-21 quiet-list evidence](evidence/2026-09-21-quiet-list/README.md),
including light/dark screenshots, command scope, timings, and remaining
accessibility acceptance boundaries.

## Confirmed execution boundary — 2026-09-21

Later's Mac UI automation works on the host. The diagnostic comparison below
confirmed that Codex's sandbox prevented the test runner from communicating with
`com.apple.testmanagerd.control`. This updates the execution workflow; earlier
entries remain historical records of their individual runs.

| Execution | Observed result | Overall elapsed time |
| --- | --- | --- |
| Approved host `xcodebuild test` | `LaterMacUITests/LibraryUITests/testEmptyLibrary` passed: 1 test, zero failures | 14.00s |
| Sandboxed `test-without-building` using the built runner | Test service connection failed with error 159, “Sandbox restriction”; no passing test | 1.16s |

Local diagnostic artifacts (not checked into the repository):

- [Host pass, line 280](/private/tmp/later-xctest-diagnosis-20260921.log:280);
  result bundle: `/tmp/later-xctest-diagnosis-20260921.xcresult`.
- [Sandbox failure, line 123](/private/tmp/later-xctest-sandbox-runner-20260921.log:123);
  result bundle: `/tmp/later-xctest-sandbox-runner-20260921.xcresult`.

This verifies automation startup and one synthetic UI test. The full Mac suite
remains unverified by this comparison. Earlier logs include a 60-second
automation-mode timeout; this comparison establishes a working execution path
without proving that every historical timeout had the same cause. No app source
or security-setting changes were needed for this repair.

## Run focused Mac UI tests

In Codex, request narrowly approved host execution for the specific test command
and run the entire invocation on the host. Alternatively, run it in local Terminal
or select the case in Xcode. A logging wrapper does not grant host access.
Use the existing check logger to retain full output and report status, elapsed
time, and bounded failure diagnostics. From the repository root, run this snippet
with Bash (`bash` in Terminal, or a Bash command in Codex):

```sh
source apps/ReadingList/scripts/check-log.sh
later_check 'Later Mac UI: testEmptyLibrary' \
  env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild \
    -project apps/ReadingList/ReadingList.xcodeproj \
    -scheme LaterMac -configuration Debug \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath /tmp/reading-build \
    CODE_SIGN_IDENTITY=- \
    -parallel-testing-enabled NO \
    -only-testing:LaterMacUITests/LibraryUITests/testEmptyLibrary \
    test
```

Replace `-only-testing` with the case(s) relevant to the changed behavior. Keep
the existing synthetic UI-test setup; inspect the full log to confirm the intended
test count and result. `testEmptyLibrary` establishes startup and the empty-state
interaction only, so choose additional cases when validating other behavior.

Set `DEVELOPER_DIR` explicitly: the diagnostic host's default `xcode-select -p`
points to `/Library/Developer/CommandLineTools`. This command selects full Xcode
without changing the machine-wide developer directory. If macOS requests XCTest
authorization, the operator approves it interactively; see Apple's
[Xcode 13 testing authorization guidance](https://developer.apple.com/documentation/xcode-release-notes/xcode-13-release-notes).

After a sandbox test-service failure, switching to approved host execution is a
concrete environment change that justifies a retry. If host execution is
unavailable, use available native inspection and report the remaining XCTest gap.
Retain the source, signing, and security settings; this failure calls for correcting
the execution boundary. Diagnose other failures from their own logs rather than
assuming that every automation timeout is a sandbox restriction.

# Reader heading follows summary — 2026-09-20

The owner requested the generated or edited list title in the content-pane
heading. The shared Mac/iPhone reader now uses `summaryTitle`, falling back to
the existing source heading; Details preserves the publisher title. Source-body
heading removal still uses the publisher title. No accounting or event schema
changes were needed.

- Mac build passed in 9.93s; iPhone simulator build passed in 5.96s.
- Native Mac isolated demo: editing immediately updates the visible heading;
  expanded Details retains the source title and all four items remain unread.
  Evidence: [rendered reader](evidence/2026-09-20-heading/mac-edited-heading-source-details.png).
- Focused iPhone UI test passed: 1 test, zero failures in 64.389s (110.188s
  test session). It checks immediate heading replacement, publisher title in
  Details, retained title while regeneration is pending, and unread decisions.
- Scoped standards/spec review of the heading, Details, and UI test changes
  against the owner amendment to ADR 0010 found no supported issues.
  `git diff --check` passed. Existing summary-repair changes were preserved.
- Installed and reopened the verified Mac build; installation took 1.16s.
  Previous app retained as `LaterMac.pre-heading-20260920T204811.app`.
  This presentation change does not make any additional API request.

# Summary error recovery and live X restoration — 2026-09-20

The owner reported zero successful summaries and repeated failures, and requested
the live Twitter/X embed alongside saved content. The installed collector reproduced
an OpenAI HTTP 429 billing/quota rejection. The old provider discarded non-2xx
responses, so it hid the cause, retained unknown reservations, and repeated the
failure across eligible sources. API funding/limits remain an external blocker;
no successful model-generated title is claimed in this run.

The repair preserves safe error categories/status, durably stops the summary queue
after a provider failure, and adds **Retry failed titles**. Explicit retries retain
old costs and unresolved reservations. Structured pre-generation rejections settle
at zero; server/transport uncertainty stays reserved. Provider messages, credentials,
and source text never enter error metadata. The real rejection appears in Settings
after retrying through the installed collector. That known rejection costs zero;
earlier opaque failures keep their reservations.

The reader again displays a separate official live X embed below its downloaded
copy, including reload and exact selected-post identity. It never replaces saved
text or changes reading decisions. The saved article height measures the body
instead of the viewport, removing the blank space above short posts' live embeds.
The owner amendment is recorded in ADR 0009.

| Check | Result |
| --- | --- |
| Provider-error regression before fix | Failed with five expected assertions; 10.33s |
| Final package with host WebKit | 13 XCTest + 109 Swift Testing cases passed; 26.47s total, Swift Testing 2.080s |
| Mac repair build | Passed, 8.64s |
| iPhone build for testing | Passed, 6.91s |
| Opt-in iPhone live X test | Final pass 32.228s test / 59.864s session; full live-card screenshots inspected |
| Native Mac X checks | Public saved copy, live post, reload, selection replacement, unread preservation passed; approximately 2m plus height recheck |
| Actual installed provider call | HTTP 429 billing/quota rejection; queue stopped, safe status persisted |
| Architecture Mermaid | Passed, 14.87s |

Tests verify safe model-access errors, unknown server errors, durable queue stopping,
explicit retry, preserved old reservations, and recovery of eligible titles without
changing owner wording or reading state. [Native evidence](evidence/2026-09-20-summary-repair/README.md)
records the Mac and separately opted-in iPhone checks. Ordinary UI tests do not
depend on live X availability.

Logs: `/tmp/later-summary-error-red.log`, `/tmp/later-summary-repair-tests-final.log`,
`/tmp/later-summary-repair-mac.log`, `/tmp/later-summary-repair-mermaid.log`.
The repaired app replaced the installed build after a stopped opaque library backup.
Signature verification and matching executable/debug-library/collector hashes passed;
replacement took 0.28s. The old app and whole library remain in dated local
`pre-summary-repair` rollback copies. No personal library screenshot was taken.
The installed ledger remained at the same attempt count on a later check,
confirming that the persisted billing stop prevents continued backfill attempts.

## Standards

Reviewed the scoped uncommitted repair against `f977c4aa`, using `git diff HEAD --
apps/ReadingList _docs/architecture/system-overview.md
docs/adr/0009-save-reading-content-before-opening.md`, plus its untracked evidence.
No outstanding supported standards findings. The repair reuses the existing
collector/ledger and existing X embed, with no new provider or framework.

## Spec

Reviewed against ADR 0010 and the owner's explicit X-embed amendment to ADR 0009.
No outstanding supported implementation findings. Successful API generation remains
blocked by billing/quota; native X evidence does not establish API title quality,
CloudKit delivery, physical-device behavior, or every X media type.

Review totals: Standards 0; Spec 0. No remaining finding within either axis.

# Summary titles and Mac settings — 2026-09-20

Implements the accepted [ADR 0010](../../../docs/adr/0010-summarize-public-reading-content.md).
The baseline was integrated `master` at `e9eac442`, with remote parity 0/0.
Preexisting `CONTEXT.md`, the accepted ADR, and the implementation prompt were
preserved. No commit, push, publication, or replacement of the installed Mac app
was performed. Tests used isolated stores and a separate iPhone simulator.

## Checks and elapsed times

| Check | Result |
| --- | --- |
| Full package with host WebKit enabled | 13 XCTest + 107 Swift Testing cases passed, zero skipped; 15.44s total, Swift Testing 2.252s |
| Final Mac build | Passed, 3.64s |
| Final iPhone simulator build | Passed, 2.55s |
| Real collector/socket smoke | Passed, 1.17s checks / 1.22s total |
| Real Mac startup over stale socket | Passed, 0.46s checks / 0.54s total |
| Synthetic Keychain round trip | Passed, 0.17s credential checks / 1.48s including collector smoke |
| Native Mac settings/list interactions | Passed; approximately eight minutes initially plus three-minute usage recheck |
| Focused iPhone simulator UI test | Passed, 29.808s test / 33.886s session |
| Architecture Mermaid | Rendered successfully, 2.47s |
| Scoped whitespace check | `git diff --check` passed |

Reproduction commands from the repository root:

```sh
LATER_TEST_WEBKIT=1 bash apps/ReadingList/scripts/build.sh test
bash apps/ReadingList/scripts/build.sh mac
bash apps/ReadingList/scripts/build.sh phone
python3 apps/ReadingList/scripts/collector-smoke.py
python3 apps/ReadingList/scripts/mac-startup-smoke.py /tmp/reading-build/Build/Products/Debug/LaterMac.app
bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
git diff --check
```

Local logs: `/tmp/later-summary-tests-webkit.log`,
`/tmp/later-summary-mac-reviewed.log`, `/tmp/later-summary-phone-reviewed.log`,
`/tmp/later-summary-collector-final.log`, `/tmp/later-summary-startup-final.log`,
and `/tmp/later-summary-mermaid-final.log`. Xcode, WebKit, native sockets and the
Mermaid browser renderer required host-capable execution outside the tool sandbox.

An additional host run used the collector smoke's unique demo root, with generation
paused, to save a synthetic noncredential, observe configured status, kill/restart
the collector, read the configured status again, and remove the item. It verified
zero cost and reservations throughout; no API request ran. The test item was
removed in cleanup. Log: `/tmp/later-summary-keychain-smoke.log`. This proves the
actual collector's Keychain save/read/remove path with its local build identity;
it does not prove a funded API credential or an upgrade's signing access policy.

Focused tests cover public-only bounded requests, prompt isolation, partial and
inaccessible sources, malformed/null/refused/incomplete output, invalid usage
counters, exact URLs, preserved decisions, schema/event round trips, concurrent
reservations through independent SQLite handles, restart deduplication, model/rate
pinning, budget edits, local-month rollover, retained unknown charges, one budgeted
format repair, account changes, owner edits and saved-content revision races.
Representative article and X opinion/allegation fixtures include manually reviewed
reference titles; they validate boundaries and examples, not live model quality.
The full run includes the existing four host-WebKit extraction cases.

The collector smoke now explicitly requests a download: its old viewing-triggered
expectation predated ADR 0009. It also checks settings while account identity
differs, title editing, regeneration preserving owner wording, unread state, and
settings/title persistence across a killed writer. A cancellation unit fixture
was corrected to use one live service writer; its earlier simultaneous old/new
actors could race callbacks into the same synthetic queue. The reopened cache
still verifies persisted cancellation; actual process restart is covered by the
collector smoke.

[Native screenshots and interaction evidence](evidence/2026-09-20-summaries/README.md)
record source-title preservation, exact owner edits, regeneration confirmation,
model/budget save and relaunch, pause/resume, private-text exclusion, empty-key
status, and nonzero/current/per-model/prior-month/unresolved accounting rendering.
The Mac usage rows expose separate accessibility labels and values. After that
native pass, final review preserved sub-cent budget precision on settings reload
and clarified provider retention copy; both targets were rebuilt successfully.

## Standards

Reviewed `git diff HEAD -- apps/ReadingList _docs/architecture/system-overview.md`
plus the in-scope untracked summary implementation, tests, contract and evidence
files, against repository `AGENTS.md`, current ownership patterns, and the
code-review smell baseline. No outstanding supported findings. The change reuses
the collector, transaction envelope, download completion, outbox and transport;
it adds no server, dependency framework, or shared credit-accounting system.

## Spec

Read-only review against the complete accepted ADR found three supported gaps:
Mac settings behind an account gate, an editor that could pick up a changed account
generation, and unavailable titles unable to recover when fresh readable content
arrived. All were fixed and reviewed again. Focused tests cover the service-side
account and revision cases; the editor captures its opening generation. No
outstanding supported implementation findings remain in the reviewed scope.

Review totals after fixes: Standards 0; Spec 0. Neither axis has a remaining finding.

## Remaining verification

No secure API key was available in the environment or Later's host Keychain item,
so no paid request ran. Current official API/model/structured-output/usage/pricing
documentation was checked, but live availability, returned usage shape, real
charges, and actual title fidelity remain unverified. Before rollout, configure a
funded key with a small allowance, generate representative article and X titles,
and compare attribution/uncertainty and ledger costs with source text/provider
usage. Do not treat reference fixtures as generated-model quality evidence.

Native secure-field submission with a funded credential, private-CloudKit title
delivery, signed physical iPhone behavior, and human VoiceOver navigation remain
unverified. Use synthetic
links on both upgraded clients for the cloud check; verify edits and regeneration
converge without changing reading decisions. Unresolved charges are intentionally
retained across restarts/months; this version has no manual reconciliation UI.
See [configuration and accounting contract](SUMMARY-CONTRACT.md) and
[owner setup](OWNER-SETUP.md#configure-summary-titles).

The historical sections below describe earlier builds and installations, not
installation or live proof of this summary feature.

# Reader and categories delivery — 2026-09-19

The owner confirms live Mac collection works after choosing the phone-number
self-conversation rather than the email conversation. This supersedes the earlier
unresolved note below. No number, Messages database, or personal library contents
were inspected for this implementation. All development stores were synthetic;
the four public URLs were explicitly authorized by the owner.

## Deterministic and native evidence

| Check | Result and elapsed time |
| --- | --- |
| Baseline package | 32 tests passed, 3.51s |
| Final package | 13 XCTest plus 63 Swift Testing declarations; three host-WebKit cases skipped in this run. Build 0.27s; Swift tests 0.135s |
| Explicit host-WebKit extraction | All 14 extraction declarations passed; build 3.34s, tests 0.488s |
| Bundled collector / real local socket | Passed in 1.31s: single writer, permissions, account gate, replay, kill/restart, Undo, categories, content-response separation |
| Native Mac build | Passed; final renderer build 4.68s (see local build log for exact invocation) |
| Native iPhone simulator suite | All 12 tests passed; tests 177.99s, build/runner total 217.82s |
| Stronger iPhone cache checks | Both passed again with actual article-text assertions, 68.90s total; screenshots replaced after pixel inspection |
| Mac XCTest | Two runner initialization failures; no case ran. Final failure: timeout enabling automation mode after about 60s (79.30s total) |
| Architecture Mermaid | Rendered successfully |

The package cases cover paragraphs, headings, links, images, short structured
pages, sanitization, redirects, timeouts, errors, body/image/response limits,
cache persistence, interrupted jobs, stale completions, account isolation, and
unchanged reading intent. Category cases cover populated version-1 migration,
write-failure rollback, future-version preservation, legacy wire decoding,
CRUD/replay, exact URL assignments, History/resends, permanent deletion,
offline replay, and concurrent delivery in both orders. Account-session cases
cover delayed replies, A→B→A, and sign-out. Live account switching is not claimed.

Final iPhone tests cover categories (create, assign, filter, History, delete),
reader rendering/scroll/refresh, failed refresh retaining text, unavailable
content, cached relaunch with downloads refused, large text/sheet dismissal,
Open original, Read, Dismiss, Undo, Restore, and search. The first pass was 11/12:
a parent accessibility identifier hid the Retry button's identifier. This was
fixed and the entire final suite passed. Pixel inspection also drove a smaller,
full-width action bar and a wait for actual article text before capture.

Mac manual native checks used a separately identified QA app and short isolated
roots. They verified article rendering, wheel scrolling, loading, cached relaunch,
failed refresh retaining text, unavailable/Retry, category create/rename/assign/
filter/persistence, and Read/Undo/Dismiss/Restore. The window was selected by the
QA bundle and its current window identity. No simultaneous native UI drivers ran.
The desktop-control discovery call stalled for 88 minutes despite a requested
30-second timeout; subsequent interactions worked. Mac XCTest remains unverified.

Pixel review found the collection-status safe-area inset covering the reader
buttons despite their accessibility presence. Both footers now reserve normal
layout space. A targeted window-scoped regression test is included but could not
run because of the Mac automation initialization failure. Full-height WebKit
views forward wheel events to the surrounding reader using AppKit's documented
responder chain; native wheel scrolling then reached the recipe instructions.

## Public-network checks

The actual installed-style native runtime fetched these exact URLs, including
query identity. The extraction-only smoke took 1.94s; app-pane checks were a
separate interactive session around 16:34–16:39 America/Los_Angeles.

| Exact saved URL | Actual Mac app result |
| --- | --- |
| `https://x.com/anshuc/status/2096008086901113339?s=42` | Official live embed rendered author and post. X truncates the long post behind its own Show more link. |
| `https://x.com/joedevon/status/2095996826596024745?s=42` | Official live embed rendered author, post, and quoted-link card. |
| `https://westseattleblog.com/event/dachshund-walk-on-alki/?instance_id=775218` | Local article rendered description, September 5 date, 10 AM time, Alki Statue of Liberty Plaza/address, and free admission; no site navigation/comments/sidebar. |
| `https://eatthegains.com/wprm_print/taco-bowls` | Local article rendered inline photo, times/servings, three ingredient groups, and four instruction steps. |

The two tweets also rendered in a separate isolated official-WebKit probe
(46.76s). Tweets remain remote embeds, not locally extracted or offline text.
No public example failed in the final app run. Login-required and unavailable
behavior was tested with synthetic fixtures; access controls were not bypassed.
No full third-party article was committed as a test fixture. Screenshots are
validation evidence, not automated fixture inputs.

## Rendered evidence

[Mac reader](evidence/2026-09-19-reader/mac-reader.png) ·
[Mac failed refresh](evidence/2026-09-19-reader/mac-refresh-failure.png) ·
[Mac unavailable](evidence/2026-09-19-reader/mac-unavailable.png) ·
[First X post](evidence/2026-09-19-reader/mac-x-first.png) ·
[Second X post](evidence/2026-09-19-reader/mac-x-second.png) ·
[Short event](evidence/2026-09-19-reader/mac-event.png) ·
[Recipe ingredients](evidence/2026-09-19-reader/mac-recipe-ingredients.png) ·
[Recipe instructions](evidence/2026-09-19-reader/mac-recipe-instructions.png).

[iPhone reader](evidence/2026-09-19-reader/iphone-ready.png) ·
[Scrolled article](evidence/2026-09-19-reader/iphone-scrolled.png) ·
[Cached relaunch](evidence/2026-09-19-reader/iphone-cached-relaunch.png) ·
[Failed refresh](evidence/2026-09-19-reader/iphone-refresh-failure.png) ·
[Unavailable](evidence/2026-09-19-reader/iphone-unavailable.png) ·
[Category manager](evidence/2026-09-19-reader/iphone-categories-manager.png) ·
[Assigned category](evidence/2026-09-19-reader/iphone-category-assigned.png) ·
[Category in History](evidence/2026-09-19-reader/iphone-category-history.png) ·
[Largest text](evidence/2026-09-19-reader/iphone-large-text-detail.png).

Screenshots contain synthetic libraries or the four authorized public links.
All listed images were inspected as pixels. The largest accessibility size uses
stacked actions and requires scrolling through the expanded header. Full
VoiceOver navigation and a physical iPhone were not exercised.

## Local installation

Updated `/Users/kvams/Applications/LaterMac.app` on 2026-09-19 at 16:51
America/Los_Angeles. Replacement took 0.30s. The app executable, debug library,
and collector match the verified build byte-for-byte, and strict deep signature
verification passes. The collector was restarted directly after replacement;
it accepts the existing mode-0600 local socket. Verification sent no request
and read no library payload. Registration and Messages permissions were unchanged.

The stopped library was copied opaquely to a mode-0700 local recovery directory;
no database was decoded or printed. Existing data stays at `LaterLocal`:

- Prior app: `/Users/kvams/Applications/LaterMac.pre-reader-20260919T165153.app`
- Recovery data: `/Users/kvams/Library/Application Support/LaterLocal.pre-reader-20260919T165153`

These are local rollback copies, not another active library. Do not run the old
app against the migrated current store. The normal app was reopened and task-owned
synthetic collectors were stopped. Owner-live collection after this update was
not inspected; the earlier owner-confirmed working selection remains the source
of live-collection evidence.

## Recovery and evidence boundaries

The migration retains events, receipts, checkpoints, selected conversation,
pending sync work, and decisions. Content stays in separate per-account local
SQLite caches; no body enters CloudKit or ordinary snapshots. Failed refreshes
retain their last usable body; interrupted loads become retryable after restart.
See [ADR-0006](../../../docs/adr/0006-cache-reading-content-locally.md),
[ADR-0007](../../../docs/adr/0007-sync-manual-reading-categories.md), and the
[owner guide](OWNER-SETUP.md) for limits, eviction, conflict, and recovery rules.
Public DNS preflight is not connection pinning; DNS rebinding remains a stated
limitation. General extraction may omit complex dynamic or access-controlled
content. No paid API, backend service, unbundled Node/Python runtime, publication,
or live CloudKit provisioning was added.

CloudKit convergence/account boundaries have deterministic fixture evidence only.
Physical-device signing, live private CloudKit delivery, and owner-live collection
revalidation remain external checks. The owner's earlier successful phone-number
collection is owner-confirmed evidence, not an agent inspection. Upgrade all
clients before synchronizing category schema 2. Historical evidence below applies
to its dated implementation, not automatically to the new reader.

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

## Non-link texts (2026-09-19)

Synthetic-only validation for the local text extension:

- Shared core: 69 tests passed (latest build 2.56s; test execution 0.175s).
  New coverage checks physical-line/Unicode splitting, plain/keyed/legacy bodies,
  link exclusion and retryable unknown encodings, full-window replay/backfill,
  intentionally resent GUIDs, independent decisions/undo/restore, restart,
  v1/v2 envelope preservation, actual service action routing and selected-chat
  exclusion. Existing link/category/content/account/sync tests also pass.
- Cloud-zone recreation against a fake transport uploads only link events and
  preserves local text records/decisions. No live CloudKit was contacted.
- Real embedded collector/socket smoke passed in 1.18s with disposable demo data:
  permissions, account gate, one writer, text and link action replay, crash/restart,
  undo, content isolation, categories and failure preservation.
- Architecture Mermaid rendering passed with host browser access; the restricted
  shell could not launch its renderer. `git diff --check` passed.
- Final native Mac/iPhone builds succeeded. Two focused iPhone XCUI tests passed
  in 48.3s, covering both sections, viewing without implicit read, independent
  actions, undo, history, restore, search and empty sections. Mac and iPhone PNGs
  were inspected; see [native evidence](evidence/2026-09-20-texts/README.md).
  Mac XCUI could not initialize, so Mac visuals used a targeted synthetic-window
  capture and protocol-driven state setup, not automated clicks. The existing
  iOS Undo banner covers bottom search while visible; search was verified after
  closing Undo. Initial harness failures and exact native timings are retained
  in the evidence README.

No personal Messages bodies, production account store, signed CloudKit payload,
physical iPhone, or background installation was used for these checks. Owner
checks and the unapproved sync expansion are in TEXT-COLLECTION.md and
TEXT-SYNC-PROPOSAL.md. The code and generated project are uncommitted.

## Installed collector recovery (2026-09-19)

The reported unavailable collector was reproduced on the installed Mac app:
no collector process, a refusing local socket, and a registered launchd job with
repeated `EX_CONFIG` failures. Re-registering with the supported asynchronous
SMAppService API exposed a code-signing launch-constraint violation. Both app and
helper were ad-hoc signed; no Apple-issued signing identity was available.

The signing-aware fix was built, signature-checked, installed with a local
rollback copy of the prior app and store, and relaunched. The app removed only
its failing ad-hoc login job and started its embedded collector through the
existing direct local path. A valid snapshot request succeeded in 0.02s; the
safe boolean checks reported no service error and a retained conversation
selection. No item contents, URLs, source identifiers, or raw Messages were
printed or saved as evidence. Collection itself reported an access error;
owner reauthorization of Full Disk Access remains required.

A real native-client synthetic startup check passed in 0.36s with an orphaned
socket and seven demo items. It exercises client-to-collector startup separately
from the existing collector-process smoke. No unit fixture simulates OS signing
or claims to prove login/background operation. The live installed recovery is
the observed unavailable-to-available result; signed login recovery is unproven.


### Direct unread navigation correction (2026-09-20 UTC)

Unread Links and Unread Texts now have separate Mac sidebar destinations with
counts, and separate iPhone view-menu destinations. Texts cannot be buried under
a large link list; entering Texts clears link-category filters. Mac uses native
NavigationLink rows with an explicit single-selection binding. Only filtered
items can appear in the detail pane.

- Core: 69 tests passed (0.18s test execution; incremental build additional).
- Mac build passed; direct synthetic Accessibility navigation and both rendered
  destinations verified. Stale collector socket startup passed in 1.4s.
- iPhone: two focused synthetic UI tests passed in 67.9s, covering navigation,
  independent decisions, undo, history, restore, search and empty destinations.
- “Awaiting decoding” now reads “not fully decoded (retried each collection)”.
  The count describes failures from the last scan, not an unstarted queue.
  Retry cadence and limits are documented in TEXT-COLLECTION.md.

See the updated [screenshots and exact evidence](evidence/2026-09-20-texts/README.md).
Messages format compatibility, signed CloudKit and physical iPhone checks remain
owner-run; text-content synchronization remains unimplemented and unapproved.

The rebuilt Mac app was installed and reopened in 1.45s, with the prior app
kept under `~/Library/Application Support/LaterBackups/20260919-204447-navigation`.
Aggregate checks confirmed 266 unread links, one dismissed link, and 113 unread
texts; every existing item/occurrence decision was preserved. The local socket
responded without a service error and retained the selected conversation. The
new ad-hoc build reports a Messages permission failure, so the owner must
reauthorize Full Disk Access before fresh collection. No personal bodies, URLs,
or source identifiers were printed or saved as validation fixtures.


## Manual creation and long-form notes (2026-09-20 UTC)

- Core: 73 tests passed in 0.43s test execution, including manual-item replay,
  intentional repeated URLs/texts, preserved existing decisions and notes,
  multiline/long-form storage, save conflicts, clearing, restart, account gates,
  note-free snapshots and fake cloud zone recovery without note uploads.
- iPhone: two native synthetic UI tests passed in 105.6s. Create both item kinds,
  save/edit/cancel paragraph notes, one-item manual multiline text, and the prior
  independent imported-text actions all passed. Final account-generation guards
  and URL-label cleanup were compiled separately after that passing UI run.
- Mac: native Accessibility form entry created a link with notes, edited and saved
  its paragraphs, and created a two-paragraph text as one unread item with notes.
  The existing local service confirmed those synthetic values without changing
  their unread state. Captures were inspected. Final Mac/iPhone builds passed.
- Notes use the existing local map; no migration or sync payload expansion.
  Imported text collection, existing link decisions and categories are unchanged.

See [manual-item behavior/privacy](MANUAL-ITEMS.md) and
[native evidence](evidence/2026-09-20-notes/README.md). No commits or pushes.
Owner-only Messages permission, provisioned CloudKit and physical iPhone checks
remain separate; creation and notes do not depend on Messages permission.
