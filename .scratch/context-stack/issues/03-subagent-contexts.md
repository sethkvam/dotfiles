# 03: Subagent contexts

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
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

- [x] Findings section records the transcript location and record types with
      a real example path (session id only, no content).
- [x] For a session that spawned an Explore agent, the page shows a Subagents
      bar with measured tokens from that agent's first assistant usage.
- [x] Instruction files injected into the subagent request show the
      "also in" marker on their row.
- [x] Codex column states plainly what the CLI records.
- [x] Tests pass under `make context-stack-test`.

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

Claude Code 2.1.309, checked 2026-10-25 by spawning one `sweep` subagent from
session `cf366883-5644-466c-83cf-411cff7ade87` (worktree slug
`-Users-kvams--t3-worktrees--dotfiles-t3-221c53da`).

- **Location.** `~/.claude/projects/<slug>/<sessionId>/subagents/agent-<agentId>.jsonl`
  plus a sibling `agent-<agentId>.meta.json`. The parent transcript stays at
  `<slug>/<sessionId>.jsonl`; `find_claude_transcript` globs only that level,
  so subagent files are never mistaken for parents.
- **Meta file.** `{"agentType": "sweep", "isBuiltIn": false, "description":
  "<Agent tool description>", "toolUseId": "toolu_…", "spawnDepth": 1,
  "requestShape": "foreground", "requestNonInteractive": true, "finished": true}`.
  `toolUseId` is the parent's `Agent` tool_use id, which links the run to
  `parentRecord`. `spawnDepth` covers nested spawns.
- **Records.** Every record carries `isSidechain: true`, `agentId`, and the
  parent's `sessionId`. The file has its own `api-request`, `api-request-shape`
  (2 system blocks and 4 tools for `sweep`), `api-request-blob`, and
  attachments `prompt_snapshot`, `instructions`, `sandbox_instructions`,
  `environment`, `model`, `session_context`, `mcp_instructions_delta`,
  `hook_success`. So the full block breakdown is available, parsed the same
  way as a parent transcript.
- **Measured.** First assistant usage: input 2, cache creation 8,285, cache
  read 0 on `claude-haiku-5-5`, so 8,287 tokens for that sweep worker's first request.
- **Older sessions.** No `subagents/` directories exist under
  `-Users-kvams--dotfiles` sessions; either none spawned subagents or an older
  CLI stored them elsewhere. Treat a missing directory as "no subagents".
- **Codex.** Not yet checked; research item 2 still applies.

### Follow-up research (implementation agent, 2026-10-25)

Structure-only probes of every subagent transcript and every Codex rollout on
this machine (Claude Code 2.1.310 and Codex CLI 0.164.0 installed; the
recorded runs span Claude Code 2.1.289–2.1.310 and Codex 0.163.0–0.164.0). No
message text was read into the repository.

**Claude Code (item 1, extended).**

- 58 sessions have a `subagents/` folder, holding 123 runs. Every run has its
  `.meta.json`; the folders hold nothing else.
- Agent types seen: `general-purpose` 50, `later-reader` 35, `Explore` 17,
  `risk-reviewer` 14, `sweep` 6, `ride-reviewer` 1. No `Plan` run and no
  `fork` run exists on this machine, so neither could be checked.
- The run's `api-request.querySource` names the kind of agent:
  `agent:builtin:<type>` (Explore, general-purpose) or `agent:custom:<type>`
  (a definition file). `isBuiltIn` is in only one meta file, so `querySource`
  is the marker to use.
- More meta fields than the first finding listed: `spawnDepth` (1 for 120
  runs, 2 for 3), `parentAgentId` (the 3 nested runs), `requestShape`
  (`background` 93, `foreground` 30), `finished`, `launchedWithDefaults`,
  `model` (31, the `Agent` call's model override), `effort` (2), and
  `worktreePath` / `spawnedWithWorktree` / `worktreeBranch` (15, launched with
  `isolation: "worktree"`).
- Record types: the 91 runs from 2.1.300 on carry `api-request`,
  `api-request-shape` and `api-request-blob`. The 32 older runs
  (2.1.289–2.1.299) have only `prompt_snapshot` and assistant usage. Their
  parent sessions lack a request shape too, so the session picker never offers
  them; the reader skips such a run with a warning.
- Every run has two identical `prompt_snapshot` attachments.
  `read_claude_transcript` parses all 91 newer runs unchanged. The first
  assistant record is always within the first 18 lines, so the reader can stop
  there. That matters: one run is 52 MB, and a full read of one session's 18
  runs (332 MB) took 539 ms.
- **Custom agent body.** In an `agent:custom:<type>` run, the first system
  block equals the definition file's body without its frontmatter (sweep:
  240 chars, `~/.claude/agents/sweep.md`). Built-in types start with Claude
  Code's own subagent prompt instead. Every run then has the same two harness
  blocks ("Messages from the agent that launched you…", "Notes:…").
