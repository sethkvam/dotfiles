# 02: Session picker in the page

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
Created: 2026-10-25
Blocked by: none

## Goal

Let the page choose which Codex rollout and which Claude transcript it reads,
from a list of recent sessions for the directory, without CLI flags. Compare a
session before and after a configuration change by switching the dropdown.

## Why

`find_codex_rollout` and `find_claude_transcript` take the newest matching
session. After a config edit the newest session may be the one that tested
the edit, or an unrelated one in a worktree. The `--codex-session` and
`--claude-session` flags exist but mean restarting the server and knowing a
filename.

## Design

### Server side

- New function `list_sessions(scan) -> dict` returning, per agent, up to 30
  candidates sorted newest first. Each entry: `path`, `id` (rollout filename
  stem / transcript stem), `started` (ISO, from `session_meta.timestamp` or
  the first record's `timestamp`), `cwd` (recorded), `model`, `cliVersion`,
  `firstPrompt` (first user message, scrubbed, cut to 120 chars), `rank`
  (2 exact cwd match, 1 same repository, 0 other worktree of the same main
  repo), `measured` (first-request tokens, when cheap to read; otherwise
  `null`), `sizeBytes`.
- Reuse the existing discovery loops; factor the per-file header read into
  one helper each so `find_*` and `list_sessions` cannot drift apart. Reading
  must stay bounded: only the first record for Codex, the first 4 MB for
  Claude, as today.
- Serve mode gains query parameters: `/?codex=<id>&claude=<id>`. Unknown ids
  fall back to auto-select and add a warning. Add `sessions` to the collected
  data so the page can render the list; when writing a static page, include
  the list too (it is small).
- Add `GET /api/sessions` returning the list as JSON so the page can refresh
  the dropdown without a full rescan. Keep the handler loopback only.

### Page side

- In each agent card: a `<select>` listing sessions as
  `2026-10-24 23:45 · gpt-6.1-sol · 0.163 · 38,645 tok · "first prompt…"`,
  with the auto-selected one marked `(newest)`. Changing it navigates to the
  same URL with the query parameter set, so reload and Back work.
- Persist the last explicit choice per repo in `localStorage`
  (`context-stack:<mainRepo>:sessions`), but only apply it when the id still
  exists in the list.
- A "newest" button clears the choice.
- Static page mode (`file://`): the select is disabled with a tooltip that
  names the `--codex-session` flag.

## Steps

1. Factor header readers out of `find_codex_rollout` and
   `find_claude_transcript`; add `list_sessions`.
2. Thread `sessions` and the chosen ids through `collect()` and the handler.
3. Dropdowns, URL handling and persistence in `viewer.html`.
4. Tests: fixture with two Codex rollouts and two Claude transcripts of
   different ages; `list_sessions` orders and ranks them; `collect` with an
   explicit id picks that one; an unknown id warns and falls back.
5. README: one paragraph under "Where the evidence comes from".

## Acceptance criteria

- [x] Each agent card shows a dropdown of recent sessions for this directory
      with date, model, CLI version, first-request tokens and first prompt.
- [x] Choosing a session reloads the page on that session; the URL carries the
      choice; reload and Back keep it.
- [x] Unknown or deleted ids fall back to the newest with a visible warning.
- [x] Discovery stays bounded (no full transcript reads for the list) and the
      list for a project with 100 transcripts builds in under 2 s.
- [x] Tests pass under `make context-stack-test`.

## Out of scope

Comparing two sessions of the same agent side by side (issue 01's diff covers
that via snapshots). Subagent transcripts (issue 03).

## Hand-off brief

Read `.scratch/context-stack/spec.md`, then this file, then
`find_codex_rollout`, `find_claude_transcript`, `collect`, and the serve
handler in `_scripts/context-stack/context_stack.py`, and the header/agent
card markup in `viewer.html`. Implement the server list, the query
parameters, and the dropdowns. Keep file reads bounded. Report elapsed time
for `list_sessions` on the real `~/.claude/projects/-Users-kvams--dotfiles`
directory in your summary.

## Comments

### 2026-10-25 · implementation (Claude Code subagent, worktree `t3-0aaf67ba`)

**Built.**

- `context_stack.py`, new block "session discovery" next to the old `find_*`:
  - `session_scope` and `session_rank` hold the ranks: 2 this directory, 1
    this checkout or the main one (or a subfolder), 0 another worktree from
    `git worktree list`. The deepest matching directory wins.
  - Header readers: `codex_rollout_head` (first record only) and
    `claude_transcript_head` (at most the first 4 MB; parses only `user`,
    `assistant`, `api-request` and `api-request-shape` records, and stops
    once a shape and a reply are seen).
  - Candidate lists: `codex_candidates` and `claude_candidates`.
    `codex_rollout_summary` reads up to the first `token_count` for listed
    rollouts only.
  - `find_codex_rollout` and `find_claude_transcript` now share
    `_auto_session` and the readers with `list_sessions`, so the `auto` entry
    and `find_*` cannot drift. On real data both agree for both agents.
  - `choose_session` resolves `codex_id` / `claude_id`. Ids are only matched
    against discovered file names, never turned into paths. An unknown id
    falls back to the newest (or the `--*-session` file) and adds a warning.
  - `collect()` gains `codex_id` / `claude_id` and a `sessions` key:
    `{codex: [...], claude: [...], selected: {codex, claude}}`.
  - `main()` changes only `build(codex_id, claude_id)`. Inside `Handler`:
    `/?codex=&claude=`, `GET /api/sessions` (JSON), `live: true` on served
    data, and a 403 for any `Host` other than `127.0.0.1` / `localhost`
    (DNS-rebinding guard; the socket was already loopback only).
- `viewer.html`: a "session picker" block plus two `appendSessionPicker` calls
  in `renderHeader`.
  - The select groups sessions as this directory / this repository / other
    worktrees, using the issue's label format plus `(newest)`.
  - Changing it navigates with the query parameter. The **newest** button
    clears that agent's choice.
  - Each explicit choice stores the full URL state in
    `context-stack:<mainRepo>:sessions`. A stored choice is reapplied on a
    fresh load only while still listed, never on Back/Forward.
  - Lists refetch from `/api/sessions` when the tab regains focus (at most
    every 5 s).
  - `autocomplete="off"` stops the browser restoring a stale select value on
    Back.
  - Static pages: select and button disabled, with a tooltip naming
    `--codex-session` / `--claude-session`.
- Tests (8 → 10). The fixture gains `rollout-b` (older, subfolder, scrubbed
  secret in its prompt), `s0` (older), a sibling git worktree with a newer
  rollout and transcript, a spawned guardian rollout, a rollout from another
  folder, and `s1/subagents/agent-a1.jsonl`.
  - `test_session_list_orders_ranks_and_describes` checks order, ranks, the
    `auto` mark, exclusions and the described fields.
  - `test_explicit_session_ids_and_fallback` checks that explicit ids load
    and that unknown or `../` ids fall back with warnings.
  - Each of six code mutations fails at least one test: spawned filter off,
    recursive glob, auto rule `>= 0`, no worktree scope, id lookup off, first
    prompt off.

**Behaviour changes to note at merge.**

- Auto-select is now "newest by last write among rank ≥ 1".
  - Codex used to prefer exact cwd/repo/main matches over subfolders, and
    counted sessions launched in a *parent* directory (e.g. `~`). Those no
    longer count.
  - Claude used to scan only the four exact slugs. It now also scans
    subfolder slugs and confirms each by the recorded `cwd`.
- Codex rollouts with `parent_thread_id` or `source.subagent` are never
  sessions. On this machine 3 of the 4 `~/.dotfiles` rollouts after the main
  one are guardian reviews (CLI 0.163.0, `thread_source: guardian_review`).
  This is also an answer to issue 03 research item 2, though only for
  guardian threads.
- The old `find_claude_transcript` check `shape and assistant or
  "type": "assistant"` had an operator-precedence slip. It is replaced by
  parsed records (shape and reply).

**Commands and timings** (real home, cwd `/Users/kvams/.dotfiles`: 319
rollouts, 98 transcripts in `-Users-kvams--dotfiles`, 111–113 transcript
candidates with worktrees, 42 worktrees):

- `list_sessions`: 77 / 57 / 57 ms, then 63 / 49 / 49 ms on a later run.
  Codex lists 4 (1 this directory, 3 other worktrees). Claude lists 30.
  - Scope (`git worktree list`): 19–35 ms. Codex placement: 30–93 ms. Claude
    globbing: 2–8 ms.
  - Worst case, every candidate described (`limit=10000`): 143–188 ms, with
    92–94 of 111–113 transcripts loadable.
- From this worktree: this session ranks 2, `~/.dotfiles` 1, and siblings 0.
  `list_sessions` takes 75 ms.
- `collect()` for `~/.dotfiles`: 951 / 955 / 936 ms at `HEAD`, and
  979 / 968 / 988 ms with this change (about +30 ms).
- `make context-stack-test`: 10 tests OK in 0.20 s (0.27 s wall).
  `git diff --check`: clean.
- Smoke test: `context_stack.py --cwd . --output $TMPDIR/cs-static/index.html`
  produced 460 sources and 412 pairs in 1.14 s.
- Served on port 4362 for `~/.dotfiles` and checked with `curl` and the
  preview's incognito profile:
  - `/api/sessions` returns 200 in 0.21 s; a foreign `Host` gets 403; an
    unknown route gets 404.
  - An explicit older pair loads both sessions (gpt-6-astra 35,333 /
    haiku 36,722).
  - `?codex=rollout-gone&claude=../../.codex/config` loads the newest and
    shows both warnings.
  - In the browser: the dropdown change loads the session and puts it in
    the URL; reload keeps it.
  - Back returns to the newest without re-applying the stored choice, and
    the select shows the loaded session (after the `autocomplete` fix).
  - A fresh visit to `/` reapplies the stored choice. Both **newest**
    buttons clear their agent's choice.
  - Focus triggers one `/api/sessions` fetch (201 ms).
  - The static page served by `http.server` on port 4363 shows both
    selects disabled with the flag tooltip, and makes no API calls.
- Both servers were stopped afterwards. Check scripts were kept out of the
  repo.

**Not done.** The architecture overview row still holds (same inputs,
targets and checks), so it is unchanged. The phone layout of the cards with
the picker was not checked.

2026-10-25 (parent): Merged into `improve-thread-based-solution` at `46438746`; the combined suite passes (19 tests). All acceptance criteria are verified; closing.
