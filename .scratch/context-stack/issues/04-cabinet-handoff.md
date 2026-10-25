# 04: Skill cabinet hand-off

Category: enhancement
Status: ready-for-agent
State: open
Created: 2026-10-25
Blocked by: none (reuse issue 01's `snapshot` if it has landed; otherwise use `--json`)

## Goal

Close the loop between deciding which skills are enabled (the skill cabinet,
`_experiments/skill-catalog`) and seeing what each decision costs in the
first request (the context stack). Two links:

1. From a skill row in the context stack to the same skill in the cabinet.
2. In the cabinet's Library, an "in context" column with the catalog-line
   token estimate per agent and a "measured" value when a `/context` report
   or snapshot supplies one.

## Why

The cabinet writes links, visibility settings and config entries; the context
stack shows that a skill costs ~N tokens of catalog text in every request
whether or not it is used. Today the owner has to open both and match by
name. The two tools already read the same roots (`~/.codex/skills`,
`~/.agents/skills`, `~/.claude/skills`, plugin caches).

## Facts

- Cabinet server: `bun _experiments/skill-catalog/catalog.ts serve --port 4317`,
  loopback and a Tailscale origin. Routes: `GET /api/catalog`,
  `GET /api/skill?id=…` (row from `skills`), `GET /api/configs`, `POST /api/scan`.
  Skill details open in a side panel from the Library tab (`#library`); the
  page uses URL fragments for tabs. `static/app.js` calls `/api/skill?id=`.
- Cabinet `skills` table: `id`, `name`, `path` (UNIQUE), `origin`,
  `content_hash`, `available`, `family`, `superseded_by`; `exposures` table:
  `skill_id`, `agent` (`codex`/`claude`), `scope`, `path`, `state`.
- Context stack skill sources: `kind == "skills"`, `label` = skill name,
  `path` = the `SKILL.md`, `resolved` = symlink target when different,
  `evidence.state` (`advertised`, `disabled`, `absent`), `evidence.tokens`
  (catalog line estimate), `meta.description`, `meta.root`.
- Both tools resolve symlinks; match on the resolved `SKILL.md` path first,
  then on name.

## Design

### Context stack side

- Add `--cabinet-url` (default `http://127.0.0.1:4317`) and a per-row link
  "Open in cabinet" on skill rows: `<cabinet>/#library?skill=<id>` where
  `id` comes from a cabinet lookup. To avoid a runtime dependency, the
  context stack reads the cabinet SQLite directly when
  `_experiments/skill-catalog/data/catalog.sqlite3` exists (`sqlite3` is
  stdlib), maps resolved path → `skills.id`, and embeds the ids in the data.
  No database: links fall back to `#library?q=<name>`.
- Export: `context_stack.py skills-cost [--json]` prints, per skill and
  agent, `state` and `tokens`, plus the measured per-skill number when a
  `/context` report is given with `--context-report`. This is the file the
  cabinet reads.

### Cabinet side

- Library tab: new column "Context" with two chips, `Codex ≈N` and
  `Claude ≈N` (or `N` without `≈` when measured), grey "not listed" when the
  skill is not in that agent's catalog. Source: a JSON file at
  `_experiments/skill-catalog/data/context-cost.json` produced by
  `skills-cost --json`, loaded by a new `GET /api/context-cost` route that
  returns `{}` when the file is missing. The cabinet never runs Python
  itself; the Makefile adds `cabinet-context-cost` which runs
  `skills-cost --json > data/context-cost.json`.
- The skill side panel shows the same numbers with a "Refresh via
  `make cabinet-context-cost`" note and the file's timestamp.
- Deep link: `#library?skill=<id>` opens that skill's panel on load (today
  only the tab fragment is handled).

## Steps

1. Context stack: cabinet id lookup, "Open in cabinet" link, `skills-cost`.
2. Cabinet: `/api/context-cost`, Library column, panel numbers, deep link.
3. Makefile: `cabinet-context-cost`. `data/` is already ignored by the
   cabinet; confirm the JSON lands there.
4. Tests. Context stack: `skills-cost --json` on the fixture lists the
   shared skill once per agent with the expected states; cabinet lookup with
   a synthetic SQLite maps the symlinked skill to one id. Cabinet
   (`catalog.test.ts`): `/api/context-cost` returns `{}` without the file and
   the parsed file with it; the deep link opens the panel (existing browser
   test harness).
5. READMEs of both tools: one paragraph each.

## Acceptance criteria

- [ ] Skill rows in the context stack link to the cabinet's Library with the
      skill panel open, when the cabinet database exists.
- [ ] `make cabinet-context-cost` writes `data/context-cost.json`; the cabinet
      Library shows per-agent catalog-line estimates and measured values
      with the `≈` rule from the spec.
- [ ] A skill disabled in Codex `config.toml` shows "not listed" for Codex
      in the cabinet after refresh.
- [ ] Both test suites pass (`make context-stack-test`, `bun test
      _experiments/skill-catalog/catalog.test.ts`).

## Out of scope

Writing enablement changes from the context stack. Live two-way sync; the
JSON file refresh is manual by design (spec decision 6).

## Hand-off brief

Read `.scratch/context-stack/spec.md`, this file, the context stack's
`scan_skill_roots` and `link`, and the cabinet's `catalog.ts` routes around
line 1470 plus `static/app.js` near the `/api/skill` call. Implement both
sides. Use the Bun version pinned by mise for cabinet tests. Report elapsed
times for both suites.

## Comments
