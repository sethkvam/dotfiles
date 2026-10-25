# 06: Automatic capture hook

Category: enhancement
Status: ready-for-human
State: open
Created: 2026-10-25
Blocked by: 01

## Goal

Make the measured overlay automatic. When a Claude Code or Codex session
starts or ends, record a snapshot of that session's first request so the
page and the drift diff (issue 01) have fresh data without a manual paste.
Keep the `/context` paste box for the numbers only `/context` can give.

## Why

The `/context` overlay is the only source of measured per-skill, per-tool
and per-agent counts, but it needs a human to run a slash command and paste.
Totals and the block breakdown do not need `/context`: they are in the
transcript. A hook can snapshot those as soon as the first turn is written,
so the drift history fills itself in.

## Research first (write the answers under Findings)

1. **Can `/context` be captured without a paste?** Check the Claude Code
   docs for hooks (`https://code.claude.com/docs/en/hooks`), the status line
   JSON (`context_window` fields), and `claude -p` output formats. As of
   2.1.309 the owner knows of no file or event that carries the `/context`
   report; confirm or refute. If a path exists (for example a `/context`
   command that accepts an output file, or a hook event carrying the
   breakdown), design around it and drop the "paste" fallback.
2. **Hook inputs.** Confirm the fields `SessionStart`, `SessionEnd` and
   `Stop` hooks receive on stdin (`session_id`, `transcript_path`, `cwd`,
   `hook_event_name`, `reason`) in the installed version.
3. **Codex hooks.** `~/.codex/hooks.json` exists in this setup. Confirm which
   events Codex CLI offers (session start/end) and what they pass (rollout
   path, cwd).
4. **Timing.** On `SessionStart` the transcript has no first request yet.
   Decide between `Stop` (first assistant turn finished; fires every turn,
   so the hook must exit fast when a snapshot for the session exists) and
   `SessionEnd`. Recommendation to validate: `Stop` with an early-exit
   marker file per session id.

## Design

- New script `_scripts/context-stack/capture_hook.py`, stdlib only, reads
  the hook JSON from stdin, and runs
  `context_stack.py snapshot --cwd <cwd> --claude-session <transcript_path>`
  (or `--codex-session`) into `~/.local/state/context-stack/snapshots/`.
  Exit 0 always; never block the agent. Log one line per run to
  `~/.local/state/context-stack/capture.log` with elapsed time. Hard cap the
  run at 10 s (`subprocess.run(timeout=10)`); on timeout, log and exit 0.
- Early exit: if `snapshots/<repo>/by-session/<session_id>.json` exists,
  exit before importing anything heavy. The snapshot command writes that
  marker in addition to the dated file.
- Settings seed: add the hook to `_templates/claude/settings.json` as
  `"Stop": [{"hooks": [{"type": "command", "command": "python3 -B \"$HOME/.dotfiles/_scripts/context-stack/capture_hook.py\""}]}]`
  (the repository path is the Stow source of truth). This changes the seed,
  so `_scripts/local-config-drift-check.py` will report drift on existing
  hosts until the live settings are merged; say so in the README and in
  `_docs/setup.md`'s local-ownership section. Do not edit the live
  `~/.claude/settings.json` from the agent sandbox; it is a denied write
  path. Give the owner the exact merge step.
- Codex: if research finds a session hook, add the matching entry to the
  tracked `hooks.json` seed; otherwise record "no Codex session hook in CLI
  <version>" in the README and leave Codex to the manual snapshot.
- Page: when snapshots exist for the current session, the `/context` paste
  box gains a line "Totals and blocks were captured automatically at <time>;
  paste a `/context` report for per-skill measured counts."

## Steps

1. Research; write Findings.
2. `capture_hook.py` with early exit, timeout, log.
3. `snapshot` writes the by-session marker (coordinate with issue 01's
   file naming).
4. Seed change in `_templates/claude/settings.json`; drift checker still
   passes on a seed-matching fixture (`_scripts/test-local-config.py`).
