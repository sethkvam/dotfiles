# Hetzner VPS Cloud Agentic Coding Plan

Project progress is tracked in the [Local Markdown issue](../.scratch/hetzner-vps/issues/03-provision-and-validate-vps.md).
The procedures below are reusable reference instructions.

## Outcome

Bring a newly provisioned Hetzner Ubuntu VPS from first contact to a secure,
rebuildable coding host where an AI coding agent can work as an unprivileged
user in one repository worktree at a time.

For web projects, the agent must also be able to operate a real headless browser
against the running dev server, inspect screenshots and errors, and verify its
changes through the UI. This browser workflow is part of development readiness.

Last guidance refresh: 2026-08-12. The hardening checklist is the executable
operator sequence; this document describes the surrounding development model.
On a fresh server, the preferred implementation is the checklist's resumable
`setup.sh` entrypoint; the individual component scripts remain review and
rollback seams rather than commands the operator must run separately.

Headless browser guidance checked: 2026-10-01. The setup and acceptance steps
below are manual; the VPS browser workflow has not been exercised live.

The target is a **private, always-on host**. Phases 1–9 make it an interactive
development host. Phase 10 adds supervised services and scheduled agent jobs
that keep running, and report failures to your phone, while the Mac is off. It
is not a public application server. No web IDE, notebook, database, or
development port listens on the public internet; anything that must be public
leaves through an outbound-only tunnel.

## Working assumptions

- Ubuntu 24.04 LTS or 26.04 LTS. Keep an already-provisioned supported LTS
  rather than doing a release upgrade during bootstrap. If the server was
  provisioned with a non-LTS release, rebuild it now rather than carrying that
  choice forward.
- One human administrator and one non-administrative coding identity.
- SSH key authentication is available or can be added in the Hetzner console.
- Source code is in Git; the VPS is replaceable compute, not the only copy.
- Private network access will use standard SSH over Tailscale. Tailscale SSH is
  a separate feature and is not required by this plan.
- Codex CLI is the initial agent, but the operating-system boundaries are
  intentionally agent-neutral.
- No production credentials, production network routes, or personal master
  SSH keys will be copied to the host.

If any of these assumptions is wrong, resolve it before the affected phase;
the rest of the plan still stands.

## Isolation model

| Boundary | Default | Purpose |
| --- | --- | --- |
| Provider | Dedicated Hetzner project, Cloud Firewall, backups | Keep the coding host away from production infrastructure |
| Access | Tailscale plus public-key SSH | Remove public SSH after private access is proven |
| Identity | `admin` with sudo; `coder` without sudo | Keep the agent away from host administration |
| Agent | Workspace-write sandbox with approvals; unattended runs follow Phase 10 | Limit routine writes and network use |
| Task | One Git worktree per task | Make concurrent work reviewable and disposable |
| Untrusted code | Rootless container or separate disposable VPS | A worktree is organization, not a security boundary |
| Credentials | Per-service, least-privilege, revocable credentials | Bound the damage if the coding account is compromised |
| Recovery | Git remote, Hetzner backup, clean-baseline snapshot, runbook | Make rebuild preferable to heroic repair |

The key design decision is to run the agent as `coder`, which has no sudo and
no access to the administrator's home directory. Containers add a stronger
boundary for builds or unknown repositories, but they do not replace this OS
account separation.

## Phase 0 - Record facts and establish recovery

Do this in the Hetzner console before the first SSH session.

- Record the server ID, name, location, architecture, Ubuntu image, public IPv4
  and IPv6 addresses, and the SSH public key attached at provisioning.
- Confirm the browser console and Rescue System are available. These are the
  lockout recovery paths.
- Put the VPS in a Hetzner project that contains no production servers or
  credentials.
- Enable server deletion protection.
- Attach a Cloud Firewall with:
  - inbound TCP 22 only from the current trusted public IP/CIDR;
  - no other inbound rules;
  - outbound allowed during bootstrap.
- Enable Hetzner backups before putting unique state on the machine. Remember
  that these backups are tied to the server and exclude attached Volumes.
- Do not take a snapshot of the untouched image; rebuilding from the same image
  is simpler. Take the first reusable snapshot after SSH hardening and before
  Tailscale enrollment or any development credentials.

Gate:

- The selected Ubuntu version is supported.
- The attached SSH key fingerprint is known.
- Browser-console or rescue access is confirmed.
- Only SSH is reachable, and only from the expected source.

## Phase 1 - Verify the host, patch it, and create identities

