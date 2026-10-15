# 01: Build a local Codex and OpenCode credit estimator

Category: enhancement
Status: ready-for-agent
State: closed
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: GH#7

**What to build:** Build a local Codex and OpenCode credit estimator.

## Imported scope and acceptance criteria

## Problem

The work account provides 1,000 Codex credits per allowance window and 4,000 credits per month, but exposes no usable account meter before cutoff. All relevant usage occurs through Codex CLI, Codex Desktop, and OpenCode on one work Mac. Build a privacy-preserving local credit estimate from native usage metadata so remaining capacity is visible during terminal and desktop work.

This is a calibrated estimate, not authoritative provider accounting.

## Domain language

Use the canonical terms in `CONTEXT.md`: Usage Event, Usage Ledger, Rate Card, Allowance Window, Credit Estimate, Partial Estimate, Unverified Source, Unpriced Usage, and Calibration.

The foundational source and privacy decision is recorded in `docs/adr/0001-estimate-ai-credits-from-local-metadata.md`.

## Accepted design

- Package the tool as a self-contained `ai-credits` GNU Stow package.
- Use Python from the repository's existing mise-managed runtime and only the standard library.
- Keep machine-local state outside Git.
- Store only timestamps, source identifiers, model and service tier, token counters, calculated credits, and deduplication identifiers.
- Never copy prompts, responses, repository paths, filenames, tool output, or raw message JSON into the Usage Ledger.
- Do not call a personal-machine or server account meter. Local metadata is the primary source.
- Do not install, launch, or enable third-party applications automatically.

## Usage sources

### Codex CLI and Codex Desktop

Read active and archived Codex JSONL session logs incrementally.

- Use each `token_count.info.last_token_usage` as the per-model-call Usage Event.
- Treat `cached_input_tokens` as a subset of `input_tokens`; uncached input is `input_tokens - cached_input_tokens`.
- Treat reasoning output as a subset of output; do not add it twice.
- Resolve the model from the preceding chronological `turn_context` state.
- Resolve the service tier from chronological `thread_settings.service_tier` transitions.
- Use cumulative token totals only for reconciliation or recovery, never as additional billable events.
- Mark unresolved model/tier, malformed counters, schema drift, or nonzero unsupported `cache_write_input_tokens` visibly partial or unpriced.

Codex rollout JSONL is not a documented stable API. Version/schema checks and fixtures are required.

### OpenCode

Read assistant-message token metadata from `~/.local/share/opencode/opencode.db` without selecting raw message content into Python.

- Select only message ID, session ID, timestamps, provider, model, token counters, completion state, and any proven service-tier field through SQLite `json_extract` projections.
- Upsert by message ID because assistant messages may accumulate several model steps while tool calls complete.
- Rescan the cursor timestamp inclusively and retain incomplete message IDs until completion.
- Do not add session token aggregates to assistant-message totals; session aggregates are reconciliation-only.
- Version/schema-gate `message` versus newer storage structures.
- Ship the adapter as an **Unverified Source** until one populated OpenCode 1.18.10 work-account turn validates JSON paths, step accumulation, model/provider values, cache semantics, and any service-tier persistence.

## Accounting

- Default to the current published standard Enterprise rate card, stored as a versioned editable configuration with an effective date.
- Calculate: `(uncached input * input rate) + (cached input * cached-input rate) + (output * output rate)`.
- Apply only recognized model and service-tier multipliers.
- Never silently price an unknown model, tier, or token category.
- An Allowance Window starts with its first priced Usage Event and lasts 168 hours with a 1,000-credit allowance.
- Infer windows by replaying available history. Provide an explicit reset-time correction command.
- Show calendar-month usage informationally; do not enforce a separate monthly cutoff.
- Preserve Rate Card versions so later changes do not silently rewrite historical calculations.

## CLI and state behavior

Provide at least:

- `ai-credits status` for the detailed human-readable Credit Estimate.
- `ai-credits status --compact` for tmux and menu-bar use.
- `ai-credits status --json` as a metadata-only integration seam.
- `ai-credits doctor` for runtime, source-schema, history-coverage, Rate Card, renderer, and source-verification status.
- `ai-credits rebuild` for an explicit full replay from native metadata.
- an explicit allowance reset-time correction command.
- `ai-credits calibrate exhausted` to record a real cutoff, report the implied correction, and require review before changing future estimates.