5. Tests: feed a synthetic hook JSON for a fixture transcript and assert
   the snapshot and marker appear; a second run exits in under 100 ms
   without rewriting; a transcript path that does not exist logs and exits 0.
6. README section "Automatic capture", setup doc note.

## Acceptance criteria

- [ ] After one turn in a new Claude Code session in this repo, a snapshot
      for that session exists under `~/.local/state/context-stack/`.
- [ ] The hook never delays a turn by more than 10 s and never fails the
      turn (exit 0 on every error path), verified by the tests and one real
      session.
- [x] The seed and the drift checker agree; the merge step for existing
      hosts is documented.
- [x] Findings state whether `/context` can be exported, with the doc URL
      checked and the version.
- [x] Tests pass under `make context-stack-test`.

## Out of scope

Uploading anything. Running on every tool call. Capturing `/context` if
research finds no supported path; the paste stays.

## Hand-off brief

Read `.scratch/context-stack/spec.md`, this file, issue 01 (the `snapshot`
command you depend on), `_templates/claude/settings.json`,
and `_scripts/local-config-drift-check.py`. Do the research first and write Findings. Implement the hook
script and the seed change; do not modify files under `~/.claude/` directly.
Report elapsed time of the hook on a real transcript.

## Findings

Checked 2026-10-25 against Claude Code 2.1.310 and codex-cli 0.164.0
(`claude --version`, `codex --version`). The network allowed the doc fetches.

