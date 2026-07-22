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

## Action 4 — Prepare the Codex rules target for Stow

- **Approved:** 2026-07-21, when the user requested execution of the
  `.codex/rules` actions.
- **Performed:** 2026-07-21 18:11:56 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`
  (`fix bashguard gitignore`); `master` matched `origin/master`.
- **File changed:** `_scripts/stowfile.sh`.
- **Change:** create the real, machine-local `~/.codex/rules` directory before
  refreshing the `agents` Stow package.
- **Behavioral impact:** future bootstrap runs can install individual tracked
  rule files without replacing the runtime rules directory or the local
  `default.rules` file with a repository-owned directory symlink.

### Validation

1. Run `sh -n _scripts/stowfile.sh`.
2. Confirm the `mkdir -p "$HOME/.codex/rules"` command occurs before the
   `stow -R --target="$HOME" --verbose agents` command.
3. Run `git diff --check`.

This action does not execute the bootstrap or mutate the live home directory.

### Rollback

Remove the target-directory comment and `mkdir -p "$HOME/.codex/rules"` from
`_scripts/stowfile.sh`. Existing live rule files remain untouched.

## Action 5 — Author and validate portable hardening rules

- **Approved:** 2026-07-21, when the user replied “yes go” to the proposed
  repository-only rule authoring action.
- **Performed:** 2026-07-21 18:17:34 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`.
- **File added:** `STOWED/agents/.codex/rules/hardening.rules`.
- **Runtime activation:** not performed; the live
  `~/.codex/rules/default.rules` file was not changed.

### Policy added

The file contains 35 `prefix_rule` declarations with inline `match` and
`not_match` examples:

- prompt for shell and environment wrappers, container execution, ordinary Git
  push, GitHub mutations, workflow dispatch, and recognized deployment or
  infrastructure changes;
- forbid common privileged containers, force push, destructive Git commands,
  pull-request merge, repository or release deletion, artifact publishing,
  container publishing, and destructive infrastructure operations;
- leave representative read-only inspection commands unmatched.

Every forbidden rule directs the user to perform the operation manually after
reviewing the relevant target and recovery conditions.

### Validation

1. Loaded the file with `codex execpolicy check`; Codex validated every inline
   `match` and `not_match` fixture.
2. Ran a 48-case representative matrix covering all prompt, forbidden, and
   no-match categories: **48/48 passed**.
3. Confirmed the strictest result wins for `git push --force` and privileged
   container execution.
4. Tested the policy together with the live `default.rules`: the hardening
   prompts override its broad `docker run` and `docker exec` allow entries.
5. Current CLI `0.145.0` did not split any tested `bash`, `zsh`, or `sh`
   `-c`/`-lc` wrapper in the standalone checker. An explicit wrapper prompt rule
   was added so compound commands cannot inherit an automatic allow decision.
   Content-aware denial remains assigned to the Phase 4 Bash guard.
6. Run `git diff --check` and inspect `git status --short` before activation.

### Reproduction

On a new machine, first create a real `~/.codex/rules` directory, Stow the
`agents` package so only `hardening.rules` is linked into it, then restart Codex.
Keep generated `default.rules` machine-local and evaluate both files together
with repeated `--rules` arguments before trusting local allows.

### Rollback

Before activation, remove the repository rule file. After activation, remove
only the `~/.codex/rules/hardening.rules` leaf link and restart Codex; preserve
the machine-local `default.rules` file.

## Action 6 — Simulate live-home rules activation with Stow

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Performed:** 2026-07-21 18:23:21 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`.
- **Runtime activation:** not performed; Stow ran in simulation mode.

### Procedure

From the repository’s `STOWED` directory, run:

```sh
stow --simulate -R --verbose=2 --target="$HOME" agents
```

Then repeat without `-R` to identify the narrowest activation path:

```sh
stow --simulate --verbose=2 --target="$HOME" agents
```

### Result

- Stow exited `0` and reported that simulation mode did not modify the
  filesystem.
- It proposed one new leaf link:
  `~/.codex/rules/hardening.rules` →
  `../../.dotfiles/STOWED/agents/.codex/rules/hardening.rules`.
- It did not propose replacing or folding the real `~/.codex/rules` directory.
- It found no conflict with the machine-local `default.rules` file.
- Because `-R` performs a restow, it also planned to unlink and recreate the
  existing `agents` package links for `.agents`, Codex config and hooks,
  OpenCode files, Bash guard, and `skills-lock.json`. Each was reported as
  reverting the preceding simulated unlink, so their final targets were
  unchanged.
- A post-simulation inspection confirmed that live `~/.codex/rules` still
  contains only `default.rules`; `hardening.rules` is not active.
- The second simulation, without `-R`, skipped every existing correct link and
  proposed only the new `hardening.rules` leaf link. Use this narrower command
  for activation.
- Repository status was unchanged by the simulation.

### Rollback

None required; this action made no live filesystem changes.

## Action 7 — Activate portable hardening rules

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Performed:** 2026-07-21 18:24:59 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`.
- **Live change:** added one Stow-managed leaf link under the user’s Codex rules
  directory.

