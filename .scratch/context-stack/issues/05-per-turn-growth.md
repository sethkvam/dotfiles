# 05: Per-turn growth

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
Created: 2026-10-25
Blocked by: none

## Goal

Answer "why did this session get expensive". Plot input tokens per model
call across the whole session for each agent, label the largest jumps with
what entered context at that point, and show the compaction points.

## Why

The tool measures turn one only. The same transcripts record every later
request: 194 assistant usage records in the largest local Claude session,
280 `token_count` events in the newest Codex rollout. Context cost is
dominated by what happens after turn one (file reads, tool results, pasted
logs), and nothing shows that today.

## Facts

- Claude: every `assistant` record has `message.usage` with `input_tokens`,
  `cache_creation_input_tokens`, `cache_read_input_tokens`, `output_tokens`,
  plus `message.model` and `timestamp`. Context size for that call is the
  sum of the three input fields. Several assistant records can share one
  API call (streamed content blocks); dedupe on `message.id` when present,
  else on identical usage and timestamp within 2 s. The preceding `user`
  record holds the tool results or prompt that grew the context;
  `tool_use` blocks in the prior assistant record name the tool and input.
  A compaction shows as a large drop followed by a `user` record whose text
  starts "This session is being continued from a previous conversation".
- Codex: `event_msg` records with `payload.type == "token_count"`,
  `payload.info.last_token_usage.input_tokens` (plus `cached_input_tokens`),
  and `payload.info.model_context_window`. Preceding `response_item` records
  (`function_call_output`, user messages) say what was added. Codex compaction
  appears as a drop with a following `turn_context` or a user message
  containing a summary.
- The tool currently stops reading after the first turn (`MAX_RECORDS`);
  this feature needs a full pass, so it must stream line by line and never
  hold the transcript in memory. Multi-MB files are normal.

## Design

- New function `read_turns(path, agent) -> dict` returning `turns[]` with
  `n`, `record`, `timestamp`, `model`, `input` (context size), `cached`,
  `output`, `delta` (vs previous), `cause` (a short label: `tool:Read
  path`, `tool:Bash`, `user prompt`, `compaction`, `subagent result`,
  `unknown`), `causeRecord`, and `window` (context window, when known). Keep
  the cause heuristics in one small table so they are easy to extend. Run it
  in `collect()` for both agents, keyed `evidence.<agent>.turns`. Cost: one
  extra streaming pass per transcript.
- Viewer: a "Session growth" section under the timeline. One SVG sparkline
  per agent (no library): x = call index, y = context size, the context
  window as a dashed line, compaction points marked, and the five largest
  positive deltas labelled with their cause. Hovering a point shows the
  turn's numbers and the record line. Clicking a labelled jump opens the
  inspector on the cause record's text (reuse `showSegment` with a new
  segment built on the fly from the transcript text; keep it scrubbed and
  cut to 20 000 chars).
- A small table under the sparkline: top ten causes by total added tokens,
  grouped by cause label (e.g. `tool:Read` 41k across 12 calls).
- Numbers are measured, so no `≈`; the cause attribution is a heuristic and
  the section says so in one line.

## Steps

1. `read_turns` for Claude, then Codex; streaming; dedupe rule.
2. Cause heuristics table and `causeRecord` resolution.
3. Viewer sparkline, labels, table, inspector hook-up.
4. Fixture: extend the synthetic transcript and rollout with 6–8 turns
   including one large tool result and one compaction. Tests: turn count and
   context sizes; the biggest delta is attributed to the tool result; the
   compaction is detected; streaming works on a 5 MB synthetic file within
   a bounded time (assert under 3 s).
5. README: "Session growth" paragraph.

## Acceptance criteria

- [x] Both agents show a sparkline of context size per model call with the
      window line and compaction markers.
- [x] The five largest jumps are labelled with a cause and open the causing
      record in the inspector.
- [x] The causes table sums added tokens per cause label.
- [x] A 10 MB transcript renders in under 3 s on this machine.
- [x] Tests pass under `make context-stack-test`.

## Out of scope

Cost in dollars. Output tokens (they do not grow context the same way; show
them in the hover only). Subagent turns (issue 03).

## Hand-off brief

Read `.scratch/context-stack/spec.md`, this file, then `read_codex_rollout`
and `read_claude_transcript` in `_scripts/context-stack/context_stack.py`,
and the timeline rendering in `viewer.html`. Implement `read_turns`, the
sparkline and the table. Keep rendering dependency-free. Report elapsed time
for the real-data smoke test on the largest transcript in
`~/.claude/projects/-Users-kvams--dotfiles/`.

## Comments

### 2026-10-25 — implementation (issue 05 agent)

**Built.** `read_turns(path, agent)` in a new block after
`read_claude_transcript`: one streaming pass per transcript, a byte offset per
item, and a seek back to re-read only the records behind the five largest jumps
(scrubbed, cut to 20 000 chars as `causeText`). Returns `turns[]` (`n`,
`record`, `timestamp`, `model`, `input`, `cached`, `output`, `delta`, `cause`,
`causeDetail`, `causeRecord`, `window`, `compaction`, `compactionNote`), plus
`top` (call numbers of the five largest positive deltas), `causes` (top ten
labels with `tokens`, `calls`, `largest`), `window`, `windowSource`,
`compactions`, `peak`, `records`, `ms`, `source`, `warnings`. The cause rules
are the `CAUSES` table; per-format extraction is `_claude_parts` /
`_codex_parts`, used for both the streaming pass and the re-read. `collect()`
gains one loop that attaches `evidence.<agent>.turns`; `lighten()` also trims
`causeText`. Viewer: one "Session growth" section after the timeline, CSS under
`/* session growth */`, script under `// ---- session growth`
(`renderGrowth`, `growthChart`, `growthCauses`, `openGrowthCause`, which builds
a segment and calls `showSegment`). `renderGrowth()` joins the init line, plus
one listener line so a pasted `/context` report can supply Claude's window.
Fixture: five more calls per agent (streamed duplicates, an 84 KB tool result
holding the test secret, a repeated `token_count`, a zero reset, a compaction).
Two tests: `test_session_growth`, `test_session_growth_streams_large_transcripts`.
The architecture overview is unchanged: same inputs, no new boundary or target.

