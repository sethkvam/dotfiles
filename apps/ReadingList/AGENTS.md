# Later validation

Choose checks from changed behavior and its callers; combine rows when a change
crosses boundaries. Commands below run from the repository root.

| Changed behavior | Default validation |
| --- | --- |
| Mac-only layout or controls | `bash apps/ReadingList/scripts/build.sh mac` and focused native Mac inspection/interactions |
| Shared UI | Mac and `bash apps/ReadingList/scripts/build.sh phone` builds, then affected interactions on each platform |
| Core logic or persistence, including account isolation, ingestion, sync, reading decisions, summary accounting | Focused core tests while iterating; full `bash apps/ReadingList/scripts/build.sh test` once at completion |
| Collector or startup | Mac build and the relevant existing collector/startup process checks listed below |
| Extraction or WebKit | Relevant extraction tests; enable host WebKit with `LATER_TEST_WEBKIT=1` when affected |
| Documentation | Relevant document/link checks; app validation when executable behavior is affected |
| Architecture relationships | Existing `bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md` check |

## Iterate and finish

Forward Swift test arguments through the existing command, for example:

```sh
bash apps/ReadingList/scripts/build.sh test --filter 'ContentExtractionTests/redirectToPrivateAddressNeverRequestsThatAddress'
LATER_TEST_WEBKIT=1 bash apps/ReadingList/scripts/build.sh test --filter ContentExtractionTests
```

Use focused checks during iteration and the appropriate broader checks once at
completion. Keep a task-local record of each command/scope, result, relevant code
state, and later edits that could invalidate it. Repeat passing checks when those
edits affect the result, a failure remains unresolved, or new evidence raises a
specific concern. Choose checks directly; keep result tracking in the task.

`build.sh` defaults to Mac and preserves its build destinations, caches, and signing
settings. Each invocation captures complete stdout/stderr in a unique private
temporary directory and prints the check name, exit status, elapsed whole seconds,
and absolute log path. Success is compact; failure shows at most 40 diagnostic
lines (500 characters each), falling back to the last 40 lines. Inspect the local
log for test counts/skips and deeper diagnostics; a successful command alone does
not establish that the intended tests ran. Log initialization failure stops the
check before execution. For other major checks, source
`apps/ReadingList/scripts/check-log.sh` and call
`later_check 'check name' command argument...` to use the same logging.

After automation infrastructure fails, retry only for a concrete environment
change or a bounded transient-failure hypothesis. Mac XCTest works on the host;
Codex's sandbox can block `com.apple.testmanagerd.control` with “Sandbox restriction”.
Run focused Mac UI tests through narrowly approved host execution, or local
Terminal/Xcode, following the [Mac XCTest workflow](docs/VALIDATION.md#mac-xctest-execution-workflow).
Set `DEVELOPER_DIR` to full Xcode and let the operator approve any macOS XCTest
authorization prompt interactively. Changing to approved host execution is a
concrete retry condition; repeating the same sandboxed failure is not. Keep app
source and security settings unchanged for this execution-boundary repair.
If host execution is unavailable, use available native inspection/interactions
and report the affected XCTest cases as unverified. Report only the cases that
actually ran; a focused pass does not verify the full suite. A build alone proves
compilation, not rendered behavior.

Final reports state the checks performed, elapsed times, results, and material
omissions with reasons. Read [validation evidence](docs/VALIDATION.md) for a
relevant historical failure or process-check detail, rather than as a blanket
checklist. For collector/startup checks, the existing commands are:

```sh
python3 apps/ReadingList/scripts/collector-smoke.py
python3 apps/ReadingList/scripts/mac-startup-smoke.py /tmp/reading-build/Build/Products/Debug/LaterMac.app
```

## Privacy and semantics

Routine validation uses synthetic disposable stores. Live-provider, personal
Messages, CloudKit, and physical-device checks are separate evidence requiring
their own scope and authorization. Keep private text, notes, and credentials out
of logs and fixtures. Preserve the selected self-conversation boundary, Mac-local
text/notes, and explicit reading decisions: opening, fetching, or refreshing never
marks an item read. Retain existing regression and process smoke coverage.