### Procedure

From the repository’s `STOWED` directory, run the narrow command proven by
Action 6:

```sh
stow --verbose=2 --target="$HOME" agents
```

### Result

- Stow exited `0`.
- Existing correct `agents` package links were skipped rather than cycled.
- Created:
  `~/.codex/rules/hardening.rules` →
  `../../.dotfiles/STOWED/agents/.codex/rules/hardening.rules`.
- `~/.codex/rules/default.rules` remains a machine-local regular file.
- Explicit evaluation of both live rule files returned:
  - `forbidden` for `git push --force origin main`;
  - `prompt` for `docker run` and `docker exec`, overriding their older
    `default.rules` allow decisions;
  - no match for read-only `git status`.
- A fresh `codex --strict-config doctor --summary --no-color` process confirmed
  that configuration loaded with restricted filesystem/network sandboxing and
  on-request approval. It exited `1` for separate environment findings.
- That doctor run newly reported a Codex state-database integrity failure. The
  Action 1 doctor run had reported state databases healthy. No database was
  moved, repaired, or otherwise changed, and no causal link to rule activation
  has been established.
- The current Codex task was not restarted. A new Codex process or explicit app
  restart is still required to confirm automatic discovery at startup.

### Rollback

Remove only the Stow-managed leaf link, preserving `default.rules`:

```sh
rm "$HOME/.codex/rules/hardening.rules"
```

Then restart Codex. Re-running the plain Stow command recreates the link.

## Action 8 — Diagnose transient Codex database-integrity failure

- **Approved:** 2026-07-21, when the user said to proceed and reported that
  Codex had already been restarted.
- **Performed:** 2026-07-21 18:30:26 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`.
- **Scope:** read-only diagnosis; no database repair, move, deletion,
  checkpoint, or schema change was performed.

### Feedback loop

The direct red/green signal was:

```sh
codex --strict-config doctor --json
```

Before the restart, Doctor reported state-database integrity failure. After the
restart, the state check passed four consecutive runs, reporting integrity `ok`
for `state_5.sqlite`, `logs_2.sqlite`, `goals_1.sqlite`, and
`memories_1.sqlite`. Rollout/database parity also passed.

The overall Doctor command still exits nonzero under this Codex tool session
because its network checks cannot resolve or reach provider endpoints and the
non-interactive terminal has `TERM=dumb`; those results are independent of
SQLite integrity.

### Read-only probes and findings

- Ran SQLite `PRAGMA quick_check`, full `PRAGMA integrity_check`, journal-mode,
  and locking-mode queries using `sqlite3 -readonly` against all four active
  databases. Every integrity query returned `ok`; each database uses WAL mode
  with normal locking.
- Confirmed the active `state_5.sqlite` inode was born on 2026-05-07. The
  restart did not replace or recreate it.
- The active WAL and shared-memory sidecars were present and continued to be
  updated normally.
- A second database set under `~/.codex/sqlite/` contains smaller, older files
  last modified in June. Current Doctor explicitly selects the active
  top-level files under `~/.codex/`; the legacy set was not modified.
- Open-file inspection showed both a Homebrew Codex app server and the restarted
  ChatGPT-bundled Codex app server holding normal connections to the active
  databases.
- Searches of the configured Codex log directories found no matching
  `SQLITE_CORRUPT`, malformed-database, locking, quick-check, or integrity-check
  error record.
- The user-initiated Codex restart updated only the generated
  `marketplaces.openai-bundled.last_updated` timestamp in the tracked
  `STOWED/agents/.codex/config.toml`. This was not an Action 8 edit. The user
  explicitly chose to retain it on 2026-07-21 because the generated timestamp
  churn is harmless for this repository.

### Conclusion

Persistent corruption and database replacement are falsified. The evidence is
most consistent with a transient Doctor integrity-check failure involving a WAL
snapshot, connection, or checkpoint timing window. Concurrent app-server access
is relevant context but is not sufficient to prove causation, especially
because repeated checks pass while both current servers have the databases open.

No repair is warranted while integrity and rollout parity remain green.

### Recurrence capture

If the state check fails again, do not restart immediately. First capture the
redacted Doctor JSON, active Codex process start times, open database handles,
database/WAL/SHM metadata, and read-only SQLite integrity results. That evidence
can distinguish a lock or snapshot race from durable corruption before any
database is moved aside.

### Rollback

None required; this action made no runtime or repository changes except this log
entry.

## Action 9 — Complete fresh-machine Stow target preparation

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Performed:** 2026-07-21 18:33:37 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`.
- **File changed:** `_scripts/stowfile.sh`.
- **Live-machine mutation:** none; the bootstrap was not executed.