**Corrections to the Facts**, from structure-only probes of the largest Claude
transcript (`1877a03a…`, 8.9 MB) and the Codex rollout
`rollout-2026-10-24T23-45-49-…` (12.4 MB):

- Claude: the 194 assistant records are **87 model calls**. Each content block
  (thinking, text, every `tool_use`) is its own record with the same
  `message.id` and identical usage, so `tool_use` blocks of one call are spread
  over several records. The spec's "one assistant record per model call" is
  wrong. Each `tool_result` arrives in its own `user` record.
- Claude compaction is a `system` record `subtype: compact_boundary` with
  `compactMetadata` (`trigger`, `preTokens`, `postTokens`), then the
  `isCompactSummary` user record whose text starts "This session is being
  continued…" (confirmed). The compaction call has no assistant record.
- Claude transcripts record no context window. `cost-state.modelUsage` keys
  carry the `[1m]` suffix (`claude-opus-5-5[1m]`); `message.model` never does.
  The window is set to 1M only when the main model appears solely with `[1m]`
  (true for `…fdb01df8`, false for the largest session, which also lists the
  plain model). Otherwise the chart says "window not recorded" and draws it
  from a pasted `/context` report. This is the one condition on the first
  acceptance criterion: Codex always has its line; Claude has it when either
  source exists.
- Claude `hook_success` attachments carry the hook command (about 3 000 chars)
  but add nothing to context; only content fields (`content`, `text`,
  `snippet`, `addedLines`, `addedBlocks`) count as attachment size.
- Codex: `cached_input_tokens` is part of `input_tokens` (a call of 58 013 with
  47 616 cached follows one of 47 617), so context size is `input_tokens`, not
  input plus cached.
- Codex: a call's `token_count` is written after that call's own tool output
  (`custom_tool_call` → `token_usage_record` → `custom_tool_call_output` →
  `token_count`). The records just before a `token_count` are therefore input
  to the next call. The boundary used is the first response item after new
  input; the inputs between two boundaries belong to the later call.
- Codex compaction is an explicit `compacted` record (`replacement_history`,
  `window_number`), followed by `turn_context` and a `token_count` with
  `input_tokens: 0` (a reset, skipped). One exact repeat event is also
  skipped: 287 events → 284 calls. Newer CLIs also write a
  `token_usage_record` per call, including the compaction call; not used,
  because older rollouts lack it.
- Codex code mode: nearly every call is a `custom_tool_call` named `exec`
  whose input is a script calling `tools.exec_command(…)`,
  `tools.apply_patch(…)` or `tools.mcp__…(…)`; the cause names the first inner
  tool and reads the detail from its arguments.
- "280 `token_count` events in the newest rollout": the newest file by
  modification time (`…23-55-16…`) has 27; the 287-event file is `…23-45-49…`.

**Commands and timings** (this machine):

- Real-data smoke test, `python3 -B _scripts/context-stack/context_stack.py
  --cwd /Users/kvams/.dotfiles --output "$TMPDIR/cs.html"`: before 1.32 s,
  1.04 s, 1.01 s; after 1.13 s, 1.01 s, 1.01 s.
- Same with `--claude-session` on the 8.9 MB transcript and `--codex-session`
  on the 12.4 MB rollout: before 1.49 s, 1.40 s; after 1.57 s, 1.55 s. Browser
  render of that 4.9 MB page: DOMContentLoaded at 76 ms. Page size
  +326 KB (+140 KB for the default sessions).
- `read_turns` alone: Claude 8.9 MB, 87 calls, 20–27 ms; Codex 12.4 MB,
  284 calls, 38–40 ms.
- Synthetic: Claude 5.7 MB / 2 000 calls 28 ms, Codex 5.8 MB 32 ms;
  Claude 11.5 MB / 4 000 calls 54 ms, Codex 11.7 MB 65 ms.
- `make context-stack-test`: 10 tests OK in 0.17–0.23 s. Mutation check:
  disabling the `message.id` dedupe fails `test_session_growth`.
- DOM checks with `preview_evaluate` over a loopback `http.server`: fixture
  page (6 points per agent, window line for Codex, one compaction marker
  each, four labels, inspector opens on the cause record) and a trimmed
  real-data page (284 and 87 points, five labels each, 2 and 1 compaction
  markers, 10 cause rows, labels stacked without overlap; a pasted `/context`
  report adds Claude's window line and Clear removes it).
- `git diff --check`: clean.

**Merge notes for 01 and 02.** Python: one new block between
`read_claude_transcript` and `_norm`, one loop in `collect()` after the two
session reads, three lines inside `lighten()`'s evidence loop. `main()`,
`find_*` and `Handler` are untouched. Viewer: one CSS block after the timeline
CSS, one `<section id="growthBlock">` after the timeline section, one function
block after `renderTimeline`, `renderGrowth()` added to the init line and one
listener line after it.

2026-10-25 (parent): Merged into `improve-thread-based-solution` at `96d338e9`; the combined suite passes (19 tests). All acceptance criteria are verified; closing.
