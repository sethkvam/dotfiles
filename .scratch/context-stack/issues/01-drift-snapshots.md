# 01: Drift snapshots and a snapshot diff

Category: enhancement
Status: ready-for-agent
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
- [ ] `make context-stack-diff` with two snapshots prints totals, source,
      catalog, tool and segment changes with correct deltas and exit codes.
- [ ] A snapshot taken before and after disabling one Codex skill in
      `config.toml` reports exactly that catalog removal.
- [ ] `make context-stack` behaviour is unchanged.
- [ ] Tests pass under `make context-stack-test` and `python3 -B _scripts/check.py`'s suite loader.
- [ ] README documents the commands and the storage location.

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
