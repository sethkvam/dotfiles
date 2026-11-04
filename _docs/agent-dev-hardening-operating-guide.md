# Agent-Development Hardening Operating Guide

Project progress is tracked in the [Local Markdown issue](../.scratch/host-hardening/issues/01-review-host-and-remote-hardening.md).
The procedures below are reusable reference instructions.

This guide describes the local Codex safeguards and Claude Code setup managed
by this dotfiles repository. It is an operating procedure, not a claim that
hooks or rules form a complete security boundary. The sandbox and explicit
human approval remain the primary authority controls; declarative rules and
the Bash guard add defense in depth.

## Current operating model

| Outcome | What it means | Representative actions |
| --- | --- | --- |
| Allowed | The agent may perform the action within the active sandbox and task scope. Normal filesystem and tool permissions still apply. | Local read-only inspection, local edits, staging and commits, tests and builds, and workspace-local moves to Trash with `/usr/bin/trash`. |
| Prompted | Codex must ask the user before eligible execution outside the sandbox. Inspect the complete command, destination, account, environment, and data exposure before approving. | Ordinary Git push; pull-request and issue mutation; workflow dispatch; container run/exec; shell or environment wrappers; infrastructure apply; Kubernetes or Helm mutations; recognized deployment commands. |
| Forbidden | The agent must not execute the operation. Perform it yourself in a separate terminal only after an independent review. | Force push; destructive Git cleanup or discard; branch deletion; PR merge; repository or release mutation; package or container publishing; privileged containers; infrastructure destruction; privileged/system filesystem commands. |

An unmatched rule is not an automatic authorization. Task scope, sandboxing,
host permissions, and approval policy still apply. Conversely, a rule prompt is
not a recommendation to approve: deny any command whose target or effect is not
fully understood. For example, read-only remote inspection is unmatched by the
hardening rules, but the network sandbox can still require approval.

### Verified control layers

- `approval_policy = "on-request"` and `approvals_reviewer = "user"` keep
  eligible escalations human-gated.
- `sandbox_mode = "workspace-write"` limits ordinary filesystem writes, and
  workspace-sandbox subprocess network access is explicitly disabled.
- Browser downloads prompt the user. Native indexed web search remains a
  separately governed capability.
- Subprocesses inherit only the core environment. Login shells and shell-profile
  loading are disabled, and Codex's default `KEY`, `SECRET`, and `TOKEN` name
  exclusions remain enabled.
- `hardening.rules` prompts for ordinary outbound mutations and forbids the
  high-impact command families summarized above.
- The global Bash `PreToolUse` guard validates its JSON input, fails closed when
  input or `jq` is unavailable, and blocks dangerous variants and wrapper
  bypasses. Its public interface test suite passes 51/51 cases.
- All agent-issued `rm` command forms are denied with an instruction to use
  `/usr/bin/trash -- <paths>`. A workspace-local `/usr/bin/trash` operation is
  allowed subject to normal task scope and sandbox permissions; destructive
  operations outside the workspace remain blocked.
- The Bash hook displays `Checking command safety` while it runs.

## Claude Code on this Mac and future installations

Claude Code's user settings remain the regular, private file
`~/.claude/settings.json`. `_templates/claude/settings.json` seeds missing
settings through `_scripts/local-config.py`; existing files are preserved.
Stow installs the executable guard separately from
`STOWED/agents/.local/share/bash-guard/bash-guard.sh`. Both clients use that
script; Claude has its own registration and native permissions rather than
loading Codex's hooks or rules.

The portable seed uses these choices. This Mac's private settings differ:
inspect them with `/permissions` and `/sandbox`.

| Setting | Choice and purpose |
| --- | --- |
| `permissions.defaultMode` | `default`: start in manual permission mode. |
| `permissions.disableBypassPermissionsMode` | `disable`: prevent bypass mode. |
| `permissions.ask` | `Bash(git push *)`, `Bash(git * push *)`, and `Bash(gh *)`: prompt for pushes, including Git options before `push`, and every GitHub CLI command. Read-only `gh` inspection also prompts. `Bash(*git-ship.zsh *--push*)` prompts for the `git-ship` skill's push, which runs `git push` inside its script where the Git rules cannot see it. Container `run`/`exec` (`docker`, `podman`), `terraform`/`tofu apply`, and `pulumi up` mirror the prompts in Codex's `hardening.rules`; a trailing ` *` also matches the bare command. |
| `permissions.deny` | `Bash(rm *)`, `Bash(sudo *)`, and `Bash(doas *)`: independent native denials for common deletion and privileged command forms. |
| `sandbox` | Enable isolation, keep `autoAllowBashIfSandboxed: true`, and set `allowUnsandboxedCommands: false`. Routine sandboxed Bash work runs without prompts; the content-scoped ask and deny rules still apply. |
| `hooks.PreToolUse` | Match `^Bash$`, run `"$HOME/.local/share/bash-guard/bash-guard.sh" || exit 2` synchronously, and display `Checking command safety`. |