- What each type carries in its first request:
  - **Explore** carries no instruction files (no CLAUDE.md, AGENTS.md or
    MEMORY.md blocks).
  - **Explore** and **general-purpose** both carry the full skills catalog
    (≈7.5k est.) and the deferred tool names (115–125).
  - **Custom agents** with a `tools:` list carry only those tools (sweep: 4)
    and no skills catalog.
- **Parent link.** `meta.toolUseId` matches an `Agent` tool_use in the
  parent transcript for 118 runs. The parent's matching `tool_result` record
  carries `toolUseResult.agentId`. Its status is `completed` for a foreground
  run. A background run gets `async_launched`, and its result arrives later
  as a notification.
  - 2 runs without `toolUseId` are skills run in a forked context from a slash
    command (the parent's tool_result has `commandName` and `status: forked`).
    They link only through `toolUseResult.agentId`.
  - The 3 nested runs were spawned by another subagent, so their call is in
    that subagent's transcript (`parentAgentId`).
- Measured first requests: Explore 21.6k–22.3k (Haiku or Opus),
  general-purpose 20.1k–31.8k, later-reader 5.2k–8.9k, risk-reviewer
  11.4k–13.0k, sweep 8.3k–11.9k (Haiku), ride-reviewer 12.9k.

**Codex (item 2).**

- Codex writes each spawned thread as its own rollout under
  `~/.codex/sessions/YYYY/MM/DD/`. The first record (`session_meta.payload`)
  has these fields:
  - `parent_thread_id`: the parent rollout's `payload.id`. It matched a
    rollout for all 168 spawned threads.
  - `session_id`: equal to the parent id.
  - `thread_source`: `subagent` (16) or `guardian_review` (152).
  - `source.subagent`: `{"thread_spawn": {agent_nickname, agent_path,
    agent_role, …}}` for spawned agents, `{"other": "guardian"}` for approval
    reviews.
  - Spawned agents also carry top-level `agent_role` (`later_reader`,
    `default`), `agent_nickname` and `agent_path`.
  - 15 carry `forked_from_id` and `subagent_history_start_ordinal`. Such a
    child starts with a copy of the parent's opening context, including the
    parent's own `session_meta` as record 2. `read_codex_rollout` keeps the
    last `session_meta` it sees, so the subagent reader takes the child's
    identity from record 1.
- **How the parent records a spawn.** A `spawn_agent` call
  (`function_call`, or `tools.spawn_agent(…)` inside a code-mode `exec`) is
  followed by an `event_msg` `item_completed` record with
  `item.type: SubAgentActivity`, `item.kind` `started` / `interacted` /
  `completed`, `item.id` = the call id, and `item.agent_thread_id` = the
  child's id. Guardian reviews leave no record in the parent and link only by
  `parent_thread_id`.
- The child has its own developer and user messages and `token_count`
  events, so `read_codex_rollout` gives the same block breakdown and a
  measured first request. The parent's task arrives as a `response_item` of
  type `agent_message`, which the main reader skips; the subagent reader adds
  it as a block.
- Measured first requests:

  | Child | CLI | Model | Measured first request |
  | --- | --- | --- | --- |
  | `later_reader`, forked | 0.163 | gpt-6.1-sol | 40.9k–43.8k |
  | `later_reader`, forked | 0.164 | gpt-6.1-sol | 66.6k–73.3k |
  | `default` | 0.163 | gpt-5.6-luna | 30.6k |
  | Guardian reviews | both | codex-auto-review | median 14.2k (0.163) and 19.7k (0.164), up to 128k; 5 have no usage |

- 112 parent rollouts have children (1 to 11 each). The link is reliable, so
  the Codex group is linked by `parent_thread_id` and shows guardian reviews
  as their own type.

**Agent definitions on disk (item 3).**

- `~/.claude/agents/`: `later-reader.md`, `sweep.md` (already scanned as kind
  `agents`, layer global).
- Project definitions live in `<repo>/.claude/agents/*.md`, for example
  `risk-reviewer.md` in a Later worktree. This repository has none.
- `~/.claude/plugins/cache/*/*/*/agents/` is empty: the only installed plugin
  (`html-plan`) ships skills only. The 36 agent files under
  `~/.claude/plugins/marketplaces/*/plugins/*/agents/` belong to plugins that
  are not installed. `~/.claude/plugins/synced/` holds no agents.
- Built-in types (Explore, general-purpose, Plan) have no file; their prompt
  is part of the binary (layer runtime).

## Comments

### 2026-10-25 · implementation (Claude Code subagent, worktree `t3-af18917a`)

**Built.**

- `context_stack.py`, new block "subagent runs" after issue 05's `read_turns`
  block (before `_norm`):
  - `read_claude_subagents(parent, home, notes)` reads every
    `<session>/subagents/agent-<id>.jsonl` with its `.meta.json` through
    `read_claude_transcript(..., first_call_only=True)`, which stops at the
    first assistant record. Segment ids become `claude-<agentId>-seg-<n>`; the
    subagent's prompt is labelled "Task from the parent agent".
  - For `agent:custom:<type>` runs, `_mark_definition` finds the definition
    file (project `.claude/agents` from the run's cwd upward, then
    `~/.claude/agents`, then plugin `agents/`). The system block holding its
    body becomes kind `agents` in that file's layer.
  - `_claude_parent_records` scans the parent once for lines containing
    `"agentId"`, `"Agent"` or `"Task"`, and records the first `Agent` call
    (`line`, `subagentType`, `model`) and the result (`resultLine`, `status`,
    `command`). A nested run is looked up in its parent subagent's transcript.
  - `read_codex_subagents` opens only the first line of rollouts from the
    parent's day on, and reads those whose `parent_thread_id` is the session
    id. It does four things for each child:
    - takes the child's identity from record 1, because a forked child
      repeats the parent's `session_meta` and the main reader keeps the last;
    - adds the parent's `agent_message` as a "Message from the parent agent"
      block;
    - merges a guardian review's dozens of user parts into one "Review
      request · N parts" block;
    - types the child by `agent_role`, or as `guardian`.
  - `_codex_parent_records` finds the `spawn_agent` call through the
    `SubAgentActivity` event. Guardian reviews keep `parentRecord: null`.
  - At most 50 runs per session are kept, oldest first, with a warning beyond.
  - `link_subagents` runs `link()` per run over copies of that agent's
    sources (`_SourceView`). It stores `injected` / `advertised` hits under
    `source.evidence.subagents[<type>]`; the first injecting run wins, then
    the first listing one. An agent-definition row counts as injected into
    its own run.
  - Also new: `evidence_runs()` and `subagent_summary()` (CLI line).
- Changes outside that block, for merging:
  - `read_claude_transcript` gains `first_call_only` (3 lines).
  - `link()` caches each segment's whitespace-normalized text per call
    (3 lines). This made the extra passes affordable: before it, linking one
    guardian run took 493 ms and the page took 2.5–2.7 s.
  - `collect()` gains three lines after the `estimatedTotal` loop:
    `evidence.claudeSubagents` / `codexSubagents` are a list, or `None` when
    that agent has no session.
  - `lighten()` and `slim()` loop over `evidence_runs()`; `slim()` also drops
    a run's `description`.
  - `cmd_snapshot` prints a subagent line for list values. `main()` adds a
    subagent summary line.
  - **Anything else that iterates `data["evidence"].values()` must now
    expect lists; use `evidence_runs()`.**
- `viewer.html`:
  - New: `<div id="subagents">` under `#bars`, CSS under `/* subagents */`,
    and a script block `// ---- subagents` after `renderGrowth` with these
    functions:
    - `renderSubagents`: one bar per type, with the parent bar for scale,
      model and measured or `≈` size, and the note on what each CLI records;
    - `openRun` and `runHeader`: open a run in the timeline, with sibling-run
      buttons and "← parent session";
    - `alsoIn`, `appendSubagentContext` and `appendGrowthRunLink`.
  - One- or two-line hooks in existing code: `cellFor`, `renderContext`,
    `renderSegmentDetail`, `renderTimeline` and `openGrowthCause`.
    `renderSubagents()` runs on its own line after the init line.
  - The empty state says "No subagents in this session. Spawn one and
    reload." on a served page and "…rebuild this page." on a static one.
- Tests (14 → 15): `test_subagent_runs_are_read_and_linked`, plus the
  snapshot test extended to subagent runs.
  - The fixture's placeholder (a copy of `s1.jsonl` in `s1/subagents/`) is
    replaced by a synthetic sweep run with its meta file and
    `~/.claude/agents/sweep.md`.
  - The parent `s1.jsonl` gains an `Agent` call and its result inside call 3.
    Call 4's cause becomes `subagent result`; the growth assertions are
    unchanged.
  - New `rollout-child.jsonl`: a forked Codex child, with a copied
    `session_meta` and an `agent_message`.
  - Each of six mutations fails at least one test:
    - the link pass off;
    - the definition rule off;
    - the forked-identity fix off;
    - parent records off;
    - subagents not collected;
    - `slim` skipping subagent runs.
  - `import shutil` is now unused in the test file. I kept it so a parallel
    branch that uses it cannot lose it at merge.
- README: subagent bullets in "What it shows" items 1, 2 and 6, a Subagents
  row in "Where the evidence comes from", and a paragraph on per-subagent
  linking. Privacy, snapshot and Checks text updated. The architecture
  overview is unchanged: the inputs node already names both session
  directories, and no boundary, target or check changed.

**Commands and timings** (this machine; real home):

- Research probes (structure only):
  - all 123 Claude subagent transcripts: 0.92 s, then 1.57 s for parent
    links, then 1.40 s parsing every run with the existing reader;
  - all 319 rollout heads: 0.04 s; parsing all 168 spawned rollouts: 0.84 s.
- Real-data page, `context_stack.py --cwd /Users/kvams/.dotfiles --output
  $TMPDIR/…`:

  | Page | Before | After | Size before → after |
  | --- | --- | --- | --- |
  | Default sessions (Codex session with 3 guardian reviews, Claude session without runs) | 1.23 s, 1.11 s, 1.08 s | 0.96 s, 0.68 s, 0.67 s | 4.72 MB → 4.89 MB |
  | `--claude-session` on `72ff0ac5…` (an Explore and a sweep run) | 1.23 s, 1.11 s, 1.10 s | 0.74 s, 0.73 s, 0.76 s | 4.92 MB → 5.13 MB |
  | `--cwd .` (this worktree), after | | 0.69 s | |

  The 72ff0ac5 session, in worktree `t3-8819f24c`, prints `claude
  subagents: 2 runs: Explore 22,504, sweep 8,307` and `codex subagents:
  3 runs: guardian ×3 27,132`.
- Reader cost:
  - Claude: 2 runs, 17 ms. 8 Explore runs under a 17 MB parent: 211 ms with
    a regex prefilter, 51 ms with substring markers.
  - The 353 MB skiattle parent with 18 runs: 3,868 ms → 672–708 ms.
  - Codex: 141 ms cold, then 30 ms, for parents on 2026-10-19 with 2
    children each.
- `make context-stack-test`: 15 tests OK in 0.86 s (0.95 s wall).
  `node --check` on the page script: OK. `git diff --check`: clean.
- DOM checks with `preview_evaluate` over a loopback `http.server`:
  - **Fixture page.** Both groups render, with 3 Codex bars and 2 Claude
    bars. "also in" marks appear on Global, Shared and Repository
    instructions, Memory and `sweep`.
  - Clicking the sweep bar switches the Claude timeline to `agent-a1.jsonl`
    (9 blocks). The header reads "custom agent · spawned at line 17 of the
    parent · “Find the build log”".
  - Its first block opens as "Claude Code · sweep subagent block #0: Agent
    definition · sweep.md". "← parent session" returns.
  - The Shared instructions row's In context tab lists a "Claude Code · sweep
    subagent INJECTED" box.
  - Growth jump 4 offers "Open the sweep subagent's first request", which
    opens the run.
  - **Sessions without subagents** (`s0`, `rollout-b`): one empty line per
    agent.
  - **Real 72ff0ac5 page.** Explore shows "23k measured ·
    claude-haiku-5-5", sweep "8.3k measured", and the parent "37k
    measured". There are 99 "also in" marks (89 of them skills listed in
    Explore's catalog).
  - Opening Explore shows 13 blocks spawned at parent line 365 and "Measured
    23k tokens (first assistant usage…)".
  - **Served fixture** (`--serve 4398`): `/?codex=rollout-b&claude=s0` shows
    "No subagents in this session. Spawn one and reload." Fetching
    `/?claude=s1&codex=rollout-a` returns `sweep` and
    `guardian, explorer`.

**Not done, and limits.**

- `diff` does not compare subagent runs; snapshots keep them.
- The phone layout of the Subagents group was not checked.
- No Plan run and no `fork` run exist on this machine, so those types are
  unverified.
- Codex 0.163 children carry no tool definitions, so their estimate misses
  them (the existing warning says so).
- In a guardian review, `link()`'s MCP rule can report a server as listed
  when the copied transcript only mentions its tool names (seen once on real
  data).
- `read_codex_rollout` keeps the last `session_meta`, so a *root* rollout
  that was itself forked (2 on this machine) shows the copied parent's id in
  the main card. The subagent reader works around this for children; the
  main reader was left alone.
- Both scratch servers are still running: `http.server` on 4397 (PID 1718)
  and `context_stack.py --serve 4398` (PID 4608). The sandbox refused to
  signal them (`kill` and `os.kill`: operation not permitted). Port 4397's
  folder no longer holds real-data pages, because I emptied them; port 4398
  serves the synthetic fixture. Stop them with `kill 1718 4608`.

2026-10-25 (parent): Merged into `improve-thread-based-solution` at `496d7b1a`; the combined suite passes (19 tests). All acceptance criteria are verified; closing.
