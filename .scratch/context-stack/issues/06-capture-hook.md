# 06: Automatic capture hook

Category: enhancement
Status: ready-for-agent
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
- [ ] The seed and the drift checker agree; the merge step for existing
      hosts is documented.
- [ ] Findings state whether `/context` can be exported, with the doc URL
      checked and the version.
- [ ] Tests pass under `make context-stack-test`.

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
