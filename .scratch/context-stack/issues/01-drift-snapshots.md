# 01: Drift snapshots and a snapshot diff

Category: enhancement
Status: ready-for-human
State: open
Created: 2026-10-25
Blocked by: none

## Goal

Answer "what changed in my startup context since last week, and what did it
cost" with one command. Save a dated, scrubbed snapshot of the collected data,
and diff two snapshots at the level of sources, segments and totals.

## Why

Today the page is a live view. Every config edit, plugin update or Claude
Code release changes the first request, and the only way to see the effect is
memory. The repo already treats drift as a first-class check
(`_scripts/local-config-drift-check.py` compares live settings with seeds); this
is the same idea applied to the assembled context.

## Design

### Snapshot file

`context_stack.py snapshot [--cwd DIR] [--dir DIR]` writes
`<dir>/<repoName>/<UTC timestamp>-<branch>.json`. Default `--dir` is
`~/.local/state/context-stack/snapshots`. The body is the `collect()` dict
with these changes so files stay small and diffable:

- drop `sources[].lines` and `segments[].text`; keep `digest`, `size`,
  `totalLines`, `chars`, `tokens`;
- add `schema: 1` and `tool: {version}` at the top;
- keep `evidence.*.measured`, `catalog[]` names, `tools[]` names, `warnings`.

A snapshot without a session for one agent still records the sources for that
agent with `evidence: null`, so a diff can say "no session this time".

The existing `--json` flag keeps writing the full data; `snapshot` is the
reduced form. Move the subcommand parsing to `argparse` subparsers while
keeping the current no-subcommand behaviour (write page / serve) as the
default so `make context-stack` is unchanged.

### Diff