Keep the initial root session open throughout this phase. Use a second terminal
for every login test.

1. Use the Hetzner browser console to display the server's ED25519 SSH host-key
   fingerprint. Compare that with the key seen by the local SSH client before
   accepting it.
2. Log in using the provisioned method. Do not continue if the hostname, image,
   addresses, or host key differ from the Phase 0 record.
3. Inspect before changing anything:
   - OS release and kernel;
   - disks and mounts;
   - listening sockets;
   - failed systemd units;
   - current SSH effective configuration;
   - pending upgrades.
4. Apply package and security updates, then reboot if required. Re-check the
   host key and reconnect before continuing.
5. Set a stable hostname and UTC timezone.
6. Create two accounts:
   - `admin`: member of `sudo`, used only for host maintenance;
   - `coder`: not in `sudo`, used for Git, builds, editors, and agents.
7. Install the authorized public key separately for each account. Keep each
   home directory private and each `.ssh` directory/file at the normal strict
   permissions.
8. From the second terminal, prove both key logins work and prove `coder` cannot
   use sudo.

Do not install a desktop environment or expose a web administration panel.

Gate:

- `admin` can log in with a key and can sudo after human authentication.
- `coder` can log in with a key and cannot sudo.
- Package state is current, no failed units remain, and reboot recovery works.
- The original root session remains open.

Rollback: use the still-open root session to correct users or keys. If that is
lost, use the Hetzner console or Rescue System rather than weakening SSH.

## Phase 2 - Harden SSH without locking yourself out

Use an early-numbered file such as
`/etc/ssh/sshd_config.d/00-agent-host-hardening.conf` instead of rewriting the
distribution file. OpenSSH generally uses the first value it encounters, so
inspect cloud-init and other snippets before choosing the name. The intended
policy is:

```text
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
AllowUsers admin coder
X11Forwarding no
AllowAgentForwarding no
GatewayPorts no
PermitTunnel no
```

Leave normal local port forwarding enabled because Remote SSH tooling relies on
it; `GatewayPorts no` prevents forwarded listeners from becoming externally
reachable by default. Do not change the SSH port: source restriction and keys
provide the useful protection, while a nonstandard port adds operational risk.

For every SSH change:

1. Validate syntax with `sshd -t`.
2. Inspect the effective configuration with `sshd -T`.
3. Reload, not stop, the SSH service.
4. Test `admin` and `coder` from fresh terminals.
5. Only then close the original root session.

Gate:

- Root, password, and keyboard-interactive SSH authentication fail.
- Both named users still work with keys.
- SSH is not listening on an unexpected address or port.
- Agent forwarding is unavailable on the VPS.

## Phase 3 - Move administration onto a private access plane

Before installing Tailscale, power off and take the protected reusable baseline
snapshot described in the hardening checklist. It must contain no Tailscale
state, agent/Git/service credentials, or application secrets. Restart and prove
fresh `admin` and `coder` logins through the source-restricted public rule.

1. Install Tailscale from its signed Ubuntu package repository.
2. Enroll the server and apply a server identity such as `tag:agent-vps`.
3. Add a Tailscale grant allowing TCP 22 to that tag only from the designated
   Mac's Tailscale IP. Review the entire policy for broader additive rules that
   would bypass the grant.
4. Intentionally choose and record key expiry. For this trusted single-user
   server, the default recommendation is disabled expiry plus strong tailnet
   account MFA, the narrow grant, and prompt removal of retired nodes. If
   expiry remains enabled, record the renewal date and console recovery path.
5. Test ordinary OpenSSH to the Tailscale address as both `admin` and `coder`.
6. Configure UFW to deny inbound traffic by default, allow outbound traffic,
   and allow SSH on `tailscale0`.
7. Validate UFW rules before enabling it, then test again from a new terminal.
8. Remove the temporary public TCP 22 rule from the Hetzner Cloud Firewall.
9. Confirm public-address SSH fails while Tailscale-address SSH succeeds.

If Tailscale is not desired, retain public SSH but constrain TCP 22 in both
Hetzner Cloud Firewall and UFW to a trusted source CIDR. Revisit the rule any
time the trusted public IP changes.

Do not install Docker in this phase. Docker's host networking and firewall
behavior deserves a separate validation step; publishing a container port must
never be treated as equivalent to an ordinary UFW allow rule.

Tailscale can normally establish connectivity through outbound connections and
fall back to its relay network. Do not open an inbound UDP port preemptively;
measure with `tailscale netcheck` and add a narrowly documented rule only if it
is useful.

