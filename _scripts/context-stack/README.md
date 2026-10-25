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
   Without it, the page loads the newest `/context` report recorded in the
   Claude transcript, so running `/context` in that session is enough (see
   [Automatic capture](#automatic-capture)).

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
`make … CONTEXT_STACK_SNAPSHOTS=DIR`; the page, `snapshot`, `diff` and the
capture hook also read `CONTEXT_STACK_SNAPSHOTS` from the environment. A
snapshot of this repository is about 540 KB. A manual snapshot is never pruned;
the capture hook keeps the newest 200 per repository. When the Claude
transcript holds a `/context` report, the snapshot keeps it as `contextReport`.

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

## Automatic capture

`capture_hook.py` is a `Stop` hook for Claude Code and Codex. After the first
turn of a session it snapshots that session's first request, so the drift
history fills itself in:

```sh
# what the agents run, with the hook JSON on stdin
python3 -B "$HOME/.dotfiles/_scripts/context-stack/capture_hook.py"                 # Claude Code
python3 -B "$HOME/.dotfiles/_scripts/context-stack/capture_hook.py" --agent codex   # Codex
tail ~/.local/state/context-stack/capture.log                                       # one line per run, with elapsed ms
```

- **Once per session.** The hook reads `session_id` and `transcript_path` from
  stdin. If `snapshots/*/by-session/<agent>-<session_id>.json` exists, it
  exits at once (2 ms in the script, about 40 ms with interpreter start).
  Otherwise it runs
  `context_stack.py snapshot --cwd <dir> --<agent>-session <transcript> --session <agent>:<id>`.
  For Claude, `<dir>` is `$CLAUDE_PROJECT_DIR`; for Codex it is the hook's
  `cwd`. That command writes the dated snapshot and the marker, then prunes.
  The marker lives in `by-session/`, so `latest` and `previous` never pick it.
- **Not ready yet.** When the transcript does not yet hold the first request
  and its usage record (transcripts can lag), the command writes nothing and
  exits 3. The next `Stop` tries again.
- **No duplicates.** When the newest snapshot for the repository records the
  same Codex and Claude session ids and `diff` finds no change, only the
  marker is written, pointing at that snapshot (`"reused": true`). A Codex
  turn right after a Claude turn in the same checkout usually lands here.
- **Retention.** After each capture the hook keeps the newest 200 dated
  snapshots per repository, about 110 MB at this repository's size. Markers
  are about 270 bytes each and are kept.
- **Never in the way.** The whole run is capped at 10 s
  (`subprocess.run(timeout=…)`), and the settings add `"timeout": 15` as a
  harness-level guard. Every path exits 0 with empty stdout; Codex rejects
  plain text from a `Stop` hook. Errors go to the log, not to the turn.
  - On this repository the first turn of a session pays about 1.2 s once.
  - The hook script runs on Python 3.9, but `context_stack.py` needs 3.11 or
    newer. If an agent's `PATH` resolves `python3` to macOS's 3.9, the hook logs
    `needs Python 3.11+` and skips.

### `/context` without a paste

No hook input, status line field or `claude -p` output carries the `/context`
breakdown (Claude Code 2.1.310). The Agent SDK's `getContextUsage()` works only
on a session the SDK runs itself. Running `/context` inside a session,
however, writes the full markdown report into the transcript as a `system`
record with `subtype: "local_command"`. This is verified for T3 Code sessions
(`entrypoint: sdk-ts`, 2.1.289–2.1.301); the terminal CLI's record shape is
unverified.

When no `--context-report` is given, the page and `snapshot` load the newest
such report from the Claude transcript. To get measured per-skill, per-tool
and per-file counts, run `/context` in that session and reload the page. The
paste box stays for other cases. Once the hook has captured the page's Claude
session, the box says "Totals and blocks were captured automatically at
<time>". It also names the recorded `/context` report it loaded, if any.

### Turning it on

The seeds register the hook. New installs get it from
`_templates/claude/settings.json`. Codex gets it from
`STOWED/agents/.codex/hooks.json`, which is Stow-linked, so merging this repo
updates it.

On an existing Mac, `~/.claude/settings.json` belongs to the host and is not
rewritten by setup. Back it up, then append the seed's `Stop` group. The
command below is idempotent and keeps the file's mode and any existing `Stop`
hooks:

```sh
cd ~/.dotfiles
cp -p ~/.claude/settings.json ~/.claude/settings.json.before-capture-hook
new=$(mktemp)
jq --slurpfile seed _templates/claude/settings.json \
  'if (.hooks.Stop // [] | tostring | contains("capture_hook.py")) then . else .hooks.Stop = ((.hooks.Stop // []) + $seed[0].hooks.Stop) end' \
  ~/.claude/settings.json > "$new" && cat "$new" > ~/.claude/settings.json
```

Then start a new Claude Code session, finish one turn, and check
`tail -1 ~/.local/state/context-stack/capture.log`. For Codex, open `/hooks`
and trust the new `Stop` entry; Codex skips new hooks until you do.

Until the merge, `_scripts/local-config-drift-check.py` reports
`missing .claude/settings.json: hooks.Stop`. On a host that has other `Stop`
hooks (Orca's, here), it reports `differs` both before and after the merge.
The checker compares lists as a whole, as it already does for
`hooks.PreToolUse`.

## Checks

```sh
make context-stack-test        # or python3 -B _scripts/context-stack/test_context_stack.py
```

`python3 -B _scripts/check.py` runs the same suite with the rest of the repository checks.

Thirteen tests build a disposable home and repository with a synthetic Codex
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
features still diff.

Three cover automatic capture.

- The hook, fed a Stop payload, writes one snapshot and its marker, and the
  page finds that marker.
- A second run exits under 100 ms and leaves every file untouched.
- A Codex Stop for the same sessions reuses the snapshot, and an edited
  `CLAUDE.md` gets a new one.
- Bad JSON, a missing transcript and a transcript without usage yet all exit 0
  with empty stdout and leave no marker.
- Pruning keeps the newest dated files and the markers.
- A `/context` report recorded in the transcript loads without a paste, a
  quoted look-alike is ignored, and an explicit report wins.

`--write-fixture-page` renders that fixture for a look at the viewer without
real data.

## How this differs from the two earlier prototypes

`context-compare` (PR #46) and `context-explorer` (PR #45) scanned the same
files and offered three-way layout pickers; their composition and timeline
views were labelled illustrative because no runtime evidence was captured, and
the `/context` import was proposed but not built. This tool keeps the parts that
were chosen there — the layered tree, Hunks-style diffs as the detail layer,
expandable modules — and replaces the illustrative data with the agents' own
recorded requests, so the composition, the timeline and every "injected" chip
are facts about this machine.
