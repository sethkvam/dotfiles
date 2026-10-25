# 05: Per-turn growth

Category: enhancement
Status: ready-for-agent
State: open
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

- [ ] Both agents show a sparkline of context size per model call with the
      window line and compaction markers.
- [ ] The five largest jumps are labelled with a cause and open the causing
      record in the inspector.
- [ ] The causes table sums added tokens per cause label.
- [ ] A 10 MB transcript renders in under 3 s on this machine.
- [ ] Tests pass under `make context-stack-test`.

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
