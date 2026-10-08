# 03: Provision and validate the Hetzner coding VPS

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Blocked by: 01: Fix provisioning readiness.
Original status: Unmarked reference checklist

**What to build:** Provision and validate the Hetzner coding VPS.

## Imported scope and acceptance criteria

These checks were unmarked templates in the source documents. They are acceptance criteria, not evidence of a current host failure or authorization to provision or change host/remote settings.

### hetzner-vps-hardening-checklist.md

#### 1. Prepare identity and recovery on the Mac

- [ ] Confirm the provisioned key is a 1Password **SSH Key** item, not only a
      document or secure note.
- [ ] Enable 1Password Settings > Developer > Use the SSH Agent.
- [ ] Register both physical YubiKeys as 1Password security keys.
- [ ] Enable Hetzner account 2FA. Hetzner's current YubiKey instructions use
      YubiKey OTP, so confirm the models support that interface.
- [ ] Store 1Password and Hetzner recovery material somewhere available when
      1Password and the everyday YubiKey are both unavailable.
- [ ] Keep one YubiKey physically separate as the backup.
- [ ] Generate or identify separate 1Password SSH keys for `admin` and `coder`.
      The original provisioned/root key is transitional.
- [ ] Download only the bootstrap, administrator, and coder public keys into a
      private scratch directory. They may refer to two or three distinct keys,
      depending on whether the bootstrap key is reused temporarily:
- [ ] Create `admin.keys` and `coder.keys`, one OpenSSH public key per line.
      `admin.keys` may also contain both separately generated YubiKey FIDO2
      public keys. Do not include private keys or non-resident handle files.
- [ ] Record every public-key fingerprint and its corresponding 1Password item
      or physical YubiKey.
#### 2. Set the Hetzner control-plane safeguards

- [ ] Record server ID, name, location, architecture, image, IPv4, and IPv6.
- [ ] Confirm Ubuntu is 24.04 LTS or 26.04 LTS. Rebuild now if the wrong image
      was selected; do not release-upgrade during bootstrap.
- [ ] Enable server deletion protection.
- [ ] Enable daily backups.
- [ ] Attach a Cloud Firewall with one inbound rule: TCP 22 from the current
      trusted IPv4 `/32` and, only if used, trusted IPv6 `/128`.
- [ ] Add no other inbound rule. Leaving the outbound-rule list empty allows
      outbound traffic under Hetzner's documented firewall semantics.
- [ ] Open the browser console and locate the Rescue controls.
- [ ] If console access is available, record the server host-key fingerprint:
#### 4. Audit the untouched host

- [ ] `/etc/os-release`, kernel, disks, and mounts match the provisioned server.
- [ ] No unexpected failed service exists.
- [ ] Only expected listeners exist; on a fresh image this should principally
      be SSH and provider/system services.
- [ ] Current sshd effective settings and snippets are recorded.
- [ ] No unexpected user or authorized key exists.
- [ ] Cloud-init is complete.
#### 6. Disable root and password SSH

- [ ] Key login as `admin` succeeds.
- [ ] Key login as `coder` succeeds.
- [ ] Root login fails.
- [ ] Password-only login fails:
- [ ] `ssh -G hetzner-admin | grep -i forwardagent` reports `no`.
#### 10. Run the final host verification

- [ ] Zero verifier failures.
- [ ] Every listening socket is expected.
- [ ] Hetzner Cloud Firewall has no public TCP 22 rule.
- [ ] Public-IP SSH fails from the Mac.
- [ ] SSH over Tailscale works for both users.
- [ ] The narrow tailnet grant allows TCP 22 only from the designated Mac and phone.
- [ ] The Tailscale key-expiry choice and recovery path are recorded.
- [ ] Deletion protection and backups remain enabled.
- [ ] Both YubiKeys and recovery paths remain accounted for.
#### 12. Hardening complete; development setup may begin

- [ ] Record compatible Node, Codex, Playwright CLI, and Chromium versions;
      `admin` installs reviewed OS dependencies and `coder` runs the tools.
- [ ] The dev server binds to loopback, with start/stop, readiness, log, and
      fixture-reset instructions; each worktree has its own port and session.
- [ ] The actual VPS agent can navigate, fill/click, view screenshots, inspect
      console/request errors, and read server logs.
- [ ] The agent diagnoses an intentional local error, fixes the app, reloads,
      and verifies the corrected UI with before/after evidence.
- [ ] Browser access is scoped and checked separately from command sandbox
      access. The public IPv4/IPv6 perimeter remains closed to dev/control ports.
- [ ] Browser profiles and artifacts stay private; the browser/dev server stop
      cleanly and fixtures can be reset. Optional Mac viewing uses an SSH tunnel.

[Operator/curriculum reference](../../../_docs/hetzner-vps-hardening-checklist.md).

### hetzner-vps-agent-coding-plan.md

#### Final acceptance checklist

- [ ] Provider console/rescue access is known and tested.
- [ ] Ubuntu is supported, updated, and reboot-tested.
- [ ] `admin` has sudo; `coder` does not.
- [ ] Root/password/keyboard-interactive SSH logins are disabled.
- [ ] Public-address scans show no reachable TCP services.
- [ ] SSH over Tailscale survives reconnect and reboot.
- [ ] Tailnet policy grants TCP 22 to the VPS only from the designated Mac and phone.
- [ ] Tailscale key expiry and console recovery are intentional and recorded.
- [ ] Host and cloud firewall rules match the recorded policy.
- [ ] Automatic security updates are enabled and observable.
- [ ] Agent runs only as `coder`, in workspace-write mode, with approvals.
- [ ] Agent network access is off by default.
- [ ] For web projects, Phase 5a passed in the actual VPS agent session: start,
      inspect, interact, diagnose, fix, reload, and verify the app.
- [ ] Dev servers and browser control endpoints remain local; optional Mac
      viewing uses an SSH tunnel, and browser access has its own scoped policy.
- [ ] No production or general-purpose credentials exist on the VPS.
- [ ] Git credentials are repository-scoped and revocable.
- [ ] One task maps to one worktree.
- [ ] Untrusted code uses a container or disposable VPS.
- [ ] No Docker/container port is publicly reachable.
- [ ] The reusable snapshot predates Tailscale and agent/Git/service authentication.
- [ ] Any post-Tailscale DR snapshot is labeled non-clonable with node-reset instructions.
- [ ] Backup, snapshot, credential revocation, and rebuild procedures are
      documented and tested.
- [ ] Linux dotfiles are validated independently from the existing macOS setup.

[Operator/curriculum reference](../../../_docs/hetzner-vps-agent-coding-plan.md).

## Source

- Source: `_docs/hetzner-vps-hardening-checklist.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`; original snapshot preserved.
- Source: `_docs/hetzner-vps-agent-coding-plan.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`; original snapshot preserved.

## Comments

### 2026-10-08 — scope: always-on host

The VPS is now meant to run agents, scheduled jobs, and services while the Mac
is off, not only interactive sessions. The guides changed to match:

- Hardening section 8.5 adds the phone (Termius key plus a tailnet grant) as a
  second access device.
- New hardening section 11 adds the always-on baseline: swap, a nightly
  automatic-reboot window, lingering `coder` services, and a healthchecks.io
  heartbeat. The DR snapshot and hand-off sections move to 12 and 13.
- Development Phase 10 covers always-on services and scheduled agents.
- Acceptance additions: with the Mac off, the phone reaches both users and the
  heartbeat alert reaches the phone; each service and job passes the Phase 10
  gate.
