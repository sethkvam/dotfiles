# NanoClaw v2 in Docker Sandboxes

## Summary

Pilot NanoClaw locally in a dedicated Docker Sandboxes microVM, using only the
CLI channel and Codex provider. NanoClaw v2 does not currently offer first-class
`sbx` support: the older integration was removed during the v2 documentation
cleanup, and NanoClaw is not one of Docker Sandboxes' built-in agents. This is
therefore a compatibility-gated experiment using Docker's supported `shell`
sandbox with its private Docker Engine.

Promote the setup to Hetzner only if the specific server exposes working KVM
and nested virtualization. Because microVM isolation is required, ordinary
host Docker is not an acceptable VPS fallback.

Primary references:

- [NanoClaw repository](https://github.com/nanocoai/nanoclaw)
- [NanoClaw changelog](https://docs.nanoclaw.dev/changelog)
- [Docker Sandboxes supported agents](https://docs.docker.com/ai/sandboxes/agents/)
- [Docker Sandboxes architecture](https://docs.docker.com/ai/sandboxes/architecture/)

## Local pilot

### 1. Prepare the Mac

Manual:

1. Free at least 50 GiB before starting. At planning time the Mac had only
   about 23 GiB free, which is insufficient headroom for the microVM, its
   private Docker volume, NanoClaw images, and build cache.
2. Upgrade `sbx` from the observed v0.32.0 installation to the current stable
   release.
3. Run `sbx diagnose` and stop if any virtualization, daemon, storage, or
   authentication check fails.
4. Sign in to Docker and select the Locked Down network policy.
5. Create a dedicated host directory such as `~/src/nanoclaw-sandbox`. Do not
   mount dotfiles, SSH directories, credential stores, or unrelated projects.

Gate:

- At least 50 GiB is free.
- `sbx diagnose` passes.
- The effective network policy is deny-by-default.
- The dedicated directory is the only planned host mount.

### 2. Create the microVM

Manual:

1. Launch a named `shell` sandbox, `nanoclaw-local`, using the Docker-enabled
   template supplied by Docker Sandboxes.
2. Mount only the dedicated NanoClaw directory read-write.
3. Do not mount the Mac Docker socket. The sandbox supplies its own Docker
   daemon and Linux kernel boundary.
4. Keep the default outer sandbox resource sizing initially; constrain the
   inner NanoClaw agent containers separately.

Gate:

- `sbx ls` shows only the intended workspace.
- Docker commands inside the sandbox use its private daemon.
- The sandbox cannot see the Mac Docker socket or files outside the workspace.

Reference: [Docker Sandboxes security model](https://docs.docker.com/ai/sandboxes/security/).

### 3. Install NanoClaw inside the microVM

Scripted and interactive:

1. Clone `https://github.com/nanocoai/nanoclaw.git` inside the shared workspace
   and record the exact commit SHA.
2. Run `bash nanoclaw.sh` directly inside the sandbox, rather than from inside
   another agent session.
3. Select the local CLI channel, the Codex provider, ChatGPT subscription
   authentication through NanoClaw's OneCLI vault, and a locally built agent
   image.
4. Do not add Telegram, WhatsApp, extra mounts, Git write credentials, or host
   integrations during the pilot.

Gate:

- NanoClaw setup completes without installing or contacting a host Docker
  daemon.
- Provider credentials are registered through OneCLI and do not appear in the
  checkout, `.env`, process arguments, or shell history.
- The CLI ping/pong check succeeds.

References:

- [NanoClaw installation](https://docs.nanoclaw.dev/installation)
- [NanoClaw Codex provider](https://docs.nanoclaw.dev/extend/providers)
- [NanoClaw CLI channel](https://docs.nanoclaw.dev/channels/cli)

### 4. Harden the nested runtime

Configuration:

- Set `NANOCLAW_EGRESS_LOCKDOWN=true`.
- Set `CONTAINER_CPU_LIMIT=2`.
- Set `CONTAINER_MEMORY_LIMIT=4g`.
- Leave the additional-mount allowlist absent so extra mounts fail closed.
- Never add a global `**` network allow rule.

Review `sbx policy log` after each blocked request and allow only the exact
domains needed for the NanoClaw checkout, package installation, Docker images,
OneCLI, and OpenAI/ChatGPT. Keep credentials in NanoClaw's OneCLI mechanism,
not files in the shared workspace.

Gate:

- NanoClaw refuses to spawn an agent if its egress gateway is unavailable.
- Outer sandbox policy logs show only expected destinations.
- Inner containers enforce the configured CPU and memory caps.
- No additional host path is mounted.

Reference: [NanoClaw security model](https://github.com/nanocoai/nanoclaw/blob/main/docs/SECURITY.md).

### 5. Prove the local pilot

Run these acceptance scenarios:

1. Use `pnpm run chat` for several multi-turn Codex conversations.
2. Stop and restart NanoClaw; confirm conversation state survives.
3. Stop and restart the `nanoclaw-local` sandbox; confirm NanoClaw and its
   private Docker state recover.
4. Attempt to read canary files outside the mounted workspace and confirm they
   are inaccessible.
5. Confirm the NanoClaw agent cannot access the Mac Docker daemon.
6. Exercise a CPU- and memory-heavy task and observe the inner limits.
7. Inspect host listeners and `sbx` published ports; neither should expose a
   NanoClaw service.
8. Inspect the shared workspace for secrets and unexpected generated files.

Keep the pilot local until these checks remain stable for several days.

## Hetzner promotion

### 1. Preserve the hardened-host baseline

Follow `_docs/hetzner-vps-hardening-checklist.md` before adding NanoClaw:

- one human `admin` account with sudo;
- one non-sudo `coder` account;
- ordinary OpenSSH over Tailscale;
- Hetzner Cloud Firewall as the public perimeter;
- console and Rescue recovery tested;
- public SSH removed only after private access is proven;
- powered-off, deletion-protected pre-credential snapshot taken.

Do not apply the macOS-oriented dotfiles wholesale to Ubuntu.

### 2. Apply the KVM stop/go gate

Read-only, as `admin`:

1. Confirm Ubuntu 24.04 or newer and a supported CPU architecture.
2. Check CPU virtualization flags and loaded KVM modules.
3. Confirm `/dev/kvm` exists and is usable by a non-root test process.
4. Run Docker's recommended KVM diagnostics.

Stop if KVM is absent or nested virtualization is disabled. Docker Sandboxes
will not start, and this plan does not downgrade to ordinary Docker. Keep the
deployment local or select a Hetzner dedicated or bare-metal product whose KVM
support is verified before purchase.

Reference: [Docker Sandboxes Linux prerequisites](https://docs.docker.com/ai/sandboxes/get-started/).

### 3. Install without granting host Docker access

Manual and scripted:

1. Install the official `docker-sbx` package only after the KVM gate passes.
2. Add `coder` to `kvm`, but never to `sudo` or the rootful `docker` group.
3. Log out and back in, then prove `coder` can use KVM and still cannot sudo.
4. Authenticate `sbx` with a narrowly scoped, read-only Docker PAT passed over
   stdin. Do not store personal 1Password, SSH-agent, or Hetzner credentials on
   the VPS.
5. Reproduce the local sandbox from the recorded NanoClaw commit and the same
   dedicated workspace layout.

Gate:

- `coder` has only the additional `kvm` group privilege.
- The host has no rootful Docker socket exposed to `coder`.
- The sandbox passes the same mount, network, credential, and resource checks
  as the Mac pilot.

### 4. Prove headless operation

1. Start the Sandbox daemon detached as `coder`.
2. Create and manually stop/start a named `nanoclaw-vps` sandbox.
3. Confirm NanoClaw's service inside the microVM starts correctly each time.
4. Only after those checks, add a minimal `coder` user-level systemd unit that
   starts the sandbox daemon and reattaches the existing named sandbox after a
   reboot. Enable user lingering only if the unit requires it.
5. Publish no ports. Operate the CLI through Tailscale SSH with `sbx exec`.
6. Reboot the VPS and require Tailscale access, the sandbox, NanoClaw health,
   and CLI chat all to recover without public listeners.

Any future messaging channel is a separate reviewed change. It must use an
outbound-only transport compatible with both NanoClaw's egress lockdown and
Docker Sandboxes' network policy.

## Backup, recovery, and rollback

Back up only the shared NanoClaw workspace and state needed for restoration.
Exclude credentials, transient containers, and sandbox VM internals. Test a
restore into a new disposable sandbox before calling the VPS production-ready.

Rollback order:

1. Stop NanoClaw and the sandbox.
2. Revoke the Codex/ChatGPT and Docker sessions.
3. Preserve a redacted state export if required.
4. Remove the sandbox with `sbx rm`.
5. Move the dedicated workspace to Trash if it is no longer needed.
6. On Hetzner, remove `coder` from `kvm` and uninstall `docker-sbx`, or restore
   the protected pre-credential snapshot.
7. Re-run the existing Hetzner verifier and prove Tailscale-only access and the
   absence of unexpected listeners.

## Acceptance criteria

- Docker microVM isolation remains mandatory on both platforms.
- The first working use case is the CLI channel with NanoClaw's Codex provider.
- No host Docker socket, unrelated host directory, or raw provider credential
  crosses into the microVM or an agent container.
- Local persistence, restart, resource-limit, network-policy, and isolation
  tests pass.
- Hetzner promotion occurs only after the live KVM gate passes.
- VPS reboot and recovery are tested while console access and snapshot rollback
  remain available.
- If KVM or headless service behavior fails, the accepted result remains
  local-only rather than weakening the microVM requirement.

## Assumptions and current limitations

- NanoClaw inside `sbx` is an experimental composition, not an upstream-
  supported NanoClaw v2 deployment shape.
- Docker Sandboxes' historical NanoClaw material applied to the older v1 line;
  current v2 documentation no longer presents a first-class integration.
- The dedicated workspace uses a direct read-write mount so NanoClaw state can
  persist and be backed up. The outer microVM can therefore modify that
  directory, which is why nothing else belongs inside it.
- The specific Hetzner server's KVM availability has not been proven and must
  be checked live.
- No messaging integrations, Git write credentials, public ports, or
  production credentials are in scope for the initial pilot.
