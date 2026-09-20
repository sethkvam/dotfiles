# Implement Later summary titles and settings

Implement the accepted design in `docs/adr/0010-summarize-public-reading-content.md`
in the dotfiles repository at `/Users/kvams/.dotfiles`. Read that ADR in full;
it is the source of truth for product behavior, privacy, accounting, and defaults.
The design interview is complete. Proceed with implementation and validation;
resolve routine technical choices yourself instead of reopening agreed decisions.

## Skills to use

Read each skill's `SKILL.md` before applying it:

- `$progress-check`: report evidence-based milestones and elapsed times for
  major builds and test batches.
- `$openai-docs`: verify current Responses API behavior, supported model
  settings, structured output, usage fields, and pricing before integration.
- `$swiftui-specialist`: implement the native Mac settings screen and the
  shared Mac/iPhone title presentation and state flow.
- `$swift-testing-expert`: write focused tests for persistence, accounting,
  synchronization, privacy, and asynchronous races.
- `$device-interaction`: validate the app's rendered behavior and interactions
  on supported devices or simulators. Use the available native desktop tools
  for Mac UI checks.
- `$code-review`: review the final scoped diff against the accepted ADR and fix
  supported findings before handoff.

The repository-managed skills live under `STOWED/agents/.agents/skills/`;
`openai-docs` is available through the session skill catalog. Use
`$diagnosing-bugs` if a build, test, or runtime failure requires investigation.

## Establish the current baseline

Read applicable `AGENTS.md` instructions, `CONTEXT.md`, the accepted ADR, and
the ReadingList setup and validation docs. Inspect branch, worktrees, dirty
files, and current integrated code before editing; preserve other work.

Trace the existing list title, content-download completion, Mac service command,
local store, and CloudKit event paths. Reuse those owners and interfaces. Check
the actual schema versions and transport acceptance rules before adding events;
concurrent category or download changes may have moved them since the interview.

## Deliver the feature

1. Add summary titles distinct from publisher titles and private text items.
   Generate on the Mac after readable public content is saved, and backfill
   existing saved content including History. Sync titles to iPhone through the
   existing private-iCloud mechanism. Keep source titles visible while pending
   and provide the agreed unavailable fallback. Preserve original titles in
   the reader and support Edit title and Regenerate title.

2. Integrate OpenAI directly in the existing Mac service. Default to
   `gpt-5.6-luna`, reasoning disabled, standard processing, and a $1 monthly
   budget. Verify current compatibility and prices rather than copying stale
   constants. Bound input/output, isolate each public source from private
   context, and validate the title response before persisting it. Treat source
   text as untrusted data. Preserve attribution and uncertainty in summaries.

3. Add native Mac Settings → Summaries with the accepted model dropdown,
   editable monthly budget, pause/resume, secure API-key setup/status, and
   usage display. Settings and the monthly budget belong to this Mac. Model
   changes affect future requests; keep in-flight requests and historical
   accounting tied to their original model and rate version.

4. Persist a small Later-owned usage ledger. Display monthly estimated and
   reserved cost, remaining budget, reset date, successful summaries, failed
   attempts, token counts, per-model breakdown, and prior-month totals. Account
   for retries, uncertain outcomes, restarts, and the month boundary. Reserve
   cost durably before dispatch so overlapping jobs cannot overspend the
   configured app-side allowance. Preserve unresolved accounting visibly.

5. Apply account, URL, content revision, and owner-edit checks before saving
   asynchronous results. Explicit edits win over background generation.
   Preserve usable titles when requests fail. Keep reading decisions separate
   from downloading, generating, editing, and synchronizing titles.

## Reuse the existing patterns

Read `STOWED/agents/.agents/skills/git-ship/references/message-inference.md`
and the relevant pr-writing instructions. Adopt isolated source input, a narrow
response contract, mechanical validation before persistence, at most one
budgeted format-repair attempt, and explicit owner wording taking precedence.
Keep the selected model fixed for an attempt; failures do not trigger an
unrequested expensive-model fallback. Later uses direct API calls; Codex
subagents and Git-specific imperative grammar are not its runtime or title format.

Consult `_docs/ai-credit-tracker.md` for metadata-only records, request
deduplication, versioned rates, and visible unpriced usage. Keep Later's API
dollar ledger separate from the work-account credit allowance. Avoid a shared
framework or new server: reuse principles and existing application seams.

## Validate and finish

Run meaningful tests covering public-only request construction; fallback and
malformed output; manual-edit and account-switch races; exact-URL identity;
event round trips and compatibility; restart-safe reservations; model switches;
budget edits and month rollover; retries and uncertain charges; and preservation
of reading decisions. Use representative article and X-post fixtures, including
inaccessible, partial, opinion, and allegation cases.

Build the affected Mac and iPhone targets. Inspect the rendered list and settings;
exercise model/budget edits, pause/resume, title editing, and regeneration. Use a
small live API check within the configured budget if secure credentials are
available. Keep credentials out of chat, logs, Git, and iCloud. If live API,
CloudKit, or device checks are unavailable, complete the independent work and
report the exact remaining verification; fixtures are not live proof.

Update the relevant setup, contract, and validation docs. Refresh
`_docs/architecture/system-overview.md` if the change adds provider, persistence,
or validation relationships, and run its prescribed Mermaid validation. Run
`git diff --check` and the final scoped review.

Finish with what changed, how to configure it, checks passed, and any precise
remaining limitations. Leave the change reviewable locally. Commit, push,
publication, and installation over the user's current app require separate
instructions.
