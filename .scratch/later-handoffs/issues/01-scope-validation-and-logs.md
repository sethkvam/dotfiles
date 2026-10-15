# 01: Scope Later validation and keep build logs concise

Category: enhancement
Status: ready-for-agent
State: closed
Owner: sethkvam/later
Blocked by: None recorded; confirm during triage.
Legacy ID: GH#23

**What to build:** Scope Later validation and keep build logs concise.

## Imported scope and acceptance criteria

Implementation belongs to `sethkvam/later`; this import preserves a handoff and does not authorize editing Later through the dotfiles checkout.

## Problem Statement

Later development can spend unnecessary agent context and developer time on repeated broad validation, verbose command output, repeated investigation, and retries of unavailable UI automation. The owner wants checks proportional to the changed behavior while retaining confidence in persistence, account isolation, ingestion, synchronization, reading decisions, and summary accounting.

Recorded validation shows that the core suite can complete in about three seconds, while simulator sessions and failed Mac automation startup can take much longer. These are historical observations, not a token-usage audit or proof that every earlier check was unnecessary.

## Solution

Introduce concise Later-specific agent guidance and a small extension to the existing build-command interface. Select checks by affected behavior, run focused checks while iterating, and run the appropriate broader checks once at completion. Capture complete command logs locally while returning concise results and bounded failure diagnostics.

Keep the workflow understandable to a small team. Agents choose validation using changed behavior and callers; there is no automatic dependency classifier or persistent result cache.

## User Stories

1. As the owner, I want checks proportional to each change, so that routine edits consume less development time and agent context.
2. As an implementing agent, I want a concise validation matrix, so that I can choose checks without rereading historical evidence.
3. As an implementing agent, I want to filter core tests, so that iteration focuses on affected behavior.
4. As a maintainer, I want a full core run after core changes are complete, so that focused iteration does not miss regressions elsewhere.
5. As a maintainer, I want Mac-only presentation changes checked in the native Mac app, so that their actual rendered behavior is verified.
6. As a maintainer, I want shared UI changes built and checked on both platforms, so that platform differences remain visible.
7. As a maintainer, I want collector and startup changes checked through existing process smoke tests, so that process boundaries remain covered.
8. As a maintainer, I want relevant WebKit checks enabled for extraction changes, so that extraction behavior is verified in its real execution environment.
9. As an implementing agent, I want successful output summarized, so that routine logs do not fill the task context.
10. As an implementing agent, I want bounded failure diagnostics and a full local log, so that I can investigate without losing evidence.
11. As an implementing agent, I want command exit statuses preserved, so that logging cannot turn failed validation into apparent success.
12. As the owner, I want elapsed time reported for each major check, so that expensive validation is identifiable.
13. As a maintainer, I want separate logs for each invocation, so that concurrent or repeated checks do not overwrite evidence.
14. As an implementing agent, I want to record which later edits invalidate a passing check, so that I rerun checks for a concrete reason.
15. As the owner, I want unavailable automation reported honestly, so that infrastructure failures are not mistaken for passing UI tests.
16. As a maintainer, I want retries tied to an environment change or a specific transient-failure hypothesis, so that identical failures do not repeat without new evidence.
17. As the owner, I want final reports to state checks performed and material omissions, so that I understand the evidence behind completion.
18. As the owner, I want synthetic validation to preserve Later's privacy boundaries, so that improving tooling does not expose personal reading data or credentials.

## Implementation Decisions

