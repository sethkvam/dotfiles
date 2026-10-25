# Context Stack

One page that answers, for the directory you run it in: **what does a fresh
Codex thread start with, what does a fresh Claude Code thread start with, where
did each piece come from, and how do the two differ?**

```sh
make context-stack                                   # serves http://127.0.0.1:4331 for this checkout; reload rescans
make context-stack CONTEXT_STACK_CWD=~/code/other CONTEXT_STACK_PORT=4400
make context-stack-page                              # writes _scripts/context-stack/context-stack.html (gitignored)
make context-stack-snapshot                          # saves a scrubbed snapshot under ~/.local/state/context-stack/snapshots/
make context-stack-diff                              # what changed between the previous and the latest snapshot
make cabinet-context-cost                            # per-skill catalog cost for the skill cabinet's Library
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
   - Skill cells link to the same skill in the [skill cabinet](../../_experiments/skill-catalog/README.md)
     (**cabinet ↗**; see [Skill cabinet hand-off](#skill-cabinet-hand-off)).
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

## Where the evidence comes from

| Evidence | Codex | Claude Code |
| --- | --- | --- |
| Recorded first request | `~/.codex/sessions/**/rollout-*.jsonl`: `session_meta.base_instructions`, developer/user `response_item` messages (config `developer_instructions`, memory instructions, `<skills_instructions>` catalog with its roots table, AGENTS.md block, `<environment_context>`, harness blocks), `additional_tools` (CLI ≥ 0.164), `turn_context` collaboration mode | `~/.claude/projects/<slug>/*.jsonl`: `api-request-shape` (system blocks and tool definitions), `api-request-blob` messages of the first `api-request` (instruction-file system-reminder, session context, the prompt, and the system message carrying sandbox text, deferred tool names, agent roster, MCP instructions and the skills listing), plus `prompt_snapshot`, `skill_listing`, `deferred_tools_delta`, `instructions`, `hook_success` attachments |
| Measured size | first `token_count` event (`input_tokens`, `model_context_window`) | first assistant `usage`: input + cache creation + cache read |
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
configuration and the first request of a real session. It is gitignored. Use
`--lite` for a smaller copy that drops skill bodies, trims long blocks and
omits skills that neither agent lists.

## Snapshots and drift

```sh
make context-stack-snapshot                          # snapshot this checkout
make context-stack-diff                              # A=previous B=latest
make context-stack-diff A=2026-10-18 B=latest        # since a date; A and B also take paths
python3 -B _scripts/context-stack/context_stack.py snapshot --cwd /path/to/repo --dir /tmp/snapshots
python3 -B _scripts/context-stack/context_stack.py diff previous latest --json
```

A snapshot is the collected data without file or block text. Each source keeps
its id, path, `digest`, `size`, `totalLines`, value, visibility and load state;
each recorded segment keeps its label, kind, `chars` and `tokens`; catalog and
tool entries keep their names; measured totals and warnings stay. Source notes,
skill descriptions and the Codex-vs-Claude diff opcodes are dropped as well,
and every remaining string passes the same token scrub as the page. The file
starts with `schema: 1` and `tool` (the commit and a hash of
`context_stack.py`). An agent without a recorded session still has its sources
saved, with `evidence` set to `null`.

Files land in `~/.local/state/context-stack/snapshots/<repo>/<UTC time>-<branch>.json`,
outside the repository. `<repo>` is the main checkout's directory name, so
worktrees share one folder. Override the root with `--dir DIR` or
`make … CONTEXT_STACK_SNAPSHOTS=DIR`. A snapshot of this repository is about
540 KB. Nothing prunes old snapshots yet.

`diff A B` takes a path, `latest`, `previous` (the one before latest), or a
file-name prefix such as `2026-10-18`, which picks the newest snapshot from that
day. For each agent it reports:

1. **Totals**: measured and estimated (`≈`) first-request tokens, with the delta.
2. **Sources**, grouped by layer: `added`, `removed`, `changed` (the content
   digest or the value differs) or `state` (same content, different load state
   or visibility, such as `advertised → disabled`), with the token delta of
   injected text.
3. **Catalog**: skill names added to or removed from the recorded catalog.
4. **Tools**: tool definitions and deferred tool names added or removed,
   including MCP tools.
5. **Segments** whose tokens moved by more than 5 percent, matched by kind and
   label with trailing counts such as `· 42 skills` ignored, and segments that
   appeared or disappeared.

Catalog, tools and segments come from the recorded first request, so they move
only after a new session is recorded. Disabling a Codex skill in `config.toml`
shows at once as a changed `config.toml` and a visibility change on the skill's
row. The catalog removal and the row's move from `advertised` to `disabled`
follow with the next Codex session. When one snapshot has no session for an
agent, the totals say so and that agent's catalog, tools and segments are not
compared.

`diff` exits 0 when nothing differs, 1 when something does, and 2 when a
snapshot is missing, unreadable or has an unknown `schema`. `--json` prints the
structured form. `make context-stack-diff` therefore ends with `Error 1` when
the snapshots differ, and `make` itself exits 2 for any failed recipe, so
scripts that branch on the status should call `context_stack.py diff` directly.

## Skill cabinet hand-off

The [skill cabinet](../../_experiments/skill-catalog/README.md) decides which
skills are on; this page shows what each one costs in the first request. Every
skill cell and the inspector link to the cabinet's Library with that skill's
panel open: `http://127.0.0.1:4317/#library?skill=<id>`. The id comes from the
cabinet's SQLite database, opened read-only (`mode=ro`), matched on the
resolved `SKILL.md` path and then on a name that only one Library row has.
Without a match or a database the link searches the Library by name
(`#library?q=<name>`). The inspector says which match was used.
`--cabinet-db FILE` (default `_experiments/skill-catalog/data/catalog.sqlite3`
next to the checkout running the tool, so a worktree needs the main checkout's
path) and `--cabinet-url URL` (default `http://127.0.0.1:4317`) change either.
The tool never writes the cabinet database or skill settings.

```sh
python3 -B _scripts/context-stack/context_stack.py skills-cost                 # table: state and ≈tokens per skill and agent
python3 -B _scripts/context-stack/context_stack.py skills-cost --json --context-report context.md
make cabinet-context-cost CONTEXT_REPORT=context.md                             # writes the cabinet's data/context-cost.json
```

`skills-cost` lists every skill source once per agent: `state` from the
recorded session, `tokens` (the catalog-line estimate, `≈`), `measured` (the
`/context` report's own figure such as `~110`, Claude only, never added to the
estimate), `visibility`, `cabinetId`, the resolved `path` and a `basis`
sentence. `listed` says whether the next request should list the skill: `null`
without a recorded session, and `false` when settings now turn it off even if
the recorded catalog still has it, so disabling a skill shows before a new
session is recorded. `make cabinet-context-cost` writes the JSON to
`_experiments/skill-catalog/data/context-cost.json` (gitignored with the rest of
`data/`) for the Library's **Context** column. Refresh it by hand after
changing skills or recording a session. Claude plugin skills under
`~/.claude/plugins/synced` are not in the cabinet database, so they fall back to
a name match or search.

## Checks

```sh
make context-stack-test        # or python3 -B _scripts/context-stack/test_context_stack.py
```

`python3 -B _scripts/check.py` runs the same suite with the rest of the repository checks.

Eleven tests build a disposable home and repository with a synthetic Codex
rollout and Claude transcript, then check: both sessions are discovered and
measured; blocks are classified; instruction files are split and layered; the
shared file is injected for Claude and not for Codex; disabled skills, catalog
membership, MCP connection and hook execution are detected; shared symlinked
skills pair as one file; secrets never reach the page; lite output drops only
unlisted skill bodies. Two more cover drift. A snapshot holds no file or block
text or secrets. After `CLAUDE.md` is edited, a Codex skill is disabled in
`config.toml` and Claude gains a tool, the diff reports exactly those changes
with exit codes 0, 1 and 2 where they belong. `latest`, `previous` and date
prefixes resolve to the right files, and snapshots carrying keys from later
features still diff. The cabinet test builds a synthetic cabinet database: both agents'
symlinked shared skill map to its id by resolved path despite a second copy
with the same name. A skill missing from the database falls back to a name
search. `skills-cost` reports each agent's states and the `/context`
measurement. Disabling the skill in `config.toml` makes it unlisted before a
new session, and the database bytes are unchanged afterward.
`--write-fixture-page` renders that fixture for a look at
the viewer without real data.

## How this differs from the two earlier prototypes

`context-compare` (PR #46) and `context-explorer` (PR #45) scanned the same
files and offered three-way layout pickers; their composition and timeline
views were labelled illustrative because no runtime evidence was captured, and
the `/context` import was proposed but not built. This tool keeps the parts that
were chosen there — the layered tree, Hunks-style diffs as the detail layer,
expandable modules — and replaces the illustrative data with the agents' own
recorded requests, so the composition, the timeline and every "injected" chip
are facts about this machine.