Normal refreshes must process only new or changed native records. Protect concurrent tmux/SwiftBar invocations from corrupting state.

First run should backfill enough available history to reconstruct anchored windows. If native history cannot prove complete coverage, show a Partial Estimate rather than treating the missing period as zero.

## Visibility and alerts

### tmux

- Add a compact status item using tmux's asynchronous command substitution.
- Target an approximately 15-second refresh.
- Preserve the existing status line and make absence/failure cheap and non-blocking.

### SwiftBar

- Ship an optional executable SwiftBar plugin with an approximately 30-second refresh.
- Configure it only when SwiftBar is already installed and the user explicitly selects a plugin directory.
- Display remaining weekly credits and reset time, with a dropdown for detailed status and doctor output.

### Notchy

- Do **not** implement a direct Notchy socket publisher yet. The public documentation mentions JSON on loopback port 9999 but does not publish a payload contract.
- Keep `status --json` stable enough to support a later adapter after the Notchy contract is verified.
- Document Notchy as optional and currently unverified.

### Notifications

Notify at most once per Allowance Window when estimated remaining credits cross 250, 100, 50, and exhaustion. Persist notification state so frequent renderer refreshes do not repeat alerts.

## Installation and removal

- Core CLI and tmux integration are managed through Stow.
- SwiftBar and Notchy remain optional and disabled unless already installed and explicitly enabled.
- Setup must report what is active, optional, missing, or unverified.
- Missing prerequisites must fail with guidance; setup must not auto-install software or mutate unrelated host configuration.
- Document validation, reset/calibration operations, machine-local state location, privacy boundary, and uninstall steps.

## Validation and acceptance criteria

- Synthetic Codex fixtures cover model/tier state transitions, cached input, reasoning output, cumulative-total reconciliation, missing ordering state, unknown fields, malformed counters, and schema drift.
- Synthetic OpenCode fixtures cover mutable assistant messages, multi-step accumulation, inclusive cursor replay, deduplication, incomplete messages, schema versions, missing tier, and session-total non-double-counting.
- Tests prove prompts, responses, paths, filenames, tool output, and raw message JSON never enter the Usage Ledger.
- Tests prove concurrent refreshes cannot double-count or corrupt state.
- Tests cover anchored 168-hour windows, monthly informational totals, rate-card versioning, unknown pricing, partial history, notification deduplication, reset correction, and reviewed cutoff calibration.
- tmux and SwiftBar renderers consume the same Credit Estimate and degrade safely when the collector is unavailable.
- `doctor` distinguishes implemented, verified, unverified, partial, and unpriced states without claiming exact provider usage.
- A work-Mac smoke test verifies one completed Codex CLI turn, one Codex Desktop turn, and one OpenCode turn before calling each source operationally verified.
- Update `_docs/architecture/system-overview.md` because this adds a Stow package, managed local target, and validation path.
- Run `bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md` and report clearly if `mmdc` is unavailable.
- Run repository-relevant syntax, unit, privacy-boundary, and integration tests plus `git diff --check`.

## Out of scope

- Scraping or bypassing employer/provider account controls.
- Cross-device aggregation.
- Retaining work content.
- Automatically changing rates after a cutoff.
- Automatically installing SwiftBar or Notchy.
- A guessed Notchy port-9999 protocol.
- Claiming the Credit Estimate is an exact account balance.

## Source

- [Original GitHub issue #7](https://github.com/sethkvam/dotfiles/issues/7).
- Original labels: ready-for-agent. Original state: open; reason: none.
- Created: 2026-08-06T04:24:28Z. Updated: 2026-08-06T04:24:28Z. Closed: not closed.
- Original metadata and body preserved in the migration source snapshot.

## Comments

2026-10-15: Closed. Implemented in PR #8 (`20e9581b`, 2026-08-06) and extended in `86a6a323` and `7021184a`: the `STOWED/ai-credits` Stow package (including the OpenCode database reader), `_scripts/test-ai-credits.py`, and ADR 0001. The import carried this as open only because GitHub issue #7 was never closed.