### Change

Before refreshing the `agents` Stow package, the bootstrap now creates these
real target directories on a fresh machine:

- `~/.codex/rules`
- `~/.agents/skills`
- `~/.local/share/bash-guard`
- `~/.config/opencode`

Pre-creating the directories prevents GNU Stow from folding those runtime
directories wholesale into the dotfiles repository. Instead, Stow can install
the package’s individual files or subdirectories as leaf links.

The current machine’s existing `~/.agents` and Bash-guard symlinks were not
migrated or modified.

### Validation

1. Run `sh -n _scripts/stowfile.sh`.
2. Confirm all four `mkdir -p` targets occur before the `agents` Stow command.
3. Run `git diff --check`.

### Rollback

Restore the bootstrap to creating only `~/.codex/rules` before Stowing the
`agents` package. Existing live symlinks are unaffected because this action did
not run the bootstrap.

## Action 10 — Apply human-gated Codex authority defaults

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Performed:** 2026-07-21 18:35:10 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`.
- **File changed:** `STOWED/agents/.codex/config.toml`.
- **Live effect:** the user config is linked from the repository; new Codex
  processes load these settings immediately. Existing tasks may retain their
  startup configuration until restarted.

### Changes

- Kept `approval_policy = "on-request"` and changed
  `approvals_reviewer` from `"auto_review"` to `"user"` so eligible approval
  prompts require the user rather than the reviewer subagent.
- Kept `sandbox_mode = "workspace-write"` and explicitly set
  `sandbox_workspace_write.network_access = false`.
- Kept indexed web search enabled; disabling subprocess network does not remove
  the separately governed native web-search capability.
- Changed `desktop.browser-download-prompt-enabled` from `false` to `true`.
- Preserved plugin enablement, MCP configuration, generated marketplace state,
  project trust, memories settings, hook trust, and shell-environment policy.

### Validation

1. Run `codex --strict-config doctor --json` and confirm `config.load` is `ok`.
2. Confirm Doctor reports restricted filesystem and restricted network with
   on-request approval.
3. Inspect the focused diff for only the three approved setting changes.
4. Run `git diff --check`.

### Rollback

Set `approvals_reviewer` back to `"auto_review"`, remove the explicit
`[sandbox_workspace_write]` table, and set
`desktop.browser-download-prompt-enabled` back to `false`. Restart Codex after
rollback.

## Action 11 — Restrict subprocess environment inheritance

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Performed:** 2026-07-21 18:39:03 -0700 (PDT).
- **Starting commit:** `80629e3747fcf97d0034690399c57a5ff530771d`.
- **File changed:** `STOWED/agents/.codex/config.toml`.
- **Live effect:** new Codex processes load this linked user configuration;
  existing tasks may retain their startup environment policy until restarted.

### Changes

- Added `allow_login_shell = false`, causing omitted-login shell requests to use
  non-login semantics and rejecting explicit login-shell requests.
- Added `shell_environment_policy.inherit = "core"` to replace full parent
  environment inheritance with Codex’s core allowlist.
- Explicitly kept `ignore_default_excludes = false`, retaining Codex’s default
  exclusion of variable names containing `KEY`, `SECRET`, or `TOKEN`.
- Explicitly set `experimental_use_profile = false`, preventing shell-profile
  environment loading.
- Preserved the three existing browser integration values under
  `shell_environment_policy.set`; added no credential variables.

### Validation

1. Run `codex --strict-config doctor --json` and confirm configuration loads.
2. Confirm Doctor can still discover Git and ripgrep from a fresh process.
3. Inspect environment variable names only; do not print values.
4. Confirm no added variable name contains `KEY`, `SECRET`, `TOKEN`, or
   `PASSWORD`.
5. Run `git diff --check`.

Validation passed: strict configuration loading, Git discovery, ripgrep
discovery, and sandbox inspection all returned `ok`. The only explicitly
injected names are `BROWSER_USE_AVAILABLE_BACKENDS`,
`NODE_REPL_TRUSTED_BROWSER_CLIENT_SHA256S`, and
`NODE_REPL_TRUSTED_CODE_PATHS`; none is a credential variable. A nested
`codex sandbox` runtime probe is unavailable inside this already-sandboxed task,
so end-to-end environment inheritance remains an integrated post-restart check.
`git diff --check` passed.

### Rollback

Remove `allow_login_shell` and the parent `[shell_environment_policy]` fields,
leaving the existing `[shell_environment_policy.set]` browser overrides intact.
Restart Codex after rollback.

## Action 12 — Establish a red Bash-guard security test baseline

- **Approved:** 2026-07-21, when the user approved the proposed table-driven
  guard harness after requesting Git status.
- **Performed:** 2026-07-21 18:44:05 -0700 (PDT).
- **Starting commit:** `29a7e5d88ad475b43e6399967c28bbaf3208fbc8`
  (`subagent hardening`); the tree was clean and `master` was one commit ahead
  of `origin/master`.
- **File added:** executable `_scripts/test-bash-guard.sh`.
- **Guard behavior:** unchanged.

### Test seam

The harness tests only the guard’s public Codex hook interface:

- JSON payload on stdin;
- exit `0` to allow;
- exit `2` with a nonempty stderr reason to deny.

Fixture command strings are inspected by the guard and are never executed.

### Coverage

The 49 cases cover malformed and missing input, missing dependencies,
privileged/system tools, destructive Git variants, GitHub merge/deletion,
artifact and container publishing, infrastructure destruction, destructive file
operations outside the working directory, wrapper bypasses, and representative
allowed Git/build/test/workspace-local commands.

The runner locates the repository guard by default and supports
`BASH_GUARD_PATH` and `BASH_GUARD_TEST_CWD` overrides for reproduction.

### Validation and red result

- `bash -n _scripts/test-bash-guard.sh`: passed.
- `shellcheck _scripts/test-bash-guard.sh`: passed.
- `_scripts/test-bash-guard.sh`: exited `1` with **14/49 passed** and
  **35 expected security failures** against the current guard.
- Every allowed-operation case passed. The red cases align with the previously
  observed fail-open and coverage gaps.

This is the pre-fix regression baseline. Action 13 should change only enough
guard behavior to make these public-interface cases pass.

### Rollback

Remove `_scripts/test-bash-guard.sh`. The production guard was not changed by
this action.

## Action 13 — Make the Bash guard fail closed

- **Approved:** 2026-07-21, by the user in the active Codex task.
- **Performed:** 2026-07-21 18:48:07 -0700 (PDT).
- **Starting commit:** `29a7e5d88ad475b43e6399967c28bbaf3208fbc8`.
- **File changed:**
  `STOWED/agents/.local/share/bash-guard/bash-guard.sh`.
- **Hook registration:** unchanged; timeout and status configuration remain a
  separate approved action.

### Implementation

- Enabled `set -euo pipefail`.
- Replaced external `cat` and `grep` dependencies with Bash built-ins; `jq` is
  checked explicitly.
- Validates that hook input is JSON containing a nonempty string
  `tool_input.command` and an absolute string `cwd`.
- Returns exit `2` with a concise stderr reason for malformed input, missing
  fields, wrong types, or missing `jq`.
- Recognizes common absolute executable paths and commands inside simple shell
  wrappers without evaluating the command string.
- Blocks the tested privileged/system operations, device-targeted `dd`,
  destructive Git operations and option orderings, GitHub merge/deletion,
  artifact/container publishing, destructive infrastructure operations, and
  destructive file operations targeting paths outside `cwd`.
- Rejects parent-directory traversal for destructive file operations and checks
  every absolute path token, closing the prior cwd-substring bypass.
- Continues to allow local stage/commit/test/build work, read-only inspection,
  workspace-local cleanup, and ordinary push so the declarative prompt rule can
  govern that final action.
- Restored executable mode `0755` after replacing the script.

### Red-to-green validation

- Pre-fix Action 12 result: **14/49 passed**, exit `1`.
- Post-fix result: **49/49 passed**, exit `0`.
- `bash -n` passed for the guard.
- `shellcheck` passed for the guard.
- The test harness also continued to pass `bash -n` and `shellcheck`.
- No allowed-operation regression occurred in the fixture set.

### Rollback

Restore the guard from commit
`29a7e5d88ad475b43e6399967c28bbaf3208fbc8`. That rollback deliberately
reintroduces fail-open behavior and should be used only for emergency
compatibility while the hook is disabled or human approvals remain enforced.

## Action 14 — Add visible Bash safety-check status

- **Approved:** 2026-07-21, after the user approved the revised status-only
  action.
- **Performed:** 2026-07-21 18:50:26 -0700 (PDT).
- **Starting commit:** `29a7e5d88ad475b43e6399967c28bbaf3208fbc8`.
- **File changed:** `STOWED/agents/.codex/hooks.json`.

### Change

Added `statusMessage: "Checking command safety"` only to the existing global
`PreToolUse` Bash command handler. The guard command, matcher, handler type, and
all Vibe Island hooks remain unchanged.

No explicit timeout was added. Official Codex documentation specifies a
600-second default but does not document whether a timed-out `PreToolUse` hook
denies or continues the pending tool call. Because failed hook paths can be
fail-open, timeout behavior must be verified separately before shortening it on
a security-enforcement hook.

### Validation

1. Run `jq empty STOWED/agents/.codex/hooks.json`.
2. Confirm the focused diff contains only the new status field.
3. Re-run the Bash-guard test harness and ShellCheck.
4. Run `git diff --check`.

Validation passed: `hooks.json` is valid, the Bash handler reports the expected
command/status/type with timeout unset, both shell files pass ShellCheck, the
guard remains **49/49 green**, and `git diff --check` passes. The JSON file also
gained a standard trailing newline; no existing hook value changed.

### Rollback

Remove only the `statusMessage` field from the Bash `PreToolUse` command
handler. No restart-independent runtime data is affected.

## Action 15 — Create the hardening operating guide with a subagent

- **Approved:** 2026-07-21, when the user explicitly requested a subagent to
  create the guide.
- **Performed:** 2026-07-21, then reviewed and finalized at 18:58:53 -0700
  (PDT).
- **Starting commit:** `65c6125546aa5f95b04d6877a042158bfd56e07a`
  (`harden bash guard`).
- **File added:** `_docs/agent-dev-hardening-operating-guide.md`.
- **Delegation:** the subagent was restricted to the guide file and did not
  stage, commit, or edit implementation files.

### Contents

The guide documents the layered operating model; allowed, prompted, and
forbidden actions; prompt review; manual handling of blocked operations;
credential hygiene; unfamiliar-repository workflow; rollback and recovery;
fresh-machine reproduction; verified controls; known limitations and waivers;
and the read-only host/remote hardening checklist.

It explicitly records that the temporary-home Stow test was waived and the
hook timeout remains unset pending verified fail-closed timeout behavior.

After Action 16, the same subagent updated the guide to document Trash-based
workspace cleanup and the final 51-case guard result.

### Validation

- Main-agent review confirmed the guide matches the implemented config, rules,
  hook, guard, test, and recorded waivers.
- `git diff --check` passed.

### Rollback

Remove the operating-guide file. This changes documentation only.

## Action 16 — Block rm and direct agents to macOS Trash

- **Approved:** 2026-07-21, when the user accepted the simplified
  block-and-redirect approach instead of transparent shell-command rewriting.
- **Performed:** 2026-07-21 18:58:53 -0700 (PDT).
- **Starting commit:** `65c6125546aa5f95b04d6877a042158bfd56e07a`.
- **Files changed:**
  - `STOWED/agents/.local/share/bash-guard/bash-guard.sh`
  - `_scripts/test-bash-guard.sh`
  - `_docs/agent-dev-hardening-operating-guide.md`
- **No alias, PATH shim, helper, or automatic command rewrite was installed.**

### Behavior

- Confirmed this host provides `/usr/bin/trash` and the user Trash directory.
- Every agent-issued `rm` command form recognized by the Bash guard now exits
  `2` with the instruction to use `/usr/bin/trash -- <paths>`.
- Workspace-local Trash commands remain allowed subject to normal task scope
  and sandbox permissions.
- `trash`, `mv`, `rsync`, and `shred` share the existing outside-cwd and
  parent-traversal checks. Their executable token is skipped while every path
  operand remains subject to the working-directory boundary.
- Trash targeting an absolute path outside the working directory is denied.
- Irreversible deletion remains manual-terminal-only after independent review.

### Red-to-green validation

1. Added a public-interface test requiring workspace-local `rm` to exit `2`
   with `/usr/bin/trash` in stderr: **49/50 passed**, red as expected.
2. Added the minimal guard denial and replaced the two former allowed cleanup
   fixtures with allowed Trash commands: **50/50 passed**.
3. Added an outside-workspace Trash fixture: **50/51 passed**, red as expected.
4. Added Trash to path-boundary enforcement while preserving its executable
   path: **51/51 passed**.
5. Both shell files pass `shellcheck` and syntax validation; `git diff --check`
   passes.

### Rollback

Remove the `RM_RE` denial and remove `trash` from file-operation path checking,
then restore the two original `rm`-allowed fixtures. This rollback restores
irreversible agent deletion and is not recommended.

## Action 17 — Final integrated verification

- **Approved:** 2026-07-21, when the user approved the optional final
  verification action.
- **Performed:** 2026-07-21 19:02:27 -0700 (PDT).
- **Verified commit:** `ed09d87d9149779823e96b98a0e241388b7edd2d`
  (`hardening`), which matched `origin/master` with a clean starting tree.
- **Runtime changes:** none. Verification was read-only; this log entry is the
  only resulting repository change.

### Verification performed

1. Validated `hooks.json` with `jq empty` and asserted that the global Bash
   `PreToolUse` handler points to the Stow-managed guard and displays
   `Checking command safety`.
2. Ran Bash syntax validation and ShellCheck on the guard and its test harness.
3. Ran the complete Bash-guard suite: **51/51 passed**.
4. Loaded all 35 portable `prefix_rule` declarations and their embedded
   `match`/`not_match` fixtures through `codex execpolicy check`.
5. Rechecked representative integrated decisions:
   - force push: `forbidden`;
   - ordinary push: `prompt`;
   - read-only Git status: no match;
   - Docker run with the machine-local allow rules also loaded: `prompt`;
   - force push with both rule files loaded: `forbidden`.
6. Ran a live-home Stow simulation. It exited `0`, proposed no changes, and
   reported every existing `agents` package link as already correct.
7. Confirmed the live config, hooks, hardening-rule leaf link, and Bash-guard
   directory resolve to their tracked repository files. Confirmed
   `~/.codex/rules` remains a real directory and the guard remains executable.
8. Ran `codex --strict-config doctor --json`. Strict configuration loading,
   Git discovery, ripgrep discovery, restricted filesystem/network sandboxing,
   on-request approval, state-database integrity, and rollout/database parity
   all reported `ok`.
9. Inspected environment variable names only. No inherited name matched
   `KEY`, `SECRET`, `TOKEN`, or `PASSWORD`; no values were logged. The three
   explicitly configured browser-integration variable names remain present and
   contain no credential material.
10. Confirmed the portable config, hooks, rule, guard, and guard-test files are
    tracked. Reviewed the verified commit and found no generated Codex runtime
    state. `git diff --check` and `git diff --cached --check` passed.

### Doctor qualification

Doctor exited `1` overall because required provider reachability is unavailable
inside the deliberately network-restricted verification sandbox and because
the noninteractive tool process reports `TERM=dumb`. It also reported optional
MCP, WebSocket, and update-check reachability warnings for the same restricted
environment. These findings do not indicate a configuration-load, sandbox,
tool-discovery, or state-integrity failure and required no remediation.

### Waiver retained

The previously waived temporary-home Stow integration test remains waived.
This action repeated only the non-mutating live-home Stow simulation and did
not create a disposable home or alter live links.

### Reproduction

From the repository root, follow the validation commands in the operating
guide's fresh-machine procedure. Treat a nonzero Doctor exit by individual
check: require `config.load`, `git.environment`, `runtime.search`,
`sandbox.helpers`, and state integrity to pass; separately evaluate network and
terminal findings in the environment where Doctor was run.