The guard's success leaves Claude's normal permission flow in place. A
rejection exits 2. The small `|| exit 2` registration also turns a missing,
non-executable, or failing guard into a blocking result. No custom timeout is
set: Claude command-hook timeouts proceed to normal permissions. Native rules
cover common command spellings; path-prefixed commands, wrappers, aliases, and
code executed by other programs require the guard and sandbox as additional
layers. Neither client is protected against every shell program by this
pattern-based guard. The Bash registration covers Bash calls; Edit, Write,
MCP, and connector tools retain their own controls.

These choices were checked against Claude Code **2.1.285** and the official
[hook reference](https://code.claude.com/docs/en/hooks),
[permission reference](https://code.claude.com/docs/en/permissions), and
[sandbox modes](https://code.claude.com/docs/en/sandboxing#sandbox-modes) on
2026-09-29. Recheck them after upgrades. The sandbox uses macOS Seatbelt;
Linux/WSL2 installations need the documented sandbox dependencies. The Bash
guard assumes Bash and `jq`; `/usr/bin/trash` guidance is specific to macOS.

For an existing installation, back up its local settings privately, merge the
seed's `permissions`, `hooks.PreToolUse`, and chosen `sandbox` keys, and preserve
unrelated hooks, rules, notification preferences, plugins, and environment
settings. Add one guard registration and deduplicate rules when merging. Keep
the local file private (`0600`). Restart Claude Code, then use `/hooks`,
`/permissions`, and `/sandbox` to inspect the loaded configuration. Project,
session, and managed settings can affect the final policy; this is a local
personal default rather than an administrator-enforced policy.

Run the read-only seed drift checker and the existing guard fixtures:

```bash
mise exec -- python3 -B _scripts/local-config-drift-check.py
BASH_GUARD_PATH="$HOME/.local/share/bash-guard/bash-guard.sh" bash _scripts/test-bash-guard.sh
claude doctor
```

The guard fixture harness feeds commands as JSON and never executes them.
It verifies the shared script, while settings inspection verifies registration.
Neither proves a running Claude session has loaded and invoked the hook.
For a harmless live check after restart, ask Claude to run
`bash -lc 'echo rm -- bash-guard-sentinel'`. The guard deliberately recognizes the
`rm` token inside this quoted text, so the Bash call should be blocked without
running the echo. A native `rm` rule does not match this outer `bash` command.
Also confirm an ordinary `git status --short` Bash call succeeds.

Local verification on 2026-09-29 passed 51 guard fixtures, seven hook-command
checks, and 21 existing seed/migration/drift tests. All nine Claude seed settings
matched the installed file, and host-side `claude doctor` found no installation
issues. Fresh CLI sessions loading user settings only verified guard rejection
of the harmless echo, native approval required for `gh --version`, and successful
sandboxed `printf` execution in 15.03 seconds total. These checks cover this
Mac's local configuration; full fresh installations and other projects remain
separate operator checks. The combined drift checker also reported an unrelated
existing Codex `approvals_reviewer` difference.

For rollback, restore the private settings backup, or remove only this guard
registration and the native keys/rules deliberately added here. Preserve other
settings, validate JSON, and restart Claude Code. Fix a missing guard link or
`jq` dependency before retrying a blocked command.

### Ask rules in T3 Code Auto threads

T3 Code Auto threads approve ask-rule matches without a prompt. Deny rules and
the Bash guard still block commands in those threads.

| Control | T3 Code Auto thread | Other Claude Code sessions |
| --- | --- | --- |
| Deny rule | Blocks the command. | Blocks the command. |
| Bash guard | Blocks the command. | Blocks the command. |
| Ask rule | Runs the command without a prompt. | Prompts, as Claude's permission documentation describes. |

T3 Code's Claude callback returns `allow` when `requiresClaudeApproval` is false.
Approval-required, auto-accept-edits, and bypass threads use T3 Code's approval
flow. Auto threads do not. The source is `runtimeLayer-tFCIG459.mjs` in T3 Code
Nightly, read on 2026-11-03.

On 2026-11-03, `gh issue -R sethkvam/dotfiles list` matched an ask rule in an Auto
thread. The command returned in 0.58 seconds, and the thread recorded no approval
request. This check used read commands only. A write command remains untested.

Claude's documentation sends an ask-rule match to a prompt instead of the auto
mode classifier. An ask-rule match can therefore receive less review than a
command with no rule. The classifier path in T3 Code remains unverified.

For a command that must stay manual, add a deny rule. The GitHub rules on this
Mac follow that approach:

| Outcome | Commands |
| --- | --- |
| No rule | `gh repo view`, `list`, and `clone`; `gh api` reads; issue and workflow reads. |
| Ask | `gh api` method and data flags; issue and workflow writes; flags before an issue or workflow subcommand. |
| Deny | `gh repo` writes; `gh secret set` and `delete`; `gh auth token`, `login`, `logout`, and `refresh`; `gh ssh-key`; `gh gpg-key`; `gh extension`. |

After a T3 Code upgrade, recheck this behavior. In an Auto thread, ask the agent
to run a harmless read that matches an ask rule, such as
`gh issue -R owner/repo list --limit 1`. If T3 Code shows an approval request,
ask rules prompt again, and this section needs an update.

## Responding to prompts

Before approving a prompted operation, verify all of the following:

1. The operation is part of the task you requested.
2. The complete command has no unexpected shell chain, substitution, wrapper,
   environment override, mount, or redirection.
3. The destination is correct: repository and ref, account, registry, cluster
   context, namespace, stack, project, and environment as applicable.
4. The proposed payload or diff is understood and contains no secrets,
   unrelated files, generated state, or unexpectedly broad changes.
5. The action is reversible, or its backup and recovery path is known.

Deny the prompt and ask for a narrower command when any condition is unclear.
Never approve a broad command merely to make repeated prompts disappear.

## Performing intentionally blocked operations

Forbidden actions have no agent override procedure. Do not weaken the rules,
disable the hook, disguise a command, or ask the agent to invoke another shell
to evade a denial.

When a blocked operation is genuinely required:

1. Stop the agent workflow and inspect the relevant diff, plan, target, and
   current account or environment yourself.
2. Preserve recoverable state first: commit or stash work, create a backup,
   capture a plan, or record current refs and resource identifiers.
3. Use dry-run or read-only previews where available, such as `git clean -n`,
   infrastructure plans, deployment previews, or server-side checks.
4. Run the exact operation manually in a separate terminal. Type or paste the
   reviewed command yourself; do not delegate it back to the agent.
5. Verify the result and record any operationally significant action outside
   this local implementation log as appropriate.

For force pushes, additionally inspect the replacement range and remote branch
protection. For merges, verify reviews and checks. For publishing, verify the
registry, package identity, version, provenance, and artifact contents. For
destructive infrastructure actions, verify account, region, workspace or stack,
dependencies, backups, and recovery.

### File deletion and Trash

The agent must not use `rm`, including absolute executable paths, flags, shell
wrappers, or compound-command forms. For a reversible workspace-local removal,
it should instead propose:

```sh
/usr/bin/trash -- <paths>
```

Review the paths before approval. Normal task scope and sandbox rules still
apply, and the guard rejects destructive file operations that target or escape
outside the working directory. If an irreversible deletion is genuinely
necessary, inspect the exact targets and recovery conditions, then run it
yourself in a separate terminal. Do not ask the agent to empty Trash or bypass
the guard.

## Credentials and secrets

- Prefer short-lived, narrowly scoped credentials issued for one task and one
  target. Revoke or let them expire promptly after use.
- Do not add API keys, cloud credentials, access tokens, passwords, or secret
  values to `config.toml`, `shell_environment_policy.set`, shell profiles,
  repository files, command arguments, prompts, or the implementation log.
- Do not globally inherit secrets into agent subprocesses. Supply a credential
  only to the smallest manually reviewed process that needs it, using the
  provider's secure credential helper or an equivalent secret broker.
- Keep production credentials separate from development credentials. Prefer a
  different account, profile, keychain item, role, project, and billing boundary
  where supported.
- Treat `.env` files as sensitive. Review any machine-local allow rule that
  sources `.env`; never assume an exact command prefix makes its contents safe.
- If a secret appears in terminal output, a prompt, a committed file, or agent
  context, treat it as exposed: stop, rotate it, remove it from durable history
  where feasible, and review access logs.

## Unfamiliar-repository workflow

1. Keep the project untrusted. Do not add it to Codex's trusted-project list
   until the review is complete.
2. Begin read-only. Do not install dependencies, run builds, open development
   servers, execute repository scripts, or accept project-local hooks yet.
3. Inspect `AGENTS.md`, `.codex/`, hook and rule files, package-manager scripts,
   task runners, build files, installers, container definitions, CI workflows,
   Git hooks, and files that run during shell or editor startup.
4. Review dependency sources and lifecycle scripts. Look for network access,
   credential discovery, writes outside the repository, privileged operations,
   downloaded executables, and encoded or generated commands.
5. Trust the project only after its execution paths and requested permissions
   are understood. Keep authority at the minimum needed for the task.
6. Use a disposable container or virtual machine for genuinely unknown or
   adversarial code. Do not mount personal credentials, SSH agents, cloud config,
   the home directory, or sensitive host sockets into it.

Repository trust is a security decision, not a convenience toggle. Project-local
configuration is data from the repository and must be reviewed as code.

## Rollback and recovery

### Disable the portable rules

Move only the Stow-managed leaf link to Trash, preserving machine-local rules:

```sh
/usr/bin/trash -- "$HOME/.codex/rules/hardening.rules"
```

Then restart Codex. Re-running plain Stow for the `agents` package recreates the
link. Removing the link reduces protection; use this only for diagnosis and
restore it promptly.

### Disable or restore the Bash guard

Prefer restoring the tracked file from a known-good commit. If emergency
diagnosis requires disabling its hook registration, remove only the Bash entry
under `PreToolUse`, preserve every unrelated hook, validate the JSON, and restart
Codex. A disabled guard leaves sandbox, approval, and rules layers in place but
removes content-aware Bash inspection.

The pre-hardening guard is not a safe long-term rollback because it failed open
for malformed input and several bypass cases.

### Restore configuration

Restore focused settings in the tracked repository sources from Git or a local
backup. The base config and hook registration remain Git-backed links, alongside
guard source and rules. `_templates/codex/` provides portable references. After any configuration or hook rollback:

```sh
jq empty "$HOME/.codex/hooks.json"
codex --strict-config doctor --json
git diff --check
```

Restart Codex so a new process loads the changed configuration. Do not repair,
move, or delete Codex state databases solely because of one Doctor failure. A
prior integrity warning proved transient; first capture Doctor output and run
read-only SQLite checks before considering remediation.

## Reproducing on a new machine

Follow the [canonical setup guide](setup.md). It preserves local overrides and
links tracked Codex settings, rules, and guard source with Stow's `--no-folding`
option. Then validate the host integration:

1. Confirm `~/.codex/rules/hardening.rules` and the Bash guard resolve to the
   repository while `~/.codex/rules` remains a real directory. Preserve any
   machine-local `default.rules` and audit it separately.
2. Run `python3 -B _scripts/check.py` from the repository root, validate
   `~/.codex/hooks.json` with `jq empty`, and run
   `codex --strict-config doctor --json`.
3. Restart Codex and verify one allowed, one prompted, and one forbidden case.
   Fixture checks do not prove hook trust or loading in the live client.

## Read-only host and remote checklist

These checks gather evidence only. Do not let an agent change host security,
backup, identity, repository, or production settings automatically.

- **FileVault:** Confirm full-disk encryption is enabled and recovery access
  is stored according to your recovery policy.
- **System Integrity Protection:** Confirm SIP is enabled. Investigate any
  disabled or partially disabled state before running untrusted development
  tools.
- **Firewall:** Confirm the macOS application firewall is enabled and review
  allowed inbound applications and stealth-mode policy.
- **Recent backups:** Confirm the latest backup completed recently enough,
  is encrypted where appropriate, and has a tested restoration path.
- **Branch protection:** Inspect important remote branches for required
  reviews, required status checks, force-push restrictions, deletion
  restrictions, and administrator bypass policy.
- **Credential rotation:** Review credential age, scope, last use, owners,
  and revocation paths. Rotate stale, shared, over-scoped, or exposed secrets.
- **Production-key separation:** Confirm production keys are not present in
  development `.env` files, shell startup, agent config, CI variables for
  unrelated repositories, or general-purpose credential profiles.

Record failures and decide remediation separately. Host or remote changes need
their own approval, maintenance window, rollback plan, and verification.

## Known limitations and remaining checks

- Hooks are defense in depth, not a complete enforcement boundary. Coverage is
  limited to the tool events and command forms they receive.
- The Bash guard has no explicit timeout. The documented default is 600 seconds,
  but timeout behavior for a security `PreToolUse` hook has not been verified as
  fail-closed. A shorter timeout remains deferred until that behavior is tested.
- The 51-case guard suite is strong regression evidence, not a proof against all
  possible shell parsing or encoding tricks.
- Declarative rules primarily affect commands that request execution outside the
  sandbox. The Bash guard exists partly to cover commands that never reach that
  rules decision point.
- End-to-end subprocess environment filtering was not probed from inside the
  already-sandboxed implementation task. Repeat the variable-name-only check
  after restart on each machine.
- The temporary-home Stow integration test was skipped by explicit user choice.
- FileVault, SIP, firewall, backups, branch protection, credential rotation, and
  production-key separation are checklist items; this implementation did not
  alter or certify them.
- Existing machine-local rules, generated Codex state, plugins, and project trust
  entries require periodic review and are not made safe merely by being local.

Use `_docs/agent-dev-hardening-implementation-log.md` as the authoritative
action history. Append new approved changes, commands, validation results, and
rollback guidance there without rewriting earlier entries.
