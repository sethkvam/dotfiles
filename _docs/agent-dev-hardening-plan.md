# Modular Agent-Development Hardening

## Summary

Implement the safeguards as five separately reviewable phases. Each phase must pass its own acceptance checks before the next begins and should produce one focused commit. Phases 2–4 are independently reversible after the portability foundation lands.

## Phase 1 — Portable Foundation

**Goal:** Ensure every safeguard is actually versioned and restored correctly on a new machine.

Changes:

- Correct `.gitignore` so `STOWED/agents/.local/share/bash-guard/bash-guard.sh` is no longer ignored.
- Track the guard with its executable bit.
- Before Stowing `agents`, create real target directories for:
  - `~/.codex/rules`
  - `~/.agents/skills`
  - `~/.local/share/bash-guard`
  - `~/.config/opencode`
- Preserve the existing package layout and avoid migrating the current `~/.agents` symlink.
- Add a Stow simulation check using a temporary home directory.

Acceptance:

- `git check-ignore` confirms the guard is not ignored.
- A simulated fresh install creates leaf links for config, hooks, rules, and guard.
- Runtime directories are not linked wholesale into the repository.
- No agent behavior changes yet.

## Phase 2 — Human-Gated Codex Defaults

**Goal:** Tighten default authority without disabling currently selected capabilities.

Update `STOWED/agents/.codex/config.toml`:

- Keep `approval_policy = "on-request"`.
- Change `approvals_reviewer` from `"auto_review"` to `"user"`.
- Keep `sandbox_mode = "workspace-write"` and `web_search = "indexed"`.
- Explicitly set `sandbox_workspace_write.network_access = false`.
- Set `browser-download-prompt-enabled = true`.
- Add `shell_environment_policy.inherit = "core"`.
- Keep shell-profile loading disabled and Codex’s default KEY/SECRET/TOKEN exclusions enabled.
- Add no credential variables globally.
- Preserve all plugin enablement and unrelated generated settings.

Conditional compatibility:

- Add `SSH_AUTH_SOCK` only if a Git authentication dry check proves it necessary.
- Add `GPG_TTY` only if commit-signing validation proves it necessary.
- Do not allow API keys, cloud credentials, access tokens, or password variables.

Acceptance:

- `codex --strict-config doctor` reports that configuration loaded.
- Environment-name inspection shows no key/token/secret/password variables.
- Normal local Git, build, test, and package-manager discovery still works.
- Any added compatibility variable is non-secret and justified by a failing check.

## Phase 3 — Declarative Outbound Rules

**Goal:** Prompt for ordinary outbound writes and categorically reject high-impact operations.

Create `STOWED/agents/.codex/rules/hardening.rules`:

- `prompt`:
  - ordinary `git push`
  - PR and issue creation or mutation
  - workflow dispatch
  - recognized non-destructive deployment commands
- `forbidden`:
  - common force-push forms
  - `gh pr merge`
  - repository deletion
  - release creation or deletion
  - package, gem, crate, Python artifact, or container publishing
  - destructive infrastructure operations such as destroy, delete, or uninstall
  - recognizable destructive Git prefixes

Every forbidden rule includes a message directing the user to perform the operation manually. Every rule includes `match` and `not_match` examples.

Because Codex rules are currently experimental and mainly govern commands requesting execution outside the sandbox, this phase is complemented—not replaced—by the hook phase. See the [Codex rules documentation](https://developers.openai.com/codex/rules/).

Acceptance:

- `codex execpolicy check` returns the expected `prompt`, `forbidden`, or no-match result for every rule fixture.
- Read-only GitHub and infrastructure inspection commands remain unaffected.
- Compound safe shell chains cannot smuggle a forbidden command through a permissive rule.
- Restarting Codex loads the rules without warnings.

## Phase 4 — Fail-Closed Pre-Tool Guard

**Goal:** Intercept dangerous shell commands even when flag order, wrappers, or workspace-local execution make declarative rules insufficient.

Rewrite `STOWED/agents/.local/share/bash-guard/bash-guard.sh`:

- Use `set -euo pipefail`.
- Parse `.tool_input.command` and `.cwd` with `jq`.
- Exit `2` with a concise reason when JSON is malformed, required fields are missing, or `jq` is unavailable.
- Block:
  - `sudo`, `doas`, disk utilities, filesystem creation tools, and device-targeted `dd`
  - force push, hard reset, forced clean, branch deletion, checkout discards, and restore discards
  - PR merge, repository deletion, release, and publish commands
  - destructive infrastructure commands
  - destructive file operations targeting absolute or home-relative paths outside the working directory
- Recognize common absolute executable paths, Git global options, shell wrappers, and compound commands.
- Allow local commit/stage/test/build operations, workspace-local cleanup, and ordinary push.

Update the existing hook registration with:

- a five-second timeout
- a visible “Checking command safety” status
- the existing global `PreToolUse` Bash matcher

Codex documents hooks as defense-in-depth rather than a complete enforcement boundary, so the sandbox, human approvals, and rules remain authoritative layers. See the [Codex hooks documentation](https://developers.openai.com/codex/hooks/).

Acceptance:

- `shellcheck` passes.
- A table-driven test runner covers each blocked category, alternate spellings, malformed input, and allowed commands.
- Ordinary push exits successfully from the hook and is subsequently governed by Phase 3’s prompt rule.
- Any parsing or dependency failure blocks instead of silently allowing execution.

## Phase 5 — Integrated Verification and Operating Guide

**Goal:** Prove the layers work together and document safe operating procedures.

Integrated verification:

- Run all guard and rules tests.
- Validate `hooks.json` with `jq empty`.
- Run `codex --strict-config doctor`.
- Repeat the temporary-home Stow simulation.
- Confirm environment filtering using variable names only.
- Run `git diff --check`.
- Review the final diff for generated Codex runtime-state churn.
- Confirm the working tree exposes every new portable file.

Documentation:

- Describe which actions are allowed, prompted, or forbidden.
- Explain how to perform intentionally blocked actions manually.
- Document short-lived credential use and the prohibition on globally inherited secrets.
- Add an unfamiliar-repository workflow:
  1. Keep the project untrusted.
  2. Start read-only.
  3. Inspect `AGENTS.md`, `.codex/`, hooks, package scripts, and installers.
  4. Trust only after review.
  5. Use a disposable container or VM for genuinely unknown code.
- Add a read-only host checklist for FileVault, SIP, firewall, recent backups, branch protection, credential rotation, and production-key separation.
- Host or remote-setting failures are reported, not automatically remediated.

## Interfaces and Assumptions

- No application API, schema, or data-model changes.
- The guard’s stable interface is Codex `PreToolUse` JSON on stdin, exit `0` to allow, and exit `2` with stderr to deny.
- Current plugins remain enabled.
- Ordinary outbound writes remain possible after explicit human approval.
- `requirements.toml` is not installed because this is a personal rather than MDM-managed deployment.
- No FileVault, firewall, backup, VM, container, or remote repository setting is mutated.
- Existing machine-generated Codex sections are not cleaned up in these phases.
