# Agent-Development Hardening Implementation Log

This append-only log records the approved implementation actions for
`_docs/agent-dev-hardening-plan.md`. It is intended to support audit, rollback,
and reproduction on a new machine without recording secret values.

## Recording convention

Each approved action records:

- the approval and starting state;
- commands or procedures used;
- files changed;
- validation results;
- rollback or recovery guidance.

Future entries should be appended. Corrections should be recorded as new entries
instead of silently rewriting completed history.

## Action 1 — Repeat baseline audit

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Starting commit:** `9a38f74c6237f66ba01285ae7c04fcf623e07a47`
  (`record current state`).
- **Starting tree:** clean; `master` matched `origin/master`.
- **Scope:** read-only inspection; no repository files changed.

### Procedure

1. Inspected Git status, the saved hardening plan, Codex configuration and
   hooks, `.gitignore`, the Bash guard, Stow bootstrap, live symlinks, installed
   tool versions, and current user-layer Codex rules.
2. Consulted the current official Codex configuration, hooks, and rules
   documentation.
3. Ran `jq empty STOWED/agents/.codex/hooks.json`.
4. Ran `shellcheck` against the Bash guard.
5. Sent table-driven, non-destructive JSON fixtures to the Bash guard.
6. Ran `codex --strict-config doctor --summary --no-color`.
7. Rechecked `git status --short --branch` and `git diff --check`.

### Findings and validation

- The saved plan is tracked and the repository remained clean.
- The Bash guard is installed and executable on this machine, but is ignored and
  untracked because `.gitignore` exempts `STOWED/local/...` instead of
  `STOWED/agents/.local/...`.
- `hooks.json` is valid JSON.
- The guard fails ShellCheck and fails open for malformed or missing input,
  absolute-path `sudo`, force-push, and a demonstrated path-substring bypass.
- Strict configuration loading succeeded. Doctor also reported environment-only
  failures for `TERM=dumb` and provider reachability, plus optional MCP warnings.
- Current Codex documentation confirms the planned `approvals_reviewer`,
  workspace network, environment inheritance, hook timeout, and hook status
  fields are supported.
- `~/.codex/rules/default.rules` exists outside the tracked Stow package and has
  six exact-prefix `allow` entries. Two source `.env` before authenticated
  outbound requests; no secret values were copied into this log.
- The plan must reconcile existing user rules and clarify shell-profile behavior
  before those phases are implemented.

### Rollback

None required; Action 1 made no repository or host changes.

## Action 2 — Establish this reproduction log

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Performed:** 2026-07-21 18:05:33 -0700 (PDT).
- **File added:** `_docs/agent-dev-hardening-implementation-log.md`.
- **Policy established:** an append to this log is included in the scope of every
  subsequently approved hardening action.

### Validation

- Confirm the file is visible in `git status --short`.
- Run `git diff --check`.

### Rollback

Before this file is committed, remove it from the working tree. After it is
committed, revert the commit that introduced it; do not rewrite later log
history.

## Action 3 — Correct the Bash guard ignore exemptions

- **Approved:** 2026-07-21, explicitly requested by the user after Action 2.
- **Performed:** 2026-07-21 18:05:59 -0700 (PDT).
- **File changed:** `.gitignore`.
- **Change:** replaced the incorrect `STOWED/local/.local/...` exception chain
  with `STOWED/agents/.local/...`, matching the actual Stow package.
- **Behavioral impact:** none at runtime; the already-installed guard is now
  visible to Git as a portable, untracked repository asset.

### Validation

1. Run `git check-ignore -q
   STOWED/agents/.local/share/bash-guard/bash-guard.sh`; it exits `1`, confirming
   the file is not ignored. With `-v`, Git instead reports the matching negation
   rule and exits `0`.
2. Confirm `git status --short` exposes
   `STOWED/agents/.local/share/bash-guard/`.
3. Confirm the source guard retains executable mode `0755`.
4. Run `git diff --check`.

### Rollback

Restore the four `.gitignore` exception paths from `STOWED/agents/.local/...`
to `STOWED/local/.local/...`. This intentionally returns the guard to its prior
ignored state.