`context_stack.py diff A B` where each of A and B is a snapshot path, or
`latest`, `previous`, or a date prefix like `2026-10-18` (resolved within the
current repo's snapshot directory). Output, per agent, in this order:

1. Totals: measured and estimated first-request tokens, with the delta.
2. Sources added, removed, or changed (`digest` differs), grouped by layer,
   each with its linking state before and after (e.g. `behavior → injected`)
   and the segment token delta when it is injected.
3. Catalog entries added or removed (skills, agents, MCP tools).
4. Tool definitions added or removed.
5. Segments whose `label` matches but `tokens` differ by more than 5 percent
   (base prompt grew, harness text changed).

Print as a compact text report; `--json` prints the structured form. Exit 0
when nothing differs, 1 on differences, 2 when a snapshot is missing or has
an unknown `schema`.

### Make targets

```make
context-stack-snapshot:   # python3 -B $(CONTEXT_STACK)/context_stack.py snapshot --cwd '$(CONTEXT_STACK_CWD)'
context-stack-diff:       # python3 -B $(CONTEXT_STACK)/context_stack.py diff $(A) $(B)  with A ?= previous, B ?= latest
```

### Viewer

Optional, only if time remains: a "Compare with snapshot" file input in the
page header that loads a snapshot JSON and marks changed rows with a chip
(`new`, `changed +N tok`, `gone`). The CLI diff is the deliverable.

## Steps

1. Factor the reduction (`slim(data)`) and the matching key (`source id`,
   `segment label + kind`) into functions beside `lighten()`.
2. Add subparsers: default (current flags), `snapshot`, `diff`.
3. Implement resolution of `latest` / `previous` / date prefix.
4. Implement the diff and the text renderer. Keep it under ~150 lines.
5. Tests, using `make_fixture`: take a snapshot, modify the fixture (edit
   `CLAUDE.md`, remove one skill, add a tool to the Claude shape), take a
   second snapshot, assert the diff reports exactly those changes and the
   exit codes. One test for `latest`/`previous` resolution.
6. Makefile targets, README section "Snapshots and drift", `.gitignore` entry
   if any snapshot can land inside the repo (it should not by default).

## Acceptance criteria

- [ ] `make context-stack-snapshot` writes a scrubbed JSON under
      `~/.local/state/context-stack/snapshots/<repo>/` with no `lines` or `text`.
- [x] `make context-stack-diff` with two snapshots prints totals, source,
      catalog, tool and segment changes with correct deltas and exit codes.
- [x] A snapshot taken before and after disabling one Codex skill in
      `config.toml` reports exactly that catalog removal.
- [x] `make context-stack` behaviour is unchanged.
- [x] Tests pass under `make context-stack-test` and `python3 -B _scripts/check.py`'s suite loader.
- [x] README documents the commands and the storage location.

## Out of scope

Automatic scheduling (issue 06 covers capture). Diffing file bodies line by
line (the live page already does that for the current state).

## Hand-off brief

Read `.scratch/context-stack/spec.md`, then this file, then
`_scripts/context-stack/context_stack.py` (`collect`, `lighten`, `main`) and
`test_context_stack.py` (`make_fixture`). Implement the snapshot and diff
subcommands as specified. Keep stdlib only. Do not change `viewer.html` unless
the optional step is reached. Report elapsed time for the test run.

## Comments

2026-10-25: Implemented the CLI deliverable; the optional viewer chip was not built.

What was built, in `_scripts/context-stack/context_stack.py`, as a new
"snapshots and drift" block after `lighten()`; existing code is unchanged
except two added lines in `main()`:

- `slim(data)` drops `sources[].lines`, `segments[].text`, `pairs[].opcodes`,
  source `note`s and skill `meta.description`, reduces `catalog[]` to name and
  path and `tools[]` to name, namespace, deferred and tokens, scrubs every
  remaining string, and prepends `schema: 1` and `tool: {version, digest}`
  (short commit and sha16 of `context_stack.py`). Unknown keys pass through.
- `write_snapshot` writes `<dir>/<repoName>/<YYYY-MM-DDTHHMMSS.mmmZ>-<branch>.json`
  with exclusive create. Milliseconds keep two quick snapshots distinct and in
  name order.
- `resolve_snapshot` handles `latest`, `previous`, a path, or a file-name prefix
  (newest match). `load_snapshot` rejects an unknown `schema`.
- `diff_snapshots` and `render_diff` (about 95 lines) report per agent: totals;
  sources `added`, `removed`, `changed` (digest or value) or `state` (load
  state or visibility), grouped by layer with the injected token delta;
  catalog and tool names; segments matched by kind and label without trailing
  `· N things` counts, reported when they move by more than 5 percent or appear
  or disappear. When one side has no session, catalog, tools and segments are
  not compared and state-only changes are suppressed. Missing keys are read with
  `.get`, so `turns` or `sessions` from issues 02 and 05 do not break it.
- `add_subcommands` adds argparse subparsers `snapshot` and `diff`. Their
  shared options default to `SUPPRESS`, so options given before the subcommand
  still apply. With no subcommand, `main()` runs the unchanged page and serve path.
- Makefile: `context-stack-snapshot`, `context-stack-diff` (`A ?= previous`,
  `B ?= latest`), optional `CONTEXT_STACK_SNAPSHOTS=DIR`. README section
  "Snapshots and drift". The architecture overview gains a snapshot-storage node
  and an updated table row. No `.gitignore` entry: snapshots land outside the
  repository unless `--dir` points inside it.
- Tests (2 new, 10 total): `test_diff_reports_exactly_the_changes_between_snapshots`
  takes snapshots on `make_fixture` and checks: one snapshot gives exit 2; two
  unchanged snapshots give exit 0; a snapshot has no `lines`, `text` or secret.
  Then it edits `CLAUDE.md`, disables Codex `shared-skill` in `config.toml`,
  adds a Claude tool, and rewrites both recorded sessions to match. Exit 1, and
  exactly these changes: Codex measured 12,345 → 12,000, `config.toml` changed,
  `shared-skill` advertised → disabled, catalog − shared-skill, Skills catalog
  segment; Claude measured 25,002 → 25,252, `CLAUDE.md` changed with a token
  delta, tools + Grep, CLAUDE.md and Tool definitions segments. The text report
  is checked too. `test_snapshot_refs_resolve_newest_first` checks `latest`,
  `previous`, a date prefix and a non-match, that snapshots with extra
  `sessions`/`turns` keys diff with exit 0, and that schema 99 gives exit 2.

Commands run and timings:

- `make context-stack-test`: 8 tests in 0.08s before, 10 tests in 0.36s after
  (0.45s wall).
- check.py's loader code, run directly: the context stack module loads 10 tests
  next to 140 from the other suites; the 10 pass in 0.39s. The full
  `python3 -B _scripts/check.py` stops after 1.6s at the known ShellCheck SC2129
  in `_scripts/bupd-updates.sh`, before its unit tests.
- Real data: `snapshot --cwd . --dir "$TMPDIR/cs-snapshots"` twice, 1.0–1.1s
  each (scan about 950 ms), 460 sources, 544 KB (699 KB before notes and
  descriptions were dropped). `diff previous latest` took 0.07s and gave "No
  differences.", exit 0. No `lines` or `text` keys and no token patterns in the
  file. `make context-stack-snapshot` and `make context-stack-diff` with
  `CONTEXT_STACK_SNAPSHOTS=$TMPDIR/cs-snapshots`: exit 0; `A=2026-09-01` exit 2.
- `make context-stack-diff` over a changed fixture prints the report; the
  command exits 1, which make shows as `Error 1` with make's own status 2.
- Default mode, HEAD against this change on the same fixture (`--output`,
  `--json`): exit code, stdout, page and JSON identical apart from
  `generatedAt` and scan ms. `make context-stack CONTEXT_STACK_PORT=4391` served
  GET `/` (4.6 MB, `window.DATA` present) after 2.3s.
- `git diff --check`: clean.

Unverified:

- First criterion, left unticked: in the sandbox, `make context-stack-snapshot`
  with the default root fails with EPERM on `~/.local/state/context-stack`. It
  now prints one line and exits 1 instead of a traceback. The same target with
  `CONTEXT_STACK_SNAPSHOTS` wrote a scrubbed JSON with no `lines` or `text`.
  Run `make context-stack-snapshot` in a normal terminal to confirm the default
  location.
- `bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md`
  fails in the sandbox: Puppeteer Chrome is blocked ("browser is already
  running" for its profile). Run it locally.
- The catalog-removal criterion is verified on the fixture only. The removal
  appears after a new Codex session is recorded, because the catalog comes from
  the recorded first request. Before that, the diff shows the `config.toml`
  change and a visibility change on the skill row (checked by hand).
- Not built: the "Compare with snapshot" viewer chip. It is optional, and
  `viewer.html` is the one file issues 02 and 05 also change.
- Snapshots are not pruned. At about 0.5 MB each, issue 06's hook should cap or
  prune them.

2026-10-25 (parent): Merged into `improve-thread-based-solution` at `8641ff53`; the combined suite passes (19 tests). The remaining unticked criteria need the owner's host, outside the agent sandbox. Run `make context-stack-snapshot` once in a Terminal outside the agent sandbox and confirm a JSON file appears under `~/.local/state/context-stack/snapshots/.dotfiles/`.