1. **`/context` without a paste: partly.** No hook event and no status line
   field carries the breakdown.
   - Hooks (https://code.claude.com/docs/en/hooks): no input has per-category
     counts. The only token field is `context_tokens`, which is a total. It
     appears on `SessionStart` (resume or fork) and `PreModelSwitch`.
   - Status line (https://code.claude.com/docs/en/statusline): `context_window`
     has `total_input_tokens`, `total_output_tokens`, `context_window_size`,
     `used_percentage`, `remaining_percentage` and `current_usage` (input,
     output, cache creation, cache read). These are totals from the last
     response, with no skills, tools or memory rows.
   - `claude -p` (https://code.claude.com/docs/en/headless): `/context` is not
     in the list of commands that work in `-p`. `claude --help` has no
     context-export flag.
   - `/context [all]` (https://code.claude.com/docs/en/commands) has no
     output-file option.
   - The Agent SDK has `getContextUsage()`, and a `/context` prompt sends back a
     `context_usage` field (https://code.claude.com/docs/en/agent-sdk/typescript).
     Both work only on a query the SDK itself runs. That means launching an
     agent, which standing decision 2 rules out, and it cannot read the
     interactive session that runs the hook.
   - **The path that does exist:** when `/context` runs inside a session,
     Claude Code writes the whole markdown report into the transcript. It is a
     `{"type": "system", "subtype": "local_command"}` record whose `content`
     is `<local-command-stdout>## Context Usage …` with the category, MCP tool,
     custom agent, memory file and skill tables. The four such records in
     `~/.claude/projects` are all from T3 Code sessions (`entrypoint: sdk-ts`,
     2.1.289–2.1.301). None comes from the terminal CLI, so the CLI's record
     shape is unverified.
   - Design consequence: the page and `snapshot` read the newest recorded
     report from the session transcript when no `--context-report` is given.
     Running `/context` in the session is then enough, with no copy and paste.
     The paste box stays for CLI sessions (unverified) and for reports from
     elsewhere. This is still manual: someone has to run `/context`.
2. **Claude hook inputs** (hooks doc, "Common input fields", "Stop input",
   "SessionEnd input"):
   - Every event gets `session_id`, `transcript_path`, `cwd`,
     `hook_event_name`, `permission_mode`, and `prompt_id` once there is user
     input.
   - `SessionStart` adds `source` (`startup`, `resume`, `clear`, `compact`,
     `fork`) and `model`.
   - `Stop` adds `stop_hook_active`, `last_assistant_message`,
     `background_tasks` and `session_crons`. `Stop` fires when the main agent
     finishes responding. It does not fire after a user interrupt, and API
     errors fire `StopFailure` instead.
   - `SessionEnd` adds `reason` (`clear`, `resume`, `logout`,
     `prompt_input_exit`, `other`) and has a 1.5 s default budget.
   - Command hooks time out after 600 s by default. On `Stop`, exit 2 blocks the
     stop; any other non-zero exit is a non-blocking error.
   - `CLAUDE_PROJECT_DIR` is set to the launch directory.
   - The docs warn that the transcript "may lag the in-memory conversation".
   - Real `hook_success` attachments in 457 local transcripts (version 2.1.309
     and earlier) show `PreToolUse`, `PostToolUse`, `Stop` (1,516),
     `PostToolUseFailure` and `SessionStart` (906) firing. `SessionEnd` runs at
     exit and is never recorded there.
3. **Codex hooks** (https://learn.chatgpt.com/docs/hooks, the release reference
   for 0.164.0):
   - Events: `SessionStart`, `SessionEnd`, `Stop`, `UserPromptSubmit`,
     `PreToolUse`, `PermissionRequest`, `PostToolUse`, `PreCompact`,
     `PostCompact`, `SubagentStart`, `SubagentStop`, `Interrupt`.
   - Every event gets `session_id`, `transcript_path` (the rollout path, or
     `null`), `cwd`, `hook_event_name` and `model`. `Stop` adds `turn_id`,
     `stop_hook_active` and `last_assistant_message`.
   - Commands run with the session cwd as their working directory.
   - `Stop` must print JSON or nothing on exit 0; plain text is invalid.
   - `SessionEnd` has a 1 s default timeout and a 3 s maximum.
   - Codex skips new or changed non-managed hooks until they are trusted in
     `/hooks`.
   - `~/.codex/hooks.json` is a Stow link to the tracked
     `STOWED/agents/.codex/hooks.json`, which already registers `SessionStart`
     and `Stop` (Orca, thread-island).
   - So Codex gets the same `Stop` entry, with `--agent codex`.
4. **Timing: `Stop` with an early-exit marker.**
   - On `SessionStart` the transcript has no `api-request` and no usage yet.
   - `SessionEnd` is a poor fit. Its budget is 1.5 s in Claude and 1–3 s in
     Codex, and a snapshot takes about 1 s plus interpreter start. T3 sessions
     stay open for days, and a crash or kill skips the event.
   - The first `Stop` has both the first request and the first usage record.
     Later `Stop`s exit on the marker.
   - Because the transcript can lag, the hook writes nothing and retries on the
     next `Stop` when the recorded session or its measured total is missing.
   - The hook stays synchronous. The first turn pays about 1 s once, later turns
     pay interpreter start plus a glob, and `-p` runs finish the capture.
     Claude's `async: true` would kill an unfinished hook at `-p` teardown. A
     hook-level `timeout: 15` guards the cases the script cannot, such as stdin
     that never closes.

## Comments

2026-10-25: Built the hook, the seeds, a `/context` path that needs no
paste, docs, and tests. Live registration on this Mac is not done; that is the
owner's step below.

Commit 332fa299 ("WIP: partial attempt stopped by an API rate limit") is a
checkpoint of this same work. It was committed on this branch while my session
was paused. The final commit sits on top of it; squash the two when merging if
you prefer.

What was built:

- `_scripts/context-stack/capture_hook.py` (new, stdlib, runs on Python 3.9 so
  it can log a too-old interpreter).
  - It reads the `Stop` JSON from stdin.
  - It exits at once when `<snapshots>/*/by-session/<agent>-<session_id>.json`
    exists. This is a glob, with no git call or heavy import.
  - Otherwise it runs
    `context_stack.py snapshot --cwd … --<agent>-session <transcript> --session <agent>:<id>`
    under a 10 s budget.
  - It always exits 0 with empty stdout and logs one line with elapsed ms to
    `capture.log` beside the snapshot root. The log rolls over at 256 KB.
  - `--agent codex` serves the Codex entry. `--dir` and `--home` exist for
    tests.
  - For Claude, `--cwd` is `$CLAUDE_PROJECT_DIR`, falling back to the hook's
    `cwd`.
- Snapshot block additions in `context_stack.py`:
  - `session_marker`, `snapshot_sessions`, `unchanged_latest` (same session
    ids and a clean `diff_snapshots` means reuse), `prune_snapshots`
    (`SNAPSHOT_KEEP = 200` dated files; markers stay), `capture_session` (the
    `snapshot --session` path).
  - `capture_session` exits 3 and writes nothing while the transcript lacks the
    first request or its usage, so the next `Stop` retries. The marker is
    written atomically.
  - `recorded_context_report` and `attach_recorded_report` load the newest
    `/context` report from a transcript `system`/`local_command` record. Quoted
    look-alikes in user or tool text are ignored.
  - `find_capture` is the page's lookup of the marker.
  - `SNAPSHOT_DIR` now honours `CONTEXT_STACK_SNAPSHOTS` from the environment.
    `make` passes command-line variables through, so
    `make context-stack CONTEXT_STACK_SNAPSHOTS=DIR` works for the page too.
- Edits to existing code are small, for the parallel merges:
  - the `SNAPSHOT_DIR` line;
  - one `--session` argument in `add_subcommands`;
  - four lines at the top of `cmd_snapshot`;
  - two lines in `main()`'s `build()`, after `collect`;
  - one line in `viewer.html`, after the `D.contextReport` preload. It adds a
    paragraph to the `/context` box: "Totals and blocks were captured
    automatically at <time>; …". It then names the recorded `/context` report
    it loaded, or says to run `/context` or paste one. A tooltip gives the
    source.
  - Tests are a new class appended at the end; `make_fixture` is unchanged.
- Seeds:
  - `_templates/claude/settings.json` gains `hooks.Stop`. It is the issue's
    command plus `"timeout": 15`.
  - `STOWED/agents/.codex/hooks.json` gains a third handler in the existing
    `Stop` group (`--agent codex`, `timeout: 15`).
- Docs:
  - README: section "Automatic capture" (behaviour, the `/context` finding,
    turning it on), plus edits to the overlay, snapshot storage and checks
    text.
  - `_docs/setup.md`: a note in the local-ownership section.
  - Architecture overview: node `_scripts_context_stack_capture_hook_py`,
    labelled "live registration unverified", with an edge to the snapshot
    store, and an updated table row.
- Tests: 3 new, 13 total.
  - (1) The hook writes one snapshot and its marker, and the page finds the
    marker. A second run takes under 100 ms by the hook's own log and changes no
    file. A Codex `Stop` for the same sessions reuses the snapshot. An edited
    `CLAUDE.md` gets a new snapshot. Bad JSON, a missing transcript, and a
    transcript without usage yet all exit 0 with empty stdout and no marker.
  - (2) Pruning keeps the newest dated files and the markers.
  - (3) A recorded `/context` report loads, a quoted look-alike does not, and
    an explicit `--context-report` wins.

Commands and timings:

- `make context-stack-test`: 13 tests in 0.99 s (1.09 s wall).
- `python3 -B _scripts/test-local-config-drift-check.py`: 13 tests, 0.73 s.
- `python3 -B _scripts/test-local-config.py`: OK, 0.70 s.
- check.py's loader on those three suites: OK, 2.57 s.
- `python3 -B _scripts/check.py` stops after 1.24 s at the known ShellCheck
  SC2129 in `_scripts/bupd-updates.sh`, before its unit tests.
- Hook on this session's real transcript (3.1 MB) with a synthetic `Stop`
  payload and `--dir "$TMPDIR/cs-real/snapshots"`:
  - First run 1,246 ms wall (1,203 ms in the hook, 1,051 ms scan). It wrote a
    547 KB snapshot (no `lines` or `text`, no token patterns) and a 269-byte
    marker.
  - Runs 2 and 3: 40 ms and 37 ms wall, 2 ms in the hook, "already captured".
  - Stdout was empty and the exit was 0 every time.
- Timeout path, forced with `BUDGET = 0.1`: stopped at the 0.5 s floor, exit 0,
  545 ms wall, nothing written, logged.
- Python 3.9 (`/usr/bin/python3`) runs the hook, which logs and exits 0.
  `context_stack.py` has no backslash inside an f-string expression, so it also
  parses on 3.11.
- Recorded `/context` on a real T3 transcript (6.7 MB): found in 3 ms, 12,927
  chars. The viewer's own `parseReport`, run in node, reads 10 categories, 118
  MCP tools, 113 skills, 4 memory files and 1 agent from it. The page JSON
  carries `contextReportFrom`.
- With `CONTEXT_STACK_SNAPSHOTS` set, the page JSON carries `capture`. The new
  viewer line, run in node against stubs, gives the right text for capture
  only, report only, both, and neither (no line). The page script passes
  `node --check`.
- Drift:
  - A home seeded by `local-config.py` from this seed: "All 10 seed settings
    match" in `.claude/settings.json`.
  - A synthetic live file with an Orca-like `Stop` group, put through the
    README's `jq` merge twice: one capture handler, mode 600 kept.
    `hooks.Stop` still reads `differs`, because the checker compares lists as
    a whole, as it already does for `hooks.PreToolUse` here.
  - The real home today: `differs .claude/settings.json: hooks.Stop`, because
    Orca's `Stop` hook is already there.
- `git diff --check`: clean. `jq empty` passes on both JSON seeds.

Not verified, and why:

- Criteria 1 and 2 (a live session), left unticked. The agent sandbox cannot
  write `~/.claude/settings.json` or `~/.local/state`. Everything short of a
  live harness run is checked above. Owner steps, after merging this branch
  into `~/.dotfiles`:
  1. Back up and merge the Claude seed's `Stop` group. This is idempotent and
     keeps existing `Stop` hooks and the file mode:
     ```sh
     cd ~/.dotfiles
     cp -p ~/.claude/settings.json ~/.claude/settings.json.before-capture-hook
     new=$(mktemp)
     jq --slurpfile seed _templates/claude/settings.json \
       'if (.hooks.Stop // [] | tostring | contains("capture_hook.py")) then . else .hooks.Stop = ((.hooks.Stop // []) + $seed[0].hooks.Stop) end' \
       ~/.claude/settings.json > "$new" && cat "$new" > ~/.claude/settings.json
     ```
  2. Start a new Claude Code session in this repo and finish one turn. Then
     `tail -1 ~/.local/state/context-stack/capture.log` should show `wrote …`,
     and `ls ~/.local/state/context-stack/snapshots/.dotfiles/by-session/`
     should list `claude-<session id>.json`. A second turn should log
     `already captured` in a few ms.
  3. Codex: the Stow link makes the new handler live on merge. Open `/hooks`
     in Codex, trust the `capture_hook.py --agent codex` entry, finish one
     turn, and check the log for a `codex …` line.
- Whether the hook's `python3` is 3.11+ in the agents' real environment. Here
  `python3` is mise's 3.15. If a GUI-launched agent resolves macOS's 3.9, the
  log says `needs Python 3.11+`.
- The terminal CLI's `/context` transcript record. Only T3 (`sdk-ts`)
  sessions have one locally.
- `bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md`
  fails in the sandbox because Puppeteer's Chrome cannot launch (same as issue
  01). Run it locally.
- Possible follow-up: compare hook arrays in the drift checker by containment.
  Then `hooks.Stop` and `hooks.PreToolUse` would match on hosts where Orca adds
  its own handlers.

2026-10-25 (parent): Merged into `improve-thread-based-solution` at `be290c73`; the combined suite passes (19 tests). The remaining unticked criteria need the owner's host, outside the agent sandbox. Merge the seed's `Stop` hook into `~/.claude/settings.json` with the backup-and-`jq` command in `_scripts/context-stack/README.md` ("Turning it on"), trust the `capture_hook.py --agent codex` entry in Codex `/hooks` after this branch reaches `~/.dotfiles` master, then finish one turn in a new session and check `tail -1 ~/.local/state/context-stack/capture.log`.