Gate:

- No TCP service is reachable on the VPS public addresses. Any optional
  Tailscale UDP transport rule is explicit and documented.
- The reusable snapshot predates Tailscale node state and development secrets.
- The designated Mac and phone are the only tailnet sources granted TCP 22 to
  the VPS, and the key-expiry decision has a documented recovery path.
- SSH works over Tailscale after a client reconnect and after a VPS reboot.
- The browser console remains available as the out-of-band recovery path.

Rollback: temporarily restore source-restricted public SSH in the Hetzner
firewall from the provider console. Cloud Firewall changes apply to new
connections, so use a new SSH session for the test. Do not add a global
`0.0.0.0/0` SSH rule.

## Phase 4 - Establish the minimal host baseline

Install only host-level tools that are useful across repositories:

- `git`, `git-lfs`, `curl`, CA certificates, `jq`, `ripgrep`, `fzf`, `tmux`,
  `unzip`, compilers/build essentials, and the firewall/update packages;
- language runtimes and managers only when the first repository requires them.

Configure:

- unattended security updates using Ubuntu's supported mechanism;
- a predictable maintenance window and reboot check;
- time synchronization;
- Git identity in an untracked, machine-local file;
- Git's global ignore path using `$HOME`, not a macOS absolute path;
- a private `~/src` for canonical clones and `~/worktrees` for task work;
- `umask 077` for credentials and sensitive agent state where compatible.

Do not take another snapshot here merely to capture installed tools. The
reusable baseline belongs before Tailscale. A later disaster-recovery snapshot
is optional, must be labeled non-clonable, and must carry the Tailscale
reset/re-enrollment rules from the hardening checklist.

Do not run this repo's `_scripts/install-UNTESTED.sh`, Homebrew bundle, or bulk
Stow script on Ubuntu. The current checkout contains macOS-only Homebrew,
`UseKeychain`, `/Applications`, `/Users/kvams`, LM Studio, desktop notification,
and plugin paths. Importing it wholesale would create a fragile hybrid setup.

Gate:

- A fresh login has a clean PATH and no shell startup errors.
- Git can clone a public test repository without credentials.
- `coder` can build a small test project but cannot write outside its home,
  shared temporary locations, and explicitly allowed workspaces.
- Automatic update configuration parses cleanly and reports the expected
  security origins.

## Phase 5 - Install and constrain the coding agent

Install the native Codex CLI as `coder` using the current official Linux
installer. Node.js is not a Codex runtime prerequisite. Do not install Codex
with sudo, reuse the macOS Desktop binary, or copy the current generated
`~/.codex` tree.

Create a minimal Linux-specific configuration rather than copying the current
file. Start with these behavioral defaults:

```toml
approval_policy = "on-request"
sandbox_mode = "workspace-write"

[sandbox_workspace_write]
network_access = false
```

Keep the initial configuration deliberately small:

- no absolute local Mac paths;
- no desktop notification helper;
- no Desktop-only plugins or MCP servers;
- no inherited API keys or cloud credentials;
- no pre-trusted project entries;
- no bypass/dangerously-unrestricted mode;
- no background daemon or automatic startup.

For a headless host, try the documented `codex login --device-auth` flow first.
It is a beta flow and may need to be enabled in personal or workspace security
settings; the companion research document records the supported fallbacks.
Treat Codex auth state as a credential: keep the directory private, never
commit it or put it in a reusable image, and know how to revoke the session
before proceeding.

First agent test:

1. Create a disposable Git repository under `~/worktrees/smoke-test`.
2. Ask the agent to inspect it without changing files.
3. Ask it to create one file and run one local test.
4. Confirm an out-of-workspace write is blocked.
5. Confirm a network-dependent command requires approval or fails in the
   sandbox.
6. Review the full diff, then delete the disposable repository manually.

Gate:

- Codex starts as `coder` without config warnings.
- Workspace writes succeed, outside writes are blocked, and command network
  access follows the configured policy. Workspace-write does not itself hide
  other files readable by `coder`; assess read access separately.
- It cannot sudo or silently use host/cloud credentials.
- The user can revoke agent authentication and reproduce login.

### Add Claude Code alongside Codex

Install Claude Code's native Linux build as `coder`, then run `claude auth login`
on the VPS. Open the printed link on your Mac or phone; enter any returned code
in the VPS terminal. Keep Mac configuration and credentials on the Mac.

