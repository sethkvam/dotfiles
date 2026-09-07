# Cross-platform integration verification

Verified 2026-09-07 in `/Users/kvams/.dotfiles`, on branch
`codex/inbox-review-10`, against baseline `52eaf56`. Changes remain uncommitted.
The pre-existing `STOWED/agents/.codex/config.toml` edit was excluded. The scaffold
reference was read only. No personal inbox, Messages, external publication,
Tailscale configuration, LaunchAgent activation, or capture cutover was exercised.

## Delivered behavior

- Shared phone/Mac views under `UI/`, with existing Core and app model reused by
  the new sandboxed native `InboxMac` target. The Python host remains authoritative.
- Five-second foreground refresh after each completed cycle, serialized with
  durable delivery. Cancellation preserves uncertain action UUIDs; later reads
  accept current server truth even when an operator restore lowers item revisions.
- Browser refresh preserves focused/dirty editors, uncertain captures, Review 10,
  and publication drafts. Receipt protection orders requests, not item revisions.
- Watch remains an iPhone relay client. Receipts acknowledge the original commit;
  authoritative phone snapshots own the watch's visible items. Replayed old
  receipts cannot replace a later restored snapshot.
- Review sheets are presented by session identity. First presentation has initialized
  content; closing retains progress; starting another review supplies a new session.

## Automated evidence

| Check | Result |
| --- | --- |
| Baseline storage | 18 tests passed, 0.71s wall time. |
| Baseline Swift | 21 tests passed, 10.74s including build. |
| Final Swift regression | 31 tests executed successfully; opt-in HTTP suite explicitly skipped by ordinary Swift test. The runner reports 32 including that skipped case. Includes ten new synchronization/lifecycle cases. |
| Native HTTP integration | Initial and restart phases passed, 8.62s total in the final run. Actual Swift `InboxClient`, `InboxSynchronizer`, and `ForegroundRefresh` exercised against temporary FastAPI/SQLite. |
| One-command app checks | `apps/Inbox/scripts/check.sh` passed in 27s. The later expanded native HTTP case passed separately as above. |
| Repository regression | 226 tests, 7 HTTP tests, and 51 shell checks passed; 13.64s wall time. |
| Browser refresh | 12 scenarios passed in 17.084s, including real external edits, focused/dirty drafts, pending review save, frozen publication preview, lost capture response, and lower restored revisions. |
| Existing browser review | 12 scenarios passed in 1.226s. |
| Existing desktop/mobile browser | Passed in 2.507s, including capture retry, conflict, navigation, and synthetic promotion reconciliation. |
| Mac build | Locally signed `InboxMac` built in 11s after the final UI repair. |
| All-platform build helper | Final `build.sh all` passed in 33s: iPhone 21s, watch 10s, cached Mac 2s. |
| iPhone UI | Browse/detail/edit/search and queued capture passed (2 tests). Corrected Review rerun passed 3/3 in 88.092s XCTest time, about 113s with build/launch. |
| Watch UI | 4/4 passed in 79.0s. |
| Static | JavaScript syntax, shell syntax/ShellCheck, deterministic project regeneration, Mermaid rendering, and `git diff --check` passed. |

Swift synchronization tests cover cancellation/restart, multiple active scene
callers, serialization, a queued action arriving during delivery, lost receipts,
failed local persistence, stale revisions, immutable review drafts, and replayed
relay acknowledgments. The real HTTP test additionally verifies fresh CSRF after
server restart, exactly one captured item after a lost response/retry, conflict
rejection, frozen edit receipt replay, and another client's edit appearing through
the foreground loop. The fixture shortens only the native polling pause to 25ms;
the browser test also exercises the normal five-second timer.

The HTTP adapter exists only in the test target. It forwards the real client
requests to loopback and supplies a synthetic proxy identity. It does not validate
production HTTPS or Tailscale. Browser restore cases inject lower-revision HTTP
responses and visibility cases dispatch DOM events; they are not live backup
restore or operating-system suspension proof.

## Native visual inspection

The lead inspected the running locally signed Mac app through screenshots and
accessibility state using `--review-demo`. Verified list/detail navigation,
editor and connection forms, first Review 10 presentation, skip progression,
synthetic capture, queued acknowledgment wording, and retained capture after app
restart. The app was closed after inspection.

Two UI issues found during verification were repaired: empty first Review sheet
(also reproduced by iPhone XCTest) and cramped Mac form labels. Item-driven sheet
presentation and macOS grouped forms resolved them. Corrected Mac screenshots
showed readable labels and full review content. The device verifier inspected
iPhone review waiting/completion screenshots for clipping and overlap.

