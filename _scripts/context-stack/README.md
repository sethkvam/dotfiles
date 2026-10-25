# Context Stack

One page that answers, for the directory you run it in: **what does a fresh
Codex thread start with, what does a fresh Claude Code thread start with, where
did each piece come from, and how do the two differ?**

```sh
make context-stack                                   # serves http://127.0.0.1:4331 for this checkout; reload rescans
make context-stack CONTEXT_STACK_CWD=~/code/other CONTEXT_STACK_PORT=4400
make context-stack-page                              # writes _scripts/context-stack/context-stack.html (gitignored)
python3 -B _scripts/context-stack/context_stack.py --cwd /path/to/repo --serve 4331   # without make
```

Python 3.11+, standard library only. Nothing is launched and no agent
configuration is written.

## What it shows

1. **What a fresh thread starts with.** One stacked bar per agent, sized by the
   blocks of the recorded first request (base prompt, harness instructions,
   instruction files, memory, skills catalog, tool definitions, MCP, agents,
   environment, user prompt). The agent's own measured total sits beside the
   estimate; the hatched remainder is what the request contained but the
   transcript did not itemise (tool schemas, framing). A table compares the two
   agents block by block. Click a block to focus the stack on that kind.
2. **The stack.** Collapsible layers in load order: Runtime → Global → Shared
   (`~/.agents`) → Repository → Working folder → Session. Inside each layer,
   collapsible groups by kind, then one row per artifact with a Codex cell and a
   Claude cell. Each cell shows the path, a load state and a token weight:
   - **injected** — the file text appears verbatim in the first request
   - **in catalog** — only its name and description do (skills, agents, MCP tools)
   - **behavior** — it steers the agent locally and is never sent (settings, hooks, rules)
   - **disabled** / **not loaded** — on disk, but absent from the request
   - The right-hand chip compares the two sides: same file, same text, `±N lines`,
     or only one agent has it.
3. **Inspector.** Select a row for a git-style diff (unified or side by side,
   `−` Codex / `+` Claude, folded unchanged lines), either source, and an **In
   context** tab that shows the exact request block the file landed in, with the
   transcript line it came from. Runtime rows open the recorded block text itself.
4. **Order of assembly.** Every block in request order with cumulative tokens, per
   agent, clickable.
5. **`/context` overlay.** Paste a Claude `/context` report to switch the Claude
   bar to reported numbers and attach measured per-skill, per-tool, per-agent
   and per-file counts to the rows. Deferred tool definitions stay out of the
   "used" total, as the report itself does. `~160` and `< 20` are preserved as
   approximate and upper-bound values. `--context-report FILE` preloads one.
6. **Session growth.** Why a session got expensive: one sparkline per agent
   of the context size of every model call in the recorded session, with the
   context window as a dashed line, compaction points marked, and the five
   largest jumps labelled with what caused them (`tool:Read path`, `user
   prompt`, `subagent result`, `attachment:…`, `compaction`). Hover a call for
   its input, cached and output tokens and its transcript line; click a label
   to open the causing record (scrubbed, cut to 20 000 chars) in the inspector.
   Below each chart, the ten causes that added the most tokens, summed per
   label. Sizes are measured; the cause is a heuristic (the largest item that
   entered context between two calls; a compaction always wins), kept in the
   `CAUSES` table in `context_stack.py`. Claude transcripts do not record the
   window: it is drawn as 1M when the transcript's `cost-state` records name
   the model only with the `[1m]` suffix, or from a pasted `/context` report.

## Where the evidence comes from

