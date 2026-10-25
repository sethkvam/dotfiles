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

(empty)

## Comments