Have `admin` install `bubblewrap` and `socat`. Verify the distribution's
bubblewrap AppArmor support if user namespaces are restricted. In a fresh
`~/.claude/settings.json`, use the following; merge deliberately if it exists:

```json
{
  "sandbox": {
    "enabled": true,
    "failIfUnavailable": true,
    "allowUnsandboxedCommands": false
  }
}
```

These settings make missing sandbox support a startup failure and prevent an
unsandboxed command retry. Claude's shell sandbox and network approvals are
separate from Codex's settings and browser controls. Verify writes and network
handling in each actual VPS agent session.

Sources: [Claude installation](https://code.claude.com/docs/en/setup),
[authentication](https://code.claude.com/docs/en/authentication),
[Linux sandbox setup](https://code.claude.com/docs/en/sandboxing).

## Phase 5a - Give the agent a clickable, debuggable web app

For web development, the agent, dev server, and headless Chromium run as
`coder` on the VPS. T3-hosted sessions use its built-in remote browser;
standalone CLI sessions use the Playwright CLI path below.
The agent must complete this loop: edit code, reload, click through the affected
flow, inspect the rendered result and errors, then fix and repeat. A headless
browser renders the app and supports screenshots and interaction; a visible
window is optional for human observation.

### Use T3's built-in remote browser

First set up the independent T3 environment in Phase 10 below. Its browser tabs
are streamed to the Mac and phone; `localhost` reaches the VPS. T3 downloads its
headless Chrome on first use. Run `t3 browser setup` as `coder` to inspect host
prerequisites. If needed, have `admin` run:

```sh
sudo /home/coder/.local/bin/t3 browser setup --base-dir /home/coder/.t3
```

This installs browser libraries, fonts, and the Chrome AppArmor profile. Run the
unprivileged preflight again, then verify an actual browser launch with Chrome's
sandbox enabled. In a VPS-hosted thread, have the agent start a disposable app
on loopback, open T3's Preview, click/fill a flow, inspect screenshots and errors,
fix an intentional bug, and repeat. Apply the same before/after gate below.
Installed prerequisites alone do not establish agent-driven browser operation.

Source: [T3 remote browser and host setup](https://github.com/pingdotgg/t3code/blob/main/docs/user/remote-access.md#browser-on-a-remote-environment).

### Set up the browser tools

For standalone CLI sessions:

1. Complete host hardening and the Phase 5 sandbox checks first. Resolve the
   sandbox prerequisites tracked in the [readiness TODO](../.scratch/hetzner-vps/issues/01-fix-provisioning-readiness.md).
2. Install a supported Node.js release as `coder` for Playwright CLI, following
   the selected project's runtime version. Node is needed for these browser
   tools even though the native Codex CLI does not require it.
3. Prefer the project's existing, locked Playwright version when it provides
   the documented CLI. Otherwise install a reviewed, exact `@playwright/cli`
   version in a user-owned tools directory and make `playwright-cli` available
   to the agent. Record Node, Codex, CLI, and browser versions and Ubuntu support;
   refresh commands against that version's documentation before installation.
4. Have `admin` install the reviewed Ubuntu browser dependencies. As `coder`,
   install the matching Chromium binary with the selected tool's browser
   installer. Keep browser execution and user state owned by `coder`.
5. Give each worktree its own browser session and in-memory profile. Make
   screenshot files readable through the agent's image-viewing tool, and make
   snapshots, request details, console output, and dev-server logs available.
   Verify those capabilities in the actual VPS agent session.

The examples below use `playwright-cli`. With a compatible project-local
Playwright dependency, use `npx --no-install playwright cli` instead. Keep
runtime commands on the installed version so a browser action does not download
or upgrade tooling implicitly.

### Keep the app and browser access local

Bind the dev server explicitly to `127.0.0.1`, using a recorded port such as
`5173`. Record the start/stop commands, readiness URL, log path, and fixture-reset
command in the project's instructions. Use development-only accounts and data.
Give concurrent worktrees different ports and session names.

Keep command network access off by default. Configure the local binding and
loopback access needed by the app and browser through the permission system
supported by the recorded Codex version, or narrowly approved commands. Prove
that it works in the actual session; `network_access = false` alone does not
establish a usable localhost workflow. Browser or MCP processes have their own
controls, so command sandbox settings are not proof of their network boundary.

For the reviewed CLI schema, a worktree-local `.playwright/cli.config.json`
can start with:

```json
{
  "browser": {
    "browserName": "chromium",
    "isolated": true,
    "launchOptions": {
      "channel": "chromium",
      "headless": true,
      "chromiumSandbox": true
    },
    "contextOptions": { "viewport": { "width": 1280, "height": 720 } }
  },
  "network": { "allowedOrigins": ["http://127.0.0.1:5173"] },
  "outputDir": ".agent-browser"
}
```

The `chromium` channel selects the full browser's headless mode. Validate the
resolved configuration and sandboxed launch on the selected Ubuntu release.
Add other local app/API origins only when the project needs them. The browser
origin filter is a scoped tool control, not an OS isolation boundary; verify
its behavior. For untrusted projects, apply Phase 7's stronger boundary to the
dev server and browser together. Keep `.agent-browser/` and generated
`.playwright-cli/` files ignored and private; traces can contain request bodies,
cookies, and development data. Keep browser debugging/control endpoints local.

For optional human viewing, run this on the Mac using the tested Tailscale SSH
alias, then open `http://127.0.0.1:5173` locally:

```sh
ssh -N -L 127.0.0.1:5173:127.0.0.1:5173 hetzner-coder
```

The browser workflow needs no new public or tailnet dev-port rule. Tools from
a Mac/T3 session must be configured separately for a VPS Codex CLI session;
prove that the agent on the VPS can operate its own browser.

### Prove the complete feedback loop

Use a disposable web app with a form/button, a visible result, and a harmless
intentional console or local API error. Start its dev server with the recorded
command. Run the following as `coder` from that worktree, exporting the unique
session name into the agent's environment too:

```sh
export PLAYWRIGHT_CLI_SESSION=smoke-web-5173
playwright-cli open http://127.0.0.1:5173 --config=.playwright/cli.config.json
playwright-cli tracing-start
playwright-cli snapshot
```

Have the agent fill and click elements using the returned snapshot refs, then
capture and inspect the result:

```sh
playwright-cli screenshot
playwright-cli console error
playwright-cli requests
```

The agent must identify the intentional error using browser/server evidence,
fix the app source, and clear the browser logs before reloading so the new
evidence describes the corrected run:

```sh
playwright-cli console --clear
playwright-cli requests --clear
playwright-cli reload
```

Repeat the flow and inspect a new screenshot, console output, request details,
and server logs. Capture the before/after result and the absence of the
intentional error. Save the trace and close only this worktree's session:

```sh
playwright-cli tracing-stop
playwright-cli close
```

Gate:

- The actual VPS agent starts the app, navigates, fills/clicks, and visually
  inspects its screenshots; producing image files alone does not pass.
- It diagnoses the intentional error, fixes the source, and confirms the
  corrected UI and browser/server evidence after reload.
- The browser origin policy permits required local requests and rejects an
  unapproved destination; check the dev listener and public IPv4/IPv6 perimeter.
- Versions, commands, and private artifact paths are recorded. The browser and
  dev server stop cleanly, and fixture data can be reset for another run.

This is a live development gate, separate from shell lint and host hardening.
Record its result when provisioned. Browser installation alone does not pass it.
Official sources and the scope of this guidance refresh are in the companion
[research document](hetzner-vps-agent-coding-research.md#headless-browser-feedback-for-web-development).

## Phase 6 - Set up Git access without handing the agent a master key

Choose access per repository:

- Public repositories: anonymous clone; no credential.
- Private read-only work: repository-scoped read credential or deploy key.
- Branch/PR publishing: a separate fine-grained credential limited to the
  needed repositories and permissions.

Avoid SSH-agent forwarding as the default. Any process running as `coder`
during a forwarded session can request signatures from the forwarded agent.
Never copy the workstation's general-purpose private key to the VPS.

Use a two-step publishing workflow:

1. The agent prepares changes, tests, and a proposed commit/PR message.
2. The human reviews the diff and explicitly authorizes commit/push/PR actions.

For higher assurance, keep the VPS credential read-only and perform the final
push from the workstation after pulling or transferring the reviewed branch.

Gate:

- Credential scope and revocation procedure are documented.
- The agent can fetch only the intended private repositories.
- A push to an unapproved repository or protected branch fails.
- No credential appears in shell history, repository files, process arguments,
  or agent instructions.

## Phase 7 - Add per-task and untrusted-code isolation

Use Git worktrees for normal parallel tasks:

```text
~/src/example                 canonical clone and shared Git objects
~/worktrees/example/task-a    agent workspace A
~/worktrees/example/task-b    agent workspace B
```

One agent owns one worktree. Before deleting a worktree, verify its branch,
status, untracked files, and remote state.

For unknown repositories, dependency installers, or code that starts services,
add a stronger boundary:

- preferred: a rootless container with only that worktree bind-mounted;
- stronger: a separate disposable VPS when kernel or container escape risk is
  material;
- never add `coder` to the rootful `docker` group, which is effectively root;
- bind development services to loopback or the Tailscale interface only;
- publish no container port until public-address scanning confirms it remains
  closed;
- mount only the selected worktree, not all of `$HOME`, `.ssh`, or agent auth;
- use ephemeral package caches unless persistence is intentionally required.

Validate the chosen agent inside the container before making containers the
default: nested sandbox mechanisms, filesystem ownership, terminal behavior,
and authentication can differ from the host.

Gate:

- An isolated task cannot read another task's workspace or host credentials.
- Deleting the container leaves the Git worktree intact and reviewable.
- Published test services are reachable only through an SSH tunnel or
  Tailscale, never through the public interface.

## Phase 8 - Make the dotfiles Linux-aware

Do this as a separate reviewed change after the minimal VPS works.

1. Split shared terminal behavior from OS-specific behavior.
2. Add explicit Linux packages/profiles instead of teaching the Mac installer
   to guess silently.
3. Keep machine-local identity and credentials in ignored `.local` files.
4. Create real `~/.codex` and `~/.agents/skills` directories before Stowing so
   runtime directories are not accidentally folded into repo symlinks.
5. Version only authored configuration and instructions. Keep Codex databases,
   sessions, logs, caches, auth state, downloaded plugins, and other runtime
   state local.
6. Generate or curate a Linux Codex config containing only portable keys.
7. Add a temporary-home Stow simulation and a Linux shell-startup test.

Potential package shape:

```text
STOWED/zsh-common/
STOWED/zsh-linux/
STOWED/git-common/
STOWED/git-linux/
STOWED/agents-common/
STOWED/agents-linux/
```

The exact split should follow Stow's real conflict behavior; do not rename the
current packages until a temporary-home simulation proves the migration.

Gate:

- The simulated Linux home gets leaf links, not links for whole runtime dirs.
- `zsh -lic exit`, Git config parsing, and Codex strict config validation pass.
- No `/Users`, `/Applications`, Homebrew, `UseKeychain`, Mac app, secret, or
  generated runtime path appears in the Linux result.
- The existing macOS setup still validates.

## Phase 9 - Recovery, monitoring, and reproducibility

- Maintain a labeled, deletion-protected reusable snapshot taken after OpenSSH
  hardening but before Tailscale and agent/Git/service authentication.
- If a post-Tailscale disaster-recovery snapshot is useful, shut down first and
  label it non-clonable. Never boot it alongside the original with duplicated
  Tailscale state. A clone must be reset, re-enrolled as a new node, re-tagged,
  and matched to the current least-privilege grant before normal network use.
- Keep Hetzner backups enabled for accidental state loss, but treat Git and an
  external secrets record as the authoritative recovery sources. Hetzner keeps
  seven daily backup slots, deletes them with the server, and excludes attached
  Volumes. Snapshots survive source-server deletion but also exclude Volumes.
- Whole-server backups created after authentication contain the credential
  state present on disk. Protect backup access, and revoke/reissue credentials
  after restoring an older backup or before sharing an image for diagnosis.
- Back up any attached Volume and unpushed work through an independent path.
- Configure disk-usage and availability alerts; coding agents can fill disks
  quickly with repositories, dependency caches, containers, and logs.
- Review authentication logs, failed services, pending updates, open sockets,
  UFW rules, and Hetzner firewall rules on a regular schedule.
- Add resource ceilings for unattended experiments: task timeout, disk budget,
  memory/CPU limits, and a maximum spend or server-size boundary.
- Turn the validated manual procedure into idempotent cloud-init or Ansible.
- Rebuild a second disposable VPS from that automation and run the same smoke
  tests. Only then call the host reproducible.

Rebuild drill:

1. Revoke the old agent and Git credentials.
2. Provision a fresh server from the recorded Ubuntu image.
3. Apply firewall and access bootstrap.
4. Run the automated baseline.
5. Restore only repositories and curated configuration.
6. Re-authenticate with newly issued credentials.
7. Validate, then delete the old host and its snapshots/backups according to
   the retention policy.

## Phase 10 - Run always-on services and scheduled agents

The earlier phases assume a person at the Mac. This phase makes the host useful
while the Mac is off. Start after the hardening checklist's always-on baseline
(section 11). That baseline adds swap, a nightly reboot window, lingering
`coder` services, and a healthchecks.io heartbeat that reaches your phone.

### Use the VPS as an independent T3 environment

Run T3, Claude Code, and Codex as `coder`. Provider installations, logins,
configuration, repositories, and worktrees live on the VPS. The Mac and phone
connect as clients, allowing the Mac to sleep while the VPS keeps working.

Install the native T3 CLI as `coder`, matching the Mac client's release train.
For a nightly client:

```sh
curl -fsSL https://t3.codes/install.sh | T3CODE_CHANNEL=nightly sh
export PATH="$HOME/.local/bin:$PATH"
t3 --version
```

Use `T3CODE_VERSION` instead of `T3CODE_CHANNEL` to pin the exact client version.
Verify a fresh non-interactive login finds `t3`, `claude`, and `codex`. Create a
private `~/.t3/service.env` with mode `0600`:

```text
T3CODE_HOST=127.0.0.1
T3CODE_PORT=3773
```

Install the user service and link the environment to your T3 Connect account:

```sh
t3 service install
t3 service status
t3 connect --headless
```

Complete sign-in in your browser. If the service needs to pick up the connection
state, use `t3 service restart` while no agent is working. Have `admin` enable
lingering for `coder` if needed. Verify the unit is active and enabled, and the
listener is `127.0.0.1:3773`.

Sign in to the same T3 Connect account on the Mac and phone and select the VPS.
Under **Settings → Providers**, select that environment and enable Claude and
the existing Codex CLI login from Phase 5. Verify the reported accounts, binary
paths, and actual session permissions. Test a small task with each provider in
a disposable VPS checkout before adding private repositories.

T3 Connect uses an outbound connection, so this route requires no new Hetzner
inbound rule or Tailscale dev-port grant. Direct Tailscale HTTPS is a separate
route with its own policy changes. Mac-managed SSH environments are supported
too; the independent service is the path here for phone access with the Mac off.

Gate: connect from the phone, run a small task, close SSH, and confirm the service
remains active. Verify startup after a reboot separately. Complete Phase 5a in
a VPS-hosted thread; a running service and installed CLIs prove installation.

Sources: [T3 installation and providers](https://github.com/pingdotgg/t3code/blob/main/docs/user/install.md),
[background service](https://github.com/pingdotgg/t3code/blob/main/docs/user/background-service.md),
[remote access](https://github.com/pingdotgg/t3code/blob/main/docs/user/remote-access.md).

**Supervision.** Run everything long-lived as a systemd unit, never as a tmux
session or a process started from SSH. `coder`'s services are user units in
`~/.config/systemd/user/`. Lingering starts them at boot without a login, and
the nightly reboot window proves that they come back on their own. Keep unit
files in Git (for example, in the Linux dotfiles packages from Phase 8) so a
rebuild restores them.

**Scheduling.** Use systemd timers. The host runs in UTC, so name the timezone
in each calendar (`OnCalendar=*-*-* 07:00 America/Los_Angeles`) and set
`Persistent=true` so a run missed during a reboot happens at boot. Give every
job:

- a wall-clock limit (`TimeoutStartSec=` for `Type=oneshot` jobs);
- resource ceilings (`MemoryMax=`, `CPUQuota=`);
- its own healthchecks.io check, pinged on success and at `/fail` on error.
  Silence then becomes an alert, which matters most when nobody is watching.

**Unattended agents.** Nobody can answer an approval prompt at 3 a.m., so an
unattended run must be safe without one:

- use the agent's non-interactive mode (for Codex, `codex exec`) with its
  sandbox on, and check the current docs for how that mode handles approvals;
- give each run a fresh worktree, or a rootless container for unfamiliar code;
- keep network access off unless the task needs it;
- use a Git credential that can push branches and open PRs only on named
  repositories, with branch protection on the default branch;
- use a provider API key created for this host, with a spend limit;
- deliver results as a PR, report, or notification for you to review.

An agent that reads untrusted input (web pages, issues, email) can be steered
by it. Give such a run only credentials whose worst-case misuse you accept.

**Secrets for jobs.** Create per-service keys for this host so you can revoke
them without touching the Mac. Store each key in a `coder`-owned file with
mode `0600` and load it with `EnvironmentFile=`. Keep the source of truth in a
dedicated 1Password vault. If the number of keys grows, switch to a read-only
1Password service account limited to that vault. Keep secrets out of unit
files, Git, and command-line arguments.

**Serving.** Keep services private by default:

- Bind each service to `127.0.0.1`, then publish it to your devices with
  `tailscale serve`, which provides tailnet-only HTTPS.
- Extend the tailnet grant so your Mac and phone can reach `tag:agent-vps` on
  `tcp:443`.
- Test from the phone. If UFW blocks the request, add a matching
  `tailscale0`-only rule.
- For anything public, use an outbound-only tunnel (Cloudflare Tunnel or
  Tailscale Funnel) and keep the Hetzner inbound rule list empty.
- Rootful Docker publishes ports around UFW, so bind container ports to
  `127.0.0.1` and rely on the empty Hetzner firewall as the backstop.

**Data.** Hetzner backups are whole-disk, kept for seven days, and live in the
same account. Give anything that exists only on the VPS, such as a SQLite file
or service state, an independent backup with a tested restore. For example,
use restic to a Hetzner Storage Box or other object storage.

**Access with the Mac off.** The phone added in hardening section 8.5 is the
everyday fallback, and the Hetzner console with `admin`'s password is the last
resort. Prove both with the Mac shut down.

**First candidates from this repository.** These run on the Mac today; check
each for Mac-only dependencies (Keychain, desktop notifications, `/Users`
paths) before moving it:

- Later web (`com.later.web.tailscale` launch agent), which serves the
  reading-list SQLite database over Tailscale. It moves with its database,
  which then needs the independent backup above.
- The Codex limit watcher (`com.kvams.codex-limit-watch`).

Gate, for each service or scheduled job:

- It runs after a reboot without anyone logging in as `coder`.
- A forced failure produces an alert on the phone.
- Its secrets appear in no unit file, Git repository, process argument, or
  shell history.
- Only your devices can reach it, or it is public only through a tunnel.
- Any data that lives only on the VPS has a restore you have tested.

## Tonight's stopping point

A safe first-night milestone is the end of Phase 5, including Phase 5a for web
development:

- patched Ubuntu host;
- tested `admin` and non-sudo `coder` users;
- key-only SSH over Tailscale;
- TCP 22 permitted by tailnet policy only from the designated Mac and phone;
- an intentional Tailscale key-expiry choice with console recovery recorded;
- no public listening services;
- minimal CLI tools;
- Codex installed with approvals and workspace-write sandboxing;
- disposable local smoke test passed;
- for web projects, the agent-driven headless browser feedback loop passed;
- backups enabled and one reusable pre-Tailscale baseline snapshot taken.

Stop there. Private-repository write credentials, rootless containers, dotfiles
porting, unattended agents (Phase 10), and automation are separate changes with
separate failure modes.

## Final acceptance checklist

- Provider console/rescue access is known and tested.
- Ubuntu is supported, updated, and reboot-tested.
- `admin` has sudo; `coder` does not.
- Root/password/keyboard-interactive SSH logins are disabled.
- Public-address scans show no reachable TCP services.
- SSH over Tailscale survives reconnect and reboot.
- Tailnet policy grants TCP 22 to the VPS only from the designated Mac and phone.
- With the Mac off, the phone can reach both users, and the heartbeat alert
      reaches the phone.
- Every always-on service and scheduled job passes the Phase 10 gate.
- Tailscale key expiry and console recovery are intentional and recorded.
- Host and cloud firewall rules match the recorded policy.
- Automatic security updates are enabled and observable.
- Agent runs only as `coder`, in workspace-write mode, with approvals.
- Agent network access is off by default.
- For web projects, Phase 5a passed in the actual VPS agent session: start,
      inspect, interact, diagnose, fix, reload, and verify the app.
- Dev servers and browser control endpoints remain local; optional Mac
      viewing uses an SSH tunnel, and browser access has its own scoped policy.
- No production or general-purpose credentials exist on the VPS.
- Git credentials are repository-scoped and revocable.
- One task maps to one worktree.
- Untrusted code uses a container or disposable VPS.
- No Docker/container port is publicly reachable.
- The reusable snapshot predates Tailscale and agent/Git/service authentication.
- Any post-Tailscale DR snapshot is labeled non-clonable with node-reset instructions.
- Backup, snapshot, credential revocation, and rebuild procedures are
      documented and tested.
- Linux dotfiles are validated independently from the existing macOS setup.

## Sources

Primary-source research and links are maintained in the companion document:
`_docs/hetzner-vps-agent-coding-research.md`.
