# SQLite inbox validation record

## Review 10 follow-through — 2026-09-07

Implemented and tested locally against `master` at `9683db0`. This section covers
the subsequent web/iPhone review feature; the original app validation below remains
historical.

| Check | Result |
| --- | --- |
| Repository aggregate | 226 tests plus 7 loopback HTTP tests passed; total command 13.3s. |
| Swift Core | 21 tests passed, including 8 ReviewSession tests for finite selection, actual durable outbox receipts/restart, conflicts, navigation and Undo races. |
| Review browser | 12 scenarios passed in 1.4s: bounded oldest-first queue independent of filters, exact target, delayed receipt, lost receipt retry, stale detail/editor recovery, conflict reload, revision-safe Undo, overlapping Undo, keyboard guard, Skip and explicit completion. |
| Existing browser flow | Completed marker `passed:true`, 2.2s, including capture retry, editor conflicts, mobile lifecycle and synthetic publication receipts. |
| iPhone Review UI | Final 3 XCTest cases passed in 54.2s (76.8s Xcode session), covering cap/order, Skip, no refill, queued classification/relaunch and saved link cards. Screenshots inspected. |
| Existing iPhone UI | Capture persistence and navigation cases passed 2/2 in 48.1s (71.1s Xcode session). |
| Build/static | iOS simulator build (including Watch companion), JS syntax, Mermaid rendering and whitespace validation passed. |

Browser screenshots: `output/playwright/inbox-review-desktop.png` and
`output/playwright/inbox-review-mobile.png`. Native screenshots are XCTest
attachments in the local result bundle. Tests use temporary SQLite or dedicated
DEBUG demo files. They do not prove physical-device Tailscale delivery, TLS,
background receipt timing, or live service deployment. The feature is not activated
against the personal inbox as part of these checks. Remote metadata/images remain
deferred; link cards render saved content without a network preview fetch.

## Original inbox implementation

Verified 2026-09-06/07 in isolated branch `codex/sqlite-inbox-app` at
`/private/tmp/dotfiles-sqlite-inbox`, based on `9ad95bb`. The exact untracked plan
was copied from the primary checkout and compared before implementation. The primary
checkout's unrelated Codex config edit and original untracked plan remain untouched.

## Automated evidence

| Check | Result |
| --- | --- |
| Baseline importer + shortlist | 49 + 11 tests passed, 0.39s combined. |
| Inbox storage | 15 tests passed, including concurrent duplicate captures, stale edits, atomic rollback, corrupt/newer-schema rejection, backup/restore parity, and abrupt-process recovery. |
| Migration | 9 tests passed: dry-run no-write, full receipt coverage with selected content, preserved local edits, source drift, pagination/labels, canonical identity, receipt association conflicts. |
| Promotion | 21 tests passed: frozen drafts, concurrent confirmations, pre-send versus uncertain failures, marker reconciliation, receipt commit failure, and restored-ledger replay protection. |
| Local review | 1 integration test passed: cancel/dry run no DB creation, committed local capture, duplicate suppression, dismissal-content exclusion. Existing importer suite remains 49 passing. |
| CLI/setup contracts | 4 tests passed: host activation gate, stable capture receipt, backup/export/restore, explicit hold release, reviewable login plist, killed-batch rollback. |
| Shortlist | 15 tests passed: public-only payload, ephemeral model IDs, canonical URL query exclusion, persisted UUID receipts, all-state mapping and locked translation. |
| Real loopback HTTP and normal CLI restart | 6 tests passed in 2.35s, including Host/identity/Origin/CSRF checks, fixed routes/headers, malformed/oversized bodies, stale edits, capture deduplication and persistence across real foreground app process restarts. |
| Repository aggregate | 223 tests + the then-current 5 HTTP tests + 51 shell-guard checks passed in 10.6s. The subsequent sixth HTTP test passed in the focused six-test run. |
| Browser | Completed marker `passed:true`, 1814ms; desktop 1365×900 and mobile 390×844. |
| Static | Python/source checks, launcher shell syntax/ShellCheck, JS syntax, Mermaid rendering, and whitespace validation passed. |

Aggregate command:

```bash
IMESSAGE_TODO_APP_PYTHON=/private/tmp/inbox-app-venv/bin/python python3 -B _scripts/check.py
```

Validation ran with Python 3.14.5 on this Mac; a separate Python 3.11 matrix was not run.
The temporary runtime was installed from the hash-locked requirements. App HTTP and
Mermaid checks needed exact-command host execution because the managed sandbox blocks
loopback listeners and Chromium launch. These checks ran successfully after that narrow
rerun; no skipped check is counted as a pass. The unrelated Blender submodule is not
initialized in this worktree; its host integration remains outside this change.

## Browser evidence

The tracked `_scripts/test-imessage-todo-browser.js` uses the disposable
`_scripts/imessage-todo-app-fixture.py` server and a test-only proxy for the reserved
`https://inbox.fixture.test` origin. It sends synthetic identity headers to the normal
access boundary. It never contacts Messages, GitHub, Tailscale, or a personal database.

Verified in a real Chromium browser:

- Hostile title renders as ordinary text.
- A local POST commits but its response is dropped; retry uses the same UUID and exact
  payload. Newer edits typed after the failed receipt survive as unsaved changes.
- A second simulated device changes the revision; stale save fails and retains the draft.
- Slow selection freezes the previous editor so late responses cannot discard new text.
- Mobile list/detail/back, add/edit, complete, archive, search retained items and reopen.
- No horizontal overflow at 390px; touch-sized controls. Rendered screenshots inspected.
- Repository changes clear prior publication confirmation; exact draft and labels shown.
- Successful receipt remains discoverable after reload.
- Synthetic remote create with lost response stays needs-reconciliation; reload and
  explicit retry find the marker and record the original receipt.
- App uses no localStorage/sessionStorage. Expected test console failures are the
  intentionally dropped response and HTTP409 stale save; runtime loss during fixture
  restarts also produces expected connection-loss entries.

Screenshots: `output/playwright/inbox-desktop.png` and `inbox-mobile.png` (local ignored
artifacts). Full automation instructions are in the operations runbook.

## Independent review and resolved findings

Astra/High independently reviewed every contributed scope, with no outstanding
material finding after fixes. The lead inspected and integrated every contribution.
Review-driven changes include staged restore quarantine/hold before replacement,
independent preserved database copies, post-success backup receipts, canonical migration
identities/links and association conflicts, local shortlist receipt/privacy fixes, and
browser dirty-state/retry handling. The lead retained architecture, schema, shared entry
points, integration, acceptance, and delivery. Delegation stayed one level deep with
exclusive file ownership and at most three concurrent subagents.

## Pending operator evidence

These remain unverified: real selected Messages/FDA behavior, personal backlog import
and sample reconciliation, live tailnet identity/device policy and HTTPS route, LaunchAgent
activation/login/sleep-wake behavior, actual iPhone Safari touch/keyboard/cellular use,
live GitHub publication/retry, encrypted off-device backup, and daily workflow cutover.
The [operations runbook](imessage-todo-inbox-operations.md) contains exact setup,
migration, restore, rollback, stop/go, and device smoke steps. No personal-data or remote
operation was executed during implementation.
