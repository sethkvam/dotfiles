# 03: Subagent contexts

Category: enhancement
Status: ready-for-agent
State: open
Created: 2026-10-25
Blocked by: 02

## Goal

Show what a fan-out actually costs: the first request of each Claude Code
subagent type (Explore, Plan, general-purpose, the Haiku `sweep` agent,
`fork`) and of Codex spawned agents, next to the parent thread's first
request, with the same block breakdown and the same linking to files.

## Why

Subagents start with a different system prompt, tool set and often a
different model. The owner's global instructions allow fan-out to Haiku
workers "on your own judgment"; nothing today shows what one worker costs
before it reads a single file, or which instruction files it inherits.

## Research first (write the answers into this issue under Findings)

1. **Where Claude Code stores subagent transcripts** in the installed version
   (2.1.309 at the time of writing). Spawn one `Explore` agent and one
   `sweep` agent from an interactive session in this repository, then search
   `~/.claude/projects/<slug>/` for new files. Candidates: records with
   `isSidechain: true` and an `agentId` inside the parent transcript, or
   files under `<sessionId>/subagents/agent-<id>.jsonl`. Record the exact
   path pattern and whether the subagent gets its own `api-request-shape`
   and `prompt_snapshot` records (needed for the block breakdown) or only
   `assistant` usage (totals only).
2. **Codex spawned agents**: check whether `~/.codex/sessions` gains a
   separate rollout per spawned agent (look for `session_meta` with a
   `parent` or `source` field) in CLI ≥ 0.164. If nothing is recorded, the
   Codex column shows "not recorded by Codex CLI <version>".
3. Confirm which agent definitions are on disk: `~/.claude/agents/*.md`
   (already scanned as kind `agents`) and plugin agents under
   `~/.claude/plugins/cache/*/*/*/agents/`.

## Design

- `read_claude_transcript` gains a sibling `read_claude_subagents(parent) ->
  list[dict]` that returns one evidence dict per subagent run found for the
  parent session, each with `agentType`, `model`, `segments`, `tools`,
  `measured`, and `parentRecord` (the `Agent` tool call that spawned it).
  Reuse the same block parsing; the subagent system prompt is classified
  with the existing `classify()` rules plus one rule for the agent
  definition body (kind `agents`, layer `global` or `runtime`).
- `collect()` adds `evidence.claudeSubagents[]`. When issue 02's session
  picker chooses a parent session, its subagents come with it.
- Linking: run `link()` for each subagent evidence too, but store results
  under `source.evidence.subagents[agentType]` so the main columns stay as
  they are. An instruction file injected into the parent and into an Explore
  agent shows both.
- Viewer: a third stacked bar group "Subagents" under "What a fresh thread
  starts with", one bar per agent type seen, labelled with model and measured
  first-request tokens, with the parent bar for scale. Clicking a bar opens
  the timeline for that run. In the stack, a row's Claude cell gains a small
  "also in: Explore, sweep" line when linked into subagent requests.
- When no subagent ran in the chosen session, the group shows one line:
  "No subagents in this session. Spawn one and reload." No synthetic data.

## Steps

1. Research items above; commit findings here before coding.
2. Parser and `collect()` changes; fixture gains one synthetic subagent
   transcript in whatever location research found.
3. Viewer bars, timeline hook-up, "also in" line.
4. Tests: subagent discovered and measured; its base prompt is a `prompt`
   segment distinct from the parent's; a shared instruction file links into
   both; a session without subagents renders the empty line.
5. README: add the subagent row to "Where the evidence comes from".

## Acceptance criteria

- [ ] Findings section records the transcript location and record types with
      a real example path (session id only, no content).
- [ ] For a session that spawned an Explore agent, the page shows a Subagents
      bar with measured tokens from that agent's first assistant usage.
- [ ] Instruction files injected into the subagent request show the
      "also in" marker on their row.
- [ ] Codex column states plainly what the CLI records.
- [ ] Tests pass under `make context-stack-test`.

## Out of scope

Cumulative cost of a whole fan-out (sum over turns); issue 05's per-turn view
can be extended later. Codex agent definitions beyond what the rollout shows.

## Hand-off brief

Read `.scratch/context-stack/spec.md`, this file, then
`read_claude_transcript`, `link`, and `collect` in
`_scripts/context-stack/context_stack.py`, and the composition bars in
`viewer.html`. Do the research steps first and write the Findings section;
if subagent transcripts carry only totals, implement the bars with totals and
say so in the page. Keep the main two columns unchanged.

## Findings

(empty)

## Comments