Dedicated simulator evidence:

- iPhone: `D3EB065E-7489-4E8D-B0D9-C372804F991E`, iOS 26.5.
- Watch: `0503EBBD-14A0-4D88-9D95-5A1694C1740D`, watchOS 26.5.
- Corrected phone review result:
  `/private/tmp/inbox-scaffold-device-iphone-review-results-20260907e.xcresult`.
- Phone screenshots and manifest:
  `/private/tmp/inbox-scaffold-device-iphone-review-attachments-20260907/`.
- Watch result:
  `/private/tmp/inbox-scaffold-device-watch-results-20260907.xcresult`.
- Browser screenshot: `output/playwright/inbox-refresh.png` (ignored artifact).

These artifacts are local and temporary. An intermediate phone run reproduced the
review bug; a subsequent command selected zero tests and was inconclusive. Neither
was counted as a pass; the corrected three-test run supplied acceptance evidence.

## Repeat commands

Run from the repository root with Xcode installed. Use the explicitly installed
hash-locked app runtime; normal builds/checks do not install dependencies.

```bash
IMESSAGE_TODO_APP_PYTHON=/path/to/inbox-app-venv/bin/python \
  bash apps/Inbox/scripts/check.sh
INBOX_BUILD_ROOT=/tmp/inbox-apple-build bash apps/Inbox/scripts/build.sh all
open /tmp/inbox-apple-build/mac/Build/Products/Debug/InboxMac.app --args --demo

# Choose an available dedicated simulator; existing tests select synthetic modes.
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/Inbox/Inbox.xcodeproj -scheme Inbox \
  -destination 'platform=iOS Simulator,id=D3EB065E-7489-4E8D-B0D9-C372804F991E' \
  -derivedDataPath /tmp/inbox-phone-tests CODE_SIGNING_ALLOWED=NO test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project apps/Inbox/Inbox.xcodeproj -scheme InboxWatch \
  -destination 'platform=watchOS Simulator,id=0503EBBD-14A0-4D88-9D95-5A1694C1740D' \
  -derivedDataPath /tmp/inbox-watch-tests CODE_SIGNING_ALLOWED=NO test

# Separate terminal: start the disposable refresh fixture.
/path/to/inbox-app-venv/bin/python -B _scripts/imessage-todo-app-fixture.py --port 18768
# Then use the existing Playwright CLI in another terminal.
playwright-cli -s=inbox-refresh open about:blank --headed
playwright-cli -s=inbox-refresh run-code --filename _scripts/test-imessage-todo-refresh-browser.js
playwright-cli -s=inbox-refresh eval 'window.__inboxRefreshResult'
playwright-cli -s=inbox-refresh close

bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md
git diff --check
```

The existing browser suites use separate documented fixtures on 18766 and 18767.
Stop each fixture with Ctrl-C when done. This run used
`/private/tmp/inbox-app-venv/bin/python` and an already-cached Playwright CLI; exact
host execution was needed for loopback, Chromium, and Xcode services because the
managed tool sandbox blocked them.

## Standards

Independent read-only review of scoped changes against repository guidance and
the code-review smell baseline found no remaining supported standards issues.
The follow-up review also accepted the final item-driven sheet repair.

## Spec

Independent review found one P2 issue: assigning fresh timestamps to old watch
receipt replays could replace a newer restored list. The final acknowledgment-only
watch receipt path and regression test resolved it. No supported spec findings
remain. Additional UI issues found at runtime are described above.

Standards: 0 remaining findings. Spec: 1 resolved P2, 0 remaining findings.

## Operator and evidence limits

No schema migration is needed. Adopt the source using the existing operator
installation process; retain the existing configured host, private HTTPS origin,
and database. A new Mac client connects through that origin. Review the
[operations runbook](../../_docs/imessage-todo-inbox-operations.md) before any live
activation, migration, or recovery.

Physical paired-device WatchConnectivity, delayed background transfers, cellular
Tailscale/TLS access, real dictation/haptics, VoiceOver and large text settings,
distribution signing/notarization, and everyday host sleep/wake remain operator
checks. Simulator/demo and synthetic loopback passes do not establish them.
Foreground polling has no background delivery guarantee.

After server restore, stop and reconcile writers/device queues before resuming.
Open editors/reviews deliberately retain their original revisions; after
reconciliation, relaunch to create a review from the restored baseline. The
publication hold is not automatic edit/capture quarantine. Preserve pending device
state before downgrading or removing any app; do not reset queues to recover.
