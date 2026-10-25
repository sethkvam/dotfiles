# 04: Skill cabinet hand-off

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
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

- [x] Skill rows in the context stack link to the cabinet's Library with the
      skill panel open, when the cabinet database exists.
- [x] `make cabinet-context-cost` writes `data/context-cost.json`; the cabinet
      Library shows per-agent catalog-line estimates and measured values
      with the `≈` rule from the spec.
- [x] A skill disabled in Codex `config.toml` shows "not listed" for Codex
      in the cabinet after refresh.
- [x] Both test suites pass (`make context-stack-test`, `bun test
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

2026-10-25: Implemented both sides, the Makefile target, docs and tests.

Facts checked first. The cabinet database is
`_experiments/skill-catalog/data/catalog.sqlite3` (the real one is in the main
checkout), `data/` is ignored by `_experiments/skill-catalog/.gitignore`, and
`skills.path` is the absolute `realpathSync` of `SKILL.md`, with
`id = sha256(path)[:24]`. With the cabinet's WAL sidecars present, Python opens
it with `file:…?mode=ro` in about 15 ms.

Context stack (`_scripts/context-stack/`):

- New "skill cabinet hand-off" block between `cmd_diff` and `render`:
  `cabinet_skills` reads `skills` read-only, and `link_cabinet` adds one key,
  `meta.cabinet` (`id`, `match`: `path`/`name`/`none`/`no-db`, `url`). Matching
  uses the resolved path first, then a name only one listed Library row has.
  Otherwise the link is `#library?q=<name>`. `skills_cost`,
  `render_skills_cost`, `report_skill_tokens` (same table rules as the viewer's
  `parseReport`) and `cmd_skills_cost` complete the block.
- `skills-cost [--json]` is a subparser in `add_subcommands`. Each row has
  `state`, `tokens` (≈), `measured` (the `/context` figure and its text, Claude
  only), `visibility`, `listed`, `cabinetId`, `path` and `basis`. `listed`
  is `false` when settings now hide a skill the recorded catalog still has.
  That is how "disabled in `config.toml`" shows before a new Codex session.
- `main()`: `--cabinet-db` (default: next to the checkout running the tool) and
  `--cabinet-url`, plus one `link_cabinet` line in `build()`. Snapshots are
  unchanged; `skills-cost` does not read them, because they carry no per-skill
  measurement.
- `viewer.html`: a **cabinet ↗** link in each skill cell, and **Open in
  cabinet** with the match basis in the inspector.

Cabinet (`_experiments/skill-catalog/`): `GET /api/context-cost` reads
`context-cost.json` next to the database, returns `{}` without it, and returns
a 400 with a refresh hint when it is malformed. The Library rows (a list, not a
table) get a third grid column of chips: `Codex ≈N`, `Claude N` when measured,
or grey `not listed` / `no session`, with the basis on hover. A note under
the Library heading gives the source directory, the time and the refresh
command. The panel gets an **In context** section, which shows the estimate
beside a measured value without summing them. `#library?skill=<id>` opens the
panel, on load and on hash change. `#library?q=<text>` fills the search.
Closing the panel drops the query from the address. An unknown id shows a toast.

Commands and timings:

- Baseline on 8641ff53 before edits: `make context-stack-test` 10 OK in 0.79s;
  `bun test _experiments/skill-catalog/catalog.test.ts` (Bun 1.4.4 via mise)
  28 pass in 8.98s.
- After: `make context-stack-test` 11 OK in 0.65s; cabinet 29 pass, 0 fail
  in 4.27s. No test failed for lack of Unix sockets. Those tests are in
  `later.test.ts`, which this change does not touch.
- `skills-cost --cwd ~/.dotfiles` against the main database took 1.14s for 412
  rows, 365 with a cabinet id. The 47 without one are Claude skills under
  `~/.claude/plugins/synced`, which the cabinet does not index; they get the
  name search. `make cabinet-context-cost` took 1.15s, wrote the ignored file,
  and left `git status` clean of data.
- Real-data smoke test (`--cwd . --output $TMPDIR/cs.html`) took 1.24s.
  `git diff --check` is clean.
- Browser check (T3 preview, `preview_evaluate`) against a disposable cabinet
  on port 4390 (`--db $TMPDIR/cab/…`; ids are path hashes, so they match the
  real catalog), with a synthetic `/context` report:
  - the deep link opened the `animate` panel;
  - chips read `Codex ≈74` and `Claude 96`, and a `~110` report value kept its
    notation;
  - the Claude-disabled `domain-modeling` row read `not listed`;
  - the context stack page on 4391 linked both cells and the inspector to
    `#library?skill=<id>`, and clicking the link did not select the row.

Notes and gaps:

- The issue assumed a cabinet browser test harness. There is none, so the
  deep link is checked by hand as above, not by a test.
- "Disabled in Codex `config.toml`" is verified in two parts. The fixture test
  disables the shared skill in `config.toml` without a new session and gets
  `listed: false`. In the browser, `listed: false` rows render as `not listed`.
  I did not edit the real `config.toml`.
- `validate-mermaid.sh` cannot run in the sandbox: Chrome does not start
  (Puppeteer reports "browser is already running", even with a fresh profile).
  A structural check found every edge endpoint defined. Run the validator
  locally.
- The phone layout (chips wrap under the name below the breakpoint) was not
  viewed at phone size.
- The cabinet AGENTS.md TypeSafe guidance was not used: this is exact
  lookup and display, with no inference.

2026-10-25 (parent): Merged into `improve-thread-based-solution` at `861155ba`; the combined suite passes (19 tests). All acceptance criteria are verified; closing.