- Add short app-specific agent instructions describing the validation matrix, iteration policy, retry policy, logging behavior, and final reporting expectations.
- Extend the existing build-command interface rather than introducing a framework or separate orchestration system. Preserve existing Mac, phone, and test modes and their current destinations, cache configuration, and signing behavior.
- Forward additional arguments in test mode as separate arguments to the existing Swift test invocation, allowing focused test filters. Preserve existing no-argument behavior.
- Use a small shared logging helper at the command boundary. It must not evaluate reconstructed command strings.
- Create unique temporary local log locations for each invocation. Capture complete standard output and standard error, preserve the underlying exit status, and report the check name, status, elapsed time, and absolute log path.
- Successful checks emit a compact result rather than full command output. Failed checks emit a bounded diagnostic excerpt. When recognizable diagnostics are absent, provide a bounded fallback excerpt and the complete log path.
- If logging cannot initialize, fail clearly before executing the check.
- Keep check records in the task: command/scope, result, relevant code state, and subsequent edits that could invalidate the result. Do not build persistent caching or automatic invalidation infrastructure.
- Use the following defaults, combining rows when a change crosses boundaries:

| Changed behavior | Default validation |
| --- | --- |
| Mac-only layout or controls | Mac build and focused native inspection |
| Shared UI | Mac and iPhone builds and affected interactions on each |
| Core logic or persistence | Focused tests during iteration; full core suite at completion |
| Collector or startup | Mac build and relevant existing process smoke checks |
| Extraction or WebKit | Relevant extraction tests, enabling host WebKit where needed |
| Documentation | Relevant document checks; app validation only when executable behavior is affected |
| Architecture relationships | Existing Mermaid validation |

- Repeat passing checks when subsequent changes can affect their result, a failure remains unresolved, or new evidence raises a specific concern.
- After automation infrastructure fails, retry only for a concrete environmental change or bounded transient-failure hypothesis. For the known Mac automation-mode timeout, use available native inspection and interaction tools and report XCTest execution as unverified.
- Preserve existing privacy and reading semantics. Routine checks use synthetic disposable stores. Live-provider, personal Messages, CloudKit, and physical-device checks remain distinct evidence and are not introduced as blanket gates.
- Update the repository architecture overview only if implementation changes documented validation relationships, following existing repository rules.

## Testing Decisions

- Validate observable command behavior: focused-test arguments reach Swift tooling correctly, failures retain their exit status, full logs remain available, and displayed results stay concise with elapsed time and useful diagnostics.
- Choose the smallest meaningful verification using existing repository tooling. No new test seam or dedicated fake-command harness is required.
- Run one real focused Later core test to verify the updated command interface integrates with Swift tooling.
- Review the written policy against representative Mac-only, shared-UI, persistence, and documentation changes; do not create an automated classifier to test prose.
- Preserve existing Later regression tests and process smoke checks. No live provider calls, personal reading-list access, or app installation is needed to validate this tooling.

## Out of Scope

- Deleting existing application regression tests or weakening privacy, migration, sync, or accounting coverage.
- Jev integration, AI category suggestions, summary-provider changes, or model selection changes.
- Automatic test selection from Git diffs, persistent validation caches, a test scheduler, or new CI/release gates.
- Repairing the Mac XCTest automation environment.
- Changing app behavior, installing a build, or accessing the owner's personal reading data.
- A retrospective token accounting audit or a guaranteed savings percentage.
- Broad rewrites of global agent guidance or historical validation records.

## Further Notes

Success means agents can run focused checks through the established command interface, receive compact actionable results with complete local evidence, and explain why each check was selected or omitted. The policy should reduce avoidable work without making validation more complicated than the application changes it supports.

Historical timings motivate prioritization but do not establish current performance. Runtime, model-token usage, API cost, and subscription usage are separate measurements.

## Source

- [Original GitHub issue #23](https://github.com/sethkvam/dotfiles/issues/23).
- Original labels: ready-for-agent. Original state: open; reason: none.
- Created: 2026-09-21T21:41:25Z. Updated: 2026-09-21T21:41:25Z. Closed: not closed.
- Original metadata and body preserved in the migration source snapshot.

## Comments

2026-10-15: Closed. Implemented in Later as `c12dda0` "Add unified validation logging workflow" (2026-09-21). Later's `AGENTS.md` carries the validation matrix, per-invocation logs via `scripts/check-log.sh` / `later_check`, exit-status preservation, and elapsed-time reporting. Reconciled through [issue 05](05-reconcile-validation-handoff.md).