| Evidence | Codex | Claude Code |
| --- | --- | --- |
| Recorded first request | `~/.codex/sessions/**/rollout-*.jsonl`: `session_meta.base_instructions`, developer/user `response_item` messages (config `developer_instructions`, memory instructions, `<skills_instructions>` catalog with its roots table, AGENTS.md block, `<environment_context>`, harness blocks), `additional_tools` (CLI ≥ 0.164), `turn_context` collaboration mode | `~/.claude/projects/<slug>/*.jsonl`: `api-request-shape` (system blocks and tool definitions), `api-request-blob` messages of the first `api-request` (instruction-file system-reminder, session context, the prompt, and the system message carrying sandbox text, deferred tool names, agent roster, MCP instructions and the skills listing), plus `prompt_snapshot`, `skill_listing`, `deferred_tools_delta`, `instructions`, `hook_success` attachments |
| Measured size | first `token_count` event (`input_tokens`, `model_context_window`) | first assistant `usage`: input + cache creation + cache read |
| Session growth | every `token_count` event (`last_token_usage.input_tokens`, which already includes `cached_input_tokens`; zero resets after a compaction and repeated events skipped); cause from the `response_item`s between two response starts, since a call's `token_count` is written after its own tool output; `compacted` records mark compactions | every assistant `usage`, one per `message.id` (streamed content blocks are separate records with the same id and usage); cause from the `user` tool results and prompts, attachments and `tool_use` inputs since the previous call; `system` `compact_boundary` and `isCompactSummary` records mark compactions |
| Catalog membership | skill names and paths parsed from the catalog block | `skill_listing.names`, tool names from `deferred_tools_delta` |
| Files on disk | `~/.codex/{AGENTS.md,config.toml,hooks.json,rules,skills,.system,plugins/cache}`, `~/.agents/{AGENTS.md,skills}`, repo `AGENTS.md`/`AGENTS.override.md`, `.codex/config.toml`, `.agents/skills`, folder chain | `~/.claude/{CLAUDE.md,settings.json,skills,agents,rules,plugins}`, `~/.claude.json` MCP names, repo `CLAUDE.md`/`.claude/*`/`AGENTS.md` fallback, `.mcp.json`, auto-memory `MEMORY.md`, folder chain |

The newest session whose recorded cwd is this directory, this repository, or
its main checkout is used. Override with `--codex-session` /
`--claude-session`. If none exists, that agent's column still shows what is
configured, marked "no session".

Linking is by content: a source counts as **injected** when its text appears
verbatim in a recorded block; the inspector names the block and transcript
line. This is why `~/.agents/AGENTS.md` shows *injected* for Claude (imported
through `@~/.agents/AGENTS.md` in `~/.claude/CLAUDE.md`) but *not loaded* for
Codex (whose `~/.codex/AGENTS.md` only tells it to read the file later). The
same mechanism shows that Codex sends `developer_instructions` from
`config.toml` verbatim while the rest of the file is behavior-only.

## Accounting rules

- Token estimates are `chars ÷ 4` of the recorded text and are always shown
  with `≈`. Measured totals come from the agents' own usage records and are
  shown without it. The two are never summed together.
- Skill bodies are not counted as context; only their catalog line is, because
  that is what the request contains. The body loads when the skill is used.
- Codex CLI 0.163 and earlier did not record tool definitions in the rollout;
  the page says so and the measured total still includes them.

## Privacy

Settings files are shown with `env`, headers and secret-looking keys redacted;
all text passes a token-pattern scrub. The page still contains your private
configuration, the first request of a real session and the records behind the
five largest growth steps per agent. It is gitignored. Use
`--lite` for a smaller copy that drops skill bodies, trims long blocks and
omits skills that neither agent lists.

## Checks

```sh
make context-stack-test        # or python3 -B _scripts/context-stack/test_context_stack.py
```

`python3 -B _scripts/check.py` runs the same suite with the rest of the repository checks.

Ten tests build a disposable home and repository with a synthetic Codex
rollout and Claude transcript, then check: both sessions are discovered and
measured; blocks are classified; instruction files are split and layered; the
shared file is injected for Claude and not for Codex; disabled skills, catalog
membership, MCP connection and hook execution are detected; shared symlinked
skills pair as one file; secrets never reach the page; lite output drops only
unlisted skill bodies; session growth counts each billed call once, pins the
biggest step on the large tool result, finds the compaction and sums causes;
a 5 MB transcript and rollout each stream in under 3 s. `--write-fixture-page`
renders that fixture for a look at the viewer without real data.

## How this differs from the two earlier prototypes

`context-compare` (PR #46) and `context-explorer` (PR #45) scanned the same
files and offered three-way layout pickers; their composition and timeline
views were labelled illustrative because no runtime evidence was captured, and
the `/context` import was proposed but not built. This tool keeps the parts that
were chosen there — the layered tree, Hunks-style diffs as the detail layer,
expandable modules — and replaces the illustrative data with the agents' own
recorded requests, so the composition, the timeline and every "injected" chip
are facts about this machine.
