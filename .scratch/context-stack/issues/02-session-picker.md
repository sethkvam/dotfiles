# 02: Session picker in the page

Category: enhancement
Status: ready-for-agent
State: open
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

- [ ] Each agent card shows a dropdown of recent sessions for this directory
      with date, model, CLI version, first-request tokens and first prompt.
- [ ] Choosing a session reloads the page on that session; the URL carries the
      choice; reload and Back keep it.
- [ ] Unknown or deleted ids fall back to the newest with a visible warning.
- [ ] Discovery stays bounded (no full transcript reads for the list) and the
      list for a project with 100 transcripts builds in under 2 s.
- [ ] Tests pass under `make context-stack-test`.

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
