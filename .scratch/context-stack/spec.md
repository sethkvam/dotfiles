# Context stack: roadmap specification

Standing decisions and shared facts for the six follow-up efforts to the
context stack viewer (`_scripts/context-stack/`). Each effort is one issue in
`issues/` and is written so a subagent can take it with no other context than
this file, the issue, and the code. Task progress lives in the issues.

## What exists today (2026-10-25)

- `_scripts/context-stack/context_stack.py` (~980 lines, Python 3.11+, stdlib
  only). `collect(cwd, home, codex_session, claude_session, context_report,
  exclude_claude_session)` returns one dict; `render(data)` embeds it in
  `viewer.html` at the `/*__DATA__*/` placeholder; `main()` writes the page,
  optionally `--json`, optionally `--serve PORT` (rescans on every GET of `/`).
- `_scripts/context-stack/viewer.html` (~720 lines, vanilla JS, no build). State
  persists in `localStorage` under `context-stack:<mainRepo>`.
- `_scripts/context-stack/test_context_stack.py`: 8 tests on a synthetic home,
  repo, Codex rollout and Claude transcript built by `make_fixture(root)`. Run
  with `make context-stack-test`; `python3 -B _scripts/check.py` includes it.
- `make context-stack` (serve, `CONTEXT_STACK_CWD`, `CONTEXT_STACK_PORT`),
  `make context-stack-page` (write file), `make context-stack-test`.
- README: `_scripts/context-stack/README.md`. Architecture node:
  `_docs/architecture/system-overview.md` (`_scripts_context_stack`).

### Data model (the `collect()` dict)

| Key | Shape |
| --- | --- |
| `sources[]` | one per file or setting on disk: `id` (`s-` + sha16 of `agent|key|path`), `agent` (`codex`/`claude`), `layer` (runtime, global, shared, repo, folder, session), `kind` (prompt, harness, instructions, memory, skills, tools, mcp, agents, hooks, rules, plugins, settings, environment, user, other), `key`, `label`, `path`, `resolved`, `exists`, `size`, `digest` (sha16 of raw), `lines[]`, `language`, `note`, `visibility`, `value`, `meta`, `evidence` (filled by `link()`: `state`, `segment`, `detail`, `tokens`) |
| `pairs[]` | one per matching Codex/Claude source: `codex`, `claude` source ids, `status` (shared, same, differs, codex-only, claude-only), `added`, `removed`, `opcodes` from `difflib` |
| `evidence.codex` / `evidence.claude` | `None` or: `agent`, `path`, `session`, `model`, `segments[]`, `tools[]`, `catalog[]`, `measured` (`tokens`, `source`, `window`) or `None`, `warnings[]`, `estimatedTotal` |
| `segments[]` | request blocks in order: `id` (`<agent>-seg-<n>`), `order`, `role`, `kind`, `layer`, `label`, `chars`, `tokens` (chars ÷ 4), `text` (scrubbed), `record` (transcript line), `meta` |
| top level | `generatedAt`, `cwd`, `repo`, `mainRepo`, `home`, `repoName`, `branch`, `layers`, `kinds`, `contextReport`, `warnings`, `scanMs`, `versions` |

### Evidence formats

- **Codex rollout** `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`. Line 1 is
  `session_meta` (`payload.cwd`, `cli_version`, `base_instructions`, `git`).
  `event_msg` records with `payload.type == "token_count"` carry
  `payload.info.last_token_usage` (`input_tokens`, `cached_input_tokens`,
  `cache_write_input_tokens`, `output_tokens`, `reasoning_output_tokens`,
  `total_tokens`) and `model_context_window`; one per model call, so a long
  session has hundreds (280 in the 2026-10-24 rollout). Only the first is used
  today. CLI ≤ 0.163 records no tool definitions.
- **Claude transcript** `~/.claude/projects/<slug>/<sessionId>.jsonl`, where
  `<slug>` is the launch path with `/` and `.` replaced by `-`. Worktree
  sessions use the worktree path slug for the transcript and the main repo slug
  for `memory/`. Records: `api-request`, `api-request-shape`, `api-request-blob`,
  attachments, `user`, `assistant` (`message.usage.input_tokens`,
  `cache_creation_input_tokens`, `cache_read_input_tokens`, `output_tokens`,
  `message.model`, `timestamp`); one assistant record per model call (194 in the
  largest local session). Only the first is used today. A sibling directory
  `<sessionId>/` holds `tool-results/`. Where subagent transcripts land is
  unverified; see issue 03.
- **Measured vs estimated.** Measured numbers come from the agents' own usage
  records and are shown without `≈`. Estimates are `chars ÷ 4` and always carry
  `≈`. The two are never summed. This rule holds for every new view.

### Linking

`link(scan, evidence)` marks a source `injected` when its raw text appears
verbatim in a segment (first 4000 chars, then whitespace-normalised 1500),
`advertised` when its name is in the catalog, `behavior` for settings, hooks,
rules and plugins, `disabled`, `absent`, `referenced` (memory) or `unknown`.

## Standing decisions

1. **Stdlib only, single file viewer.** No pip, no npm, no build step. The page
   must keep working from `file://`.
2. **Read only.** The tool never writes agent configuration, never launches an
   agent, and never calls a model API. Hooks (issue 06) may write snapshot
   files under the tool's own data directory only.
3. **Private output stays ignored.** Everything generated lands in
   `_scripts/context-stack/` paths covered by its `.gitignore`, or under
   `~/.local/state/context-stack/`. Snapshots contain the first request of a
   real session and pass through `scrub()` before being written.
4. **Every number has a provenance.** New UI shows where a number came from
   (transcript record, token_count event, `/context` paste, estimate) on hover
   or in the inspector, as the current views do.
5. **Tests build their own world.** Extend `make_fixture(root)` rather than
   reading the real home. Tests that need a second session or a subagent
   transcript add synthetic files to the fixture. Add only tests that would
   catch a regression a user would notice; do not add tests per branch.
6. **The cabinet stays the writer.** Issue 04 links to the skill cabinet
   (`_experiments/skill-catalog`) for enablement changes. The context stack
   never edits skill links or settings.
7. **Codex and Claude stay symmetric where the data allows.** Each feature
   says explicitly what it does when one agent lacks the evidence (no session,
   CLI too old) and renders that gap rather than hiding it.

## Delegation plan

| Order | Issue | Blocked by | Parallel with |
| --- | --- | --- | --- |
| 1 | [01 drift snapshots](issues/01-drift-snapshots.md) | none | 02, 05 |
| 1 | [02 session picker](issues/02-session-picker.md) | none | 01, 05 |
| 1 | [05 per-turn growth](issues/05-per-turn-growth.md) | none | 01, 02 |
| 2 | [03 subagent contexts](issues/03-subagent-contexts.md) | 02 | 04, 06 |
| 2 | [04 cabinet hand-off](issues/04-cabinet-handoff.md) | none, but after 01 lands to reuse `snapshot` | 03, 06 |
| 2 | [06 automatic capture hook](issues/06-capture-hook.md) | 01 | 03, 04 |

Issues 01, 02 and 05 touch different functions and different parts of the
viewer; the only shared file is `viewer.html`, so run them in separate
worktrees and merge in number order. Each issue's "Hand-off brief" section is
the text to give a subagent.

Common checks for every issue:

```sh
make context-stack-test
python3 -B _scripts/context-stack/context_stack.py --cwd . --output "$TMPDIR/cs.html"   # real data smoke test
git diff --check
```

If an issue changes what the tool consumes or produces, update the README's
"What it shows" or "Where the evidence comes from" sections and, if a package
boundary or managed target changes, the architecture overview row.
