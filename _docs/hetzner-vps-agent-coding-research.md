# Hetzner VPS Agent-Coding Research

Initially checked against primary documentation on 2026-07-14. Provider,
Ubuntu, Tailscale access-control, key-expiry, and snapshot/clone guidance was
refreshed on 2026-08-11. This is the source record for
`_docs/hetzner-vps-agent-coding-plan.md`, not a command-by-command runbook.

The headless browser section was checked against current official Playwright
and OpenAI guidance on 2026-10-01. This refresh records the chosen development
workflow; no browser packages were installed and no VPS browser gate was run.

## Hetzner access and perimeter

- A Cloud server created without an SSH key receives an emailed root password,
  which must be changed at first login. A server created with a key uses that
  key for root's first SSH login. Hetzner documents the initial connection,
  browser VNC console, password reset, and SSH-key replacement through Rescue:
  [connect](https://docs.hetzner.com/cloud/servers/getting-started/connecting-to-the-server/),
  [VNC console](https://docs.hetzner.com/cloud/servers/getting-started/vnc-console/),
  [reset password](https://docs.hetzner.com/cloud/servers/how-to-rescue/reset-password/),
  [replace an SSH key](https://docs.hetzner.com/cloud/servers/how-to-rescue/change-ssh-key/).
- Hetzner Cloud Firewalls are stateful. With inbound rules configured, traffic
  not allowed by a rule is dropped; if no outbound rules are configured,
  outbound traffic is allowed. Firewall changes affect new connections rather
  than an already-established connection. Provider services such as Rescue,
  metadata, DNS, and DHCP have documented exceptions:
  [create a firewall](https://docs.hetzner.com/cloud/firewalls/getting-started/creating-a-firewall/),
  [firewall FAQ](https://docs.hetzner.com/cloud/firewalls/faq/).
- Hetzner supports server deletion protection. Rebuild operations replace the
  server's disks, so recovery access and a verified backup must precede risky
  host changes: [server FAQ](https://docs.hetzner.com/cloud/servers/faq/).

Operational implication: begin with TCP 22 allowed only from the current
trusted source IP, keep a known-good session open while testing changes from a
second terminal, and remove public SSH only after a private path is proven.

## Ubuntu support and updates

- Ubuntu 26.04 is the current LTS and Ubuntu 24.04 remains supported. A freshly
  provisioned server already on either supported LTS does not need a release
  upgrade during bootstrap:
  [Ubuntu Server download](https://ubuntu.com/download/server),
  [26.04 release notes](https://documentation.ubuntu.com/release-notes/26.04/),
  [release lifecycle](https://ubuntu.com/about/release-cycle).
- Ubuntu Server uses `unattended-upgrades` for daily security updates. Verify
  the timers and policy rather than assuming the image retained defaults.
  Automatic reboots are separately configurable and should start disabled
  until a maintenance policy exists:
  [automatic updates](https://documentation.ubuntu.com/server/how-to/software/automatic-updates/),
  [security updates](https://documentation.ubuntu.com/security/security-updates/).

Suggested verification:

```bash
systemctl status apt-daily.timer apt-daily-upgrade.timer
apt-config dump | grep -i unattended
sudo unattended-upgrade --dry-run --debug
test ! -e /var/run/reboot-required || cat /var/run/reboot-required.pkgs
```

## OpenSSH

Ubuntu recommends ED25519 keys, configuration snippets under
`/etc/ssh/sshd_config.d/`, and syntax validation with `sshd -t` before applying
a change. The main file includes snippets near its start; because OpenSSH
generally uses the first obtained value for a directive, inspect cloud-init
snippets and use an early, explicit hardening file:
[Ubuntu OpenSSH server](https://documentation.ubuntu.com/server/how-to/security/openssh-server/).

The plan therefore keeps one working session open, disables root/password and
keyboard-interactive login only after the two replacement users are tested,
and inspects effective values with `sshd -T`. Moving SSH to an unusual port is
not used as a security boundary.

## Tailscale and UFW

- Standard OpenSSH can operate over a Tailscale address while preserving the
  host's normal SSH keys and policy. Tailscale SSH is a different feature with
  Tailscale-managed authentication and authorization:
  [Linux install](https://tailscale.com/docs/install/linux),
  [SSH over Tailscale](https://tailscale.com/docs/reference/ssh-over-tailscale),
  [Tailscale SSH](https://tailscale.com/docs/features/tailscale-ssh).
- Tailscale documents a UFW lockdown sequence. It normally traverses existing
  firewalls and can fall back to its DERP relays, so an inbound UDP rule should
  not be added reflexively; inspect connectivity with `tailscale netcheck`
  first:
  [secure an Ubuntu server with UFW](https://tailscale.com/docs/how-to/secure-ubuntu-server-with-ufw),
  [firewall behavior](https://tailscale.com/docs/integrations/firewalls).
- Grants are Tailscale's current least-privilege policy mechanism. Because
  grants and legacy ACL permissions are additive, a narrow TCP 22 grant does
  not override an existing allow-all rule. Tags are intended for non-human
  server identities; applying one replaces the device's user identity:
  [grants](https://tailscale.com/docs/features/access-control/grants),
  [device tags](https://tailscale.com/docs/features/tags).
- Tagged-device key expiry is disabled by default. If expiry is enabled for a
  remote server, an expired node loses tailnet connectivity and forced
  reauthentication can interrupt the only session. Keep a provider-console
  recovery path and make the choice explicit:
  [key expiry](https://tailscale.com/docs/features/access-control/key-expiry).

The plan uses ordinary OpenSSH over Tailscale first because it leaves SSH
authentication and the Hetzner recovery path conceptually separate. It also
restricts TCP 22 at both the Tailscale-policy and host-firewall layers.

## Docker isolation and firewall caveat

- Docker-published container ports are diverted before UFW's normal input and
  output chains, so an ordinary UFW deny policy does not reliably block a
  published Docker port:
  [Docker packet filtering and firewalls](https://docs.docker.com/engine/network/packet-filtering-firewalls/).
- Docker documents `DOCKER-USER` for filtering before its forwarding rules and
  warns that disabling Docker firewall management usually breaks networking:
  [Docker with iptables](https://docs.docker.com/engine/network/firewall-iptables/).
- Membership in the rootful `docker` group grants root-level privileges.
  Rootless mode runs the daemon and containers without root:
  [Linux post-installation](https://docs.docker.com/engine/install/linux-postinstall/),
  [rootless mode](https://docs.docker.com/engine/security/rootless/).
- Docker currently documents Ubuntu 24.04 and 26.04 among supported Ubuntu
  releases: [install Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/).

Operational implication: keep Hetzner's firewall as the public perimeter, do
not put the coding user in the rootful Docker group, prefer rootless containers,
bind development ports to `127.0.0.1`, and reach them through SSH forwarding or
Tailscale.

## Hetzner backups and snapshots

- Backups are automatic daily copies with seven slots. They are tied to their
  server and are removed when that server is deleted.
- Snapshots are manual, persist until deleted, can have deletion protection,
  and survive deletion of the source server.
- Neither server backups nor snapshots include attached Volumes.
- Hetzner recommends powering the server down for a disk-consistent backup or
  snapshot:
  [overview](https://docs.hetzner.com/cloud/servers/backups-snapshots/overview/),
  [backup and snapshot FAQ](https://docs.hetzner.com/cloud/servers/backups-snapshots/faq/).
- A snapshot taken after Tailscale enrollment contains the node's persisted
  identity. Booting a clone alongside the original can create duplicate node
  keys and the same Tailscale IP. Tailscale directs operators to completely
  remove state and re-enroll one copy as a new node:
  [duplicate node-key recovery](https://tailscale.com/docs/reference/troubleshooting/network-configuration/multiple-devices-same-100.x-ip-address),
  [uninstall and reset](https://tailscale.com/docs/features/client/uninstall).

Operational implication: Git remains the source backup; attached Volumes and
unpushed work need an independent backup. Take the reusable protected,
powered-off baseline after OpenSSH hardening but before Tailscale and all
development credentials. Treat a later post-Tailscale snapshot as non-clonable
disaster recovery, and schedule a real restore-to-new-server test.

## Codex CLI on a headless VPS

- Codex is a native Rust CLI; Node.js is not a runtime prerequisite. The current
  official Linux installer is:

  ```bash
  curl -fsSL https://chatgpt.com/codex/install.sh | sh
  ```

  npm and platform-specific GitHub release installation remain alternatives.
  Official requirements currently list Ubuntu 20.04 or newer, recommend Git
  2.23 or newer, and specify 4 GB RAM minimum with 8 GB recommended:
  [Codex repository](https://github.com/openai/codex),
  [installation requirements](https://github.com/openai/codex/blob/main/docs/install.md).
- For a headless host, the documented device flow is
  `codex login --device-auth`. Device authentication is beta and may need to be
  enabled in personal security settings or by a workspace administrator.
  Documented alternatives include an SSH callback tunnel, securely transferring
  a locally created `~/.codex/auth.json`, or API-key login:
  [Codex authentication](https://developers.openai.com/codex/auth).
- `~/.codex/auth.json` contains access tokens and must be handled like a
  password: owner-only permissions, never committed, and revoked if an image or
  restored backup may have exposed an old copy.

Operational implication: install and authenticate as the non-sudo coding user,
start with approvals plus workspace-write sandboxing and network disabled, and
do not give that account the Docker socket, provider API tokens, broad GitHub
credentials, or a forwarded general-purpose SSH agent.

## Headless browser feedback for web development

The chosen web-development environment runs Codex, the loopback dev server,
and headless Chromium as `coder` on the VPS. Playwright CLI gives the agent
browser interaction and inspection; development Phase 5a records the manual
setup and a live edit/inspect/interact/debug/reload acceptance check.

- Playwright CLI supports coding-agent browser control, a project-local CLI
  where compatible, and browser/dependency installation. It requires Node.js;
  use a supported project runtime and a reviewed, recorded tool version:
  [CLI installation](https://playwright.dev/agent-cli/installation).
- The CLI supports headless execution, in-memory profiles, named sessions,
  launch options, an output directory, and browser origin filtering. These are
  tool controls to verify on the chosen host, not a replacement for OS isolation:
  [CLI configuration](https://playwright.dev/agent-cli/configuration).
- Playwright's `chromium` channel uses the full browser's headless mode. Browser
  binaries are tied to the Playwright version; provision matching binaries and
  Ubuntu dependencies: [browser guidance](https://playwright.dev/docs/browsers).
- Snapshot refs support clicks and form input. Screenshots provide visual
  evidence; request details, console output, and traces support diagnosis:
  [interaction](https://playwright.dev/agent-cli/commands/interaction),
  [screenshots](https://playwright.dev/agent-cli/commands/screenshots-pdf),
  [console](https://playwright.dev/agent-cli/commands/console-eval),
  [requests](https://playwright.dev/agent-cli/commands/network-routing),
  [tracing](https://playwright.dev/agent-cli/commands/tracing).
- Codex command sandbox network settings do not govern every browser/MCP
  surface. Check the controls on the actual execution path:
  [OpenAI permissions](https://learn.chatgpt.com/docs/permissions#what-the-network-proxy-does-not-control).

Operational implication: keep the app and browser control local, allow only
the development origins required by the project, and use an SSH tunnel for
optional Mac viewing. Provide private, ignored browser artifacts and resettable
fixtures. Require the actual VPS agent to view the screenshots and fix a
reproduced error before calling the browser workflow ready.

## Development-tool baseline

Install a small host base, then let each repository's version files and
lockfiles select its language stack:

```text
git git-lfs curl ca-certificates gnupg build-essential pkg-config
unzip zip jq ripgrep fd-find tmux
```

Primary installation/version references:

- Node release status: [Node.js releases](https://nodejs.org/en/about/previous-releases)
- Python and Python tools: [uv installation](https://docs.astral.sh/uv/getting-started/installation/)
- Rust: [rustup installation](https://rust-lang.org/tools/install/)
- Go: [Go installation](https://go.dev/doc/install)
- Git: [Git on Linux](https://git-scm.com/install/linux)
- GitHub CLI: [official Linux install](https://github.com/cli/cli/blob/trunk/docs/install_linux.md)

Avoid installing every language globally “just in case.” Keep toolchains
user-scoped and add them only when a selected repository requires them.
