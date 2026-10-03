# Hetzner Ubuntu VPS Hardening Checklist

Project progress is tracked in the [Local Markdown issue](../.scratch/hetzner-vps/issues/03-provision-and-validate-vps.md).
The procedures below are reusable reference instructions.

This is the ordered operator runbook for a fresh Hetzner Ubuntu VPS used for
interactive cloud agentic coding. It assumes Ubuntu 24.04 LTS or 26.04 LTS,
`admin` as the human sudo account, `coder` as the non-sudo development account,
ordinary OpenSSH over Tailscale, and a Mac using the 1Password SSH agent.

Last guidance refresh: 2026-08-12. The bundle supports both Ubuntu releases,
but it has only received local/static validation; its behavior on your VPS is
not proven until every live gate below passes.

Headless browser development guidance added: 2026-10-01. After hardening,
web projects must pass the agent-driven browser gate in development Phase 5a.

The scripts live in `_scripts/hetzner-vps/`. The preferred entrypoint is
`setup.sh`: transfer the directory once, run that one script on the fresh VPS,
and resume its installed `hetzner-agent-bootstrap` command after planned
shutdowns or reconnections. It orchestrates the dry-run-first component scripts
and manual gates while storing only public keys and non-secret choices.

`operator-wizard.sh` remains an optional Mac-side preview of the provider steps.
The numbered sections below are the audit trail and manual fallback for what the
one-stop entrypoint performs.

## Run order at a glance

| Order | Where | Action | Stop/go proof |
| --- | --- | --- | --- |
| 1 | Mac | Prepare 1Password keys, both YubiKeys, and offline recovery | Only public keys enter the transfer bundle |
| 2 | Hetzner Console | Enable account/provider safeguards and source-restricted SSH | Console/Rescue and expected host identity are recorded |
| 3 | Mac to VPS | Make the first root connection and copy scripts/public keys | Host fingerprint matches |
| 4 | VPS | Run `00-audit.sh` | Every listener, user, key, and failed unit is explained |
| 5 | VPS | Dry-run/apply `10-bootstrap-users.sh` | Fresh `admin` and `coder` sessions work; only `admin` can sudo |
| 6 | VPS | Dry-run/apply `20-harden-ssh.sh` | Fresh user logins work; root/password login fails |
| 7 | Hetzner Console | Power off and take the reusable baseline snapshot | Snapshot predates Tailscale and all agent/Git/service credentials |
| 8 | VPS, Mac, and Tailscale | Install/enroll Tailscale; restrict TCP 22; decide key expiry | Only the designated Mac can reach the VPS on TCP 22 |
| 9 | VPS and Hetzner | Dry-run/apply `30-lockdown-ufw-tailscale.sh`, then remove public SSH | SSH over Tailscale works; public-IP SSH fails |
| 10 | VPS and Hetzner | Run `90-verify.sh` and sign off manual warnings | Zero verifier failures |
| 11 | Hetzner Console | Optionally take a non-clonable disaster-recovery snapshot | Restore restrictions are recorded with the snapshot |
| 12 | VPS | Set up isolated development and headless browser feedback for web projects | No personal/control-plane credentials; the VPS agent passes development Phase 5a |

## Safety rules

- Keep the original root SSH session open until the checklist explicitly says
  a reboot is safe.
- Use a second terminal for every login test. An existing connection does not
  prove a new connection will work.
- Keep the Hetzner browser console or Rescue System available throughout.
- Run each mutating script once without `--apply`, review its output, then run
  the same command with `--apply`.
- Do not install Tailscale, Docker, Codex, Git write credentials, `op`, or other
  agent tooling until the reusable pre-Tailscale snapshot is complete.
- Never copy a private SSH key to the VPS. Only copy public keys.
- Do not put the Hetzner API token on the VPS.
- Never boot two machines from a snapshot containing the same Tailscale node
  state. A clone must be reset and re-enrolled before normal network use.
- Stop immediately when a gate fails. Do not compensate by opening SSH to the
  world or re-enabling password/root SSH.

## What remains manual

The scripts intentionally cannot or should not automate:

- 1Password and YubiKey enrollment;
- Hetzner account 2FA, Cloud Firewall, backups, deletion protection, Rescue,
  and snapshots;
- verification of the server's host key through an independent channel;
- setting the administrator's local sudo password;
- Tailscale browser enrollment;
- applying a least-privilege Tailscale grant and reviewing broader policy;
- choosing and recording the server's Tailscale key-expiry behavior;
- proving fresh SSH connections from the Mac;
- proving the public IP is unreachable from outside Hetzner.

## Script map

| Script | Mutates host | Purpose |
| --- | --- | --- |
| `setup.sh` | After confirmation | Preferred self-installing, resumable entrypoint; orchestrates the entire checklist |
| `00-audit.sh` | No | Inventory OS, services, sockets, SSH, users, firewall, Tailscale, and updates |
| `operator-wizard.sh` | No | On the Mac, open provider consoles and require confirmation of manual gates; store no values |
| `10-bootstrap-users.sh` | With `--apply` | Patch Ubuntu, install baseline packages, create users, install public keys, enable update timers |
| `20-harden-ssh.sh` | With `--apply` | Install and validate the key-only SSH policy, then reload SSH |
| `30-lockdown-ufw-tailscale.sh` | With all confirmation flags and `--apply` | Back up and replace UFW rules with Tailscale-only SSH |
| `90-verify.sh` | No | Fail/pass report for host-visible hardening controls |

## Preferred one-stop path

From the dotfiles root on the Mac, transfer the complete bundle and start one
interactive command on the fresh server:

```sh
scp -r _scripts/hetzner-vps hetzner-bootstrap:/root/
ssh -t hetzner-bootstrap 'cd /root/hetzner-vps && ./setup.sh'
```

The first invocation installs the bundle under
`/usr/local/lib/hetzner-hardening` and creates this stable command:

```sh
sudo hetzner-agent-bootstrap
```

Use that same command every time it asks you to resume. In particular, the
wizard exits intentionally so you can:

1. complete any Ubuntu-required reboot, reconnect, and resume;
2. power off, create the reusable pre-Tailscale snapshot, restart, and resume;
3. reconnect through Tailscale, then resume before UFW/public-SSH lockdown;
4. optionally power off for the explicitly non-clonable DR snapshot.

No other hardening script needs to be invoked directly. The entrypoint shows
each component's dry run and asks before applying it. Inspect progress at any
time with:

```sh
sudo hetzner-agent-bootstrap --status
```

By default, `setup.sh` reuses root's provisioned public key for both replacement
accounts; its private half remains in the local 1Password SSH agent. To use
distinct public keys, copy them with the bundle and provide them on the first
invocation:

```sh
./setup.sh \
  --admin-keys /root/hetzner-vps-keys/admin.keys \
  --coder-keys /root/hetzner-vps-keys/coder.keys \
  --hostname <HOSTNAME>
```

The script never asks for or stores a private SSH key, 1Password credential,
YubiKey secret, Hetzner API token, Tailscale auth key, or service credential.

## 1. Prepare identity and recovery on the Mac

Manual, before connecting:

- Confirm the provisioned key is a 1Password **SSH Key** item, not only a
      document or secure note.
- Enable 1Password Settings > Developer > Use the SSH Agent.
- Register both physical YubiKeys as 1Password security keys.
- Enable Hetzner account 2FA. Hetzner's current YubiKey instructions use
      YubiKey OTP, so confirm the models support that interface.
- Store 1Password and Hetzner recovery material somewhere available when
      1Password and the everyday YubiKey are both unavailable.
- Keep one YubiKey physically separate as the backup.
- Generate or identify separate 1Password SSH keys for `admin` and `coder`.
      The original provisioned/root key is transitional.
- Download only the bootstrap, administrator, and coder public keys into a
      private scratch directory. They may refer to two or three distinct keys,
      depending on whether the bootstrap key is reused temporarily:

  ```sh
  install -d -m 0700 ~/Downloads/hetzner-vps-keys
  chmod 0600 ~/Downloads/hetzner-vps-keys/*.pub
  ssh-keygen -lf ~/Downloads/hetzner-vps-keys/bootstrap.pub
  ssh-keygen -lf ~/Downloads/hetzner-vps-keys/admin.pub
  ssh-keygen -lf ~/Downloads/hetzner-vps-keys/coder.pub
  install -d -m 0700 ~/.ssh
  install -m 0600 ~/Downloads/hetzner-vps-keys/admin.pub ~/.ssh/hetzner-admin.pub
  install -m 0600 ~/Downloads/hetzner-vps-keys/coder.pub ~/.ssh/hetzner-coder.pub
  ```

- Create `admin.keys` and `coder.keys`, one OpenSSH public key per line.
      `admin.keys` may also contain both separately generated YubiKey FIDO2
      public keys. Do not include private keys or non-resident handle files.
- Record every public-key fingerprint and its corresponding 1Password item
      or physical YubiKey.

Suggested temporary Mac SSH entry for the provisioned root key:

```sshconfig
Host hetzner-bootstrap
  HostName <PUBLIC_IPV4>
  User root
  IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
  IdentityFile ~/Downloads/hetzner-vps-keys/bootstrap.pub
  IdentitiesOnly yes
  ForwardAgent no
```

Gate 1:

- Both YubiKeys and offline recovery are accounted for.
- The public-key fingerprints are known.
- No private key or Hetzner API token is in the dotfiles repo or scratch transfer
  bundle.

Sources: [1Password SSH agent](https://www.1password.dev/ssh/agent),
[1Password security keys](https://support.1password.com/security-key/),
[Hetzner 2FA](https://docs.hetzner.com/general/security-and-identify/two-factor-authentication/),
[Yubico FIDO2 SSH](https://developers.yubico.com/SSH/Securing_SSH_with_FIDO2.html).

## 2. Set the Hetzner control-plane safeguards

Manual, in Hetzner Console:

- Record server ID, name, location, architecture, image, IPv4, and IPv6.
- Confirm Ubuntu is 24.04 LTS or 26.04 LTS. Rebuild now if the wrong image
      was selected; do not release-upgrade during bootstrap.
- Enable server deletion protection.
- Enable daily backups.
- Attach a Cloud Firewall with one inbound rule: TCP 22 from the current
      trusted IPv4 `/32` and, only if used, trusted IPv6 `/128`.
- Add no other inbound rule. Leaving the outbound-rule list empty allows
      outbound traffic under Hetzner's documented firewall semantics.
- Open the browser console and locate the Rescue controls.
- If console access is available, record the server host-key fingerprint:

  ```sh
  ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
  ```

If the fingerprint cannot be obtained independently before first SSH, use
trust-on-first-use, then verify and record it immediately after connecting.

Gate 2:

- Deletion protection and backups are enabled.
- Public SSH is source-restricted.
- Console/Rescue access is understood.
- The expected host fingerprint is recorded or explicitly marked TOFU-pending.

Sources: [Hetzner firewall creation](https://docs.hetzner.com/cloud/firewalls/getting-started/creating-a-firewall/),
[firewall behavior](https://docs.hetzner.com/cloud/firewalls/faq/),
[VNC console](https://docs.hetzner.com/cloud/servers/getting-started/vnc-console/),
[Rescue key replacement](https://docs.hetzner.com/cloud/servers/how-to-rescue/change-ssh-key/).

## 3. Make the first connection and transfer the runbook

Manual, from the dotfiles root on the Mac:

```sh
ssh hetzner-bootstrap
```

On the VPS, inspect the fingerprint and compare it with Gate 2:

```sh
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Keep that root session open. From a second Mac terminal:

```sh
ssh hetzner-bootstrap \
  'install -d -m 0755 /usr/local/lib/hetzner-hardening; install -d -m 0700 /root/hetzner-hardening/keys'
scp \
  _scripts/hetzner-vps/lib.sh \
  _scripts/hetzner-vps/00-audit.sh \
  _scripts/hetzner-vps/10-bootstrap-users.sh \
  _scripts/hetzner-vps/20-harden-ssh.sh \
  _scripts/hetzner-vps/30-lockdown-ufw-tailscale.sh \
  _scripts/hetzner-vps/90-verify.sh \
  hetzner-bootstrap:/usr/local/lib/hetzner-hardening/
scp ~/Downloads/hetzner-vps-keys/admin.keys \
  ~/Downloads/hetzner-vps-keys/coder.keys \
  hetzner-bootstrap:/root/hetzner-hardening/keys/
ssh hetzner-bootstrap \
  'chmod 0755 /usr/local/lib/hetzner-hardening/*.sh; chmod 0600 /root/hetzner-hardening/keys/*'
```

Optional integrity comparison:

```sh
shasum -a 256 \
  _scripts/hetzner-vps/lib.sh \
  _scripts/hetzner-vps/00-audit.sh \
  _scripts/hetzner-vps/10-bootstrap-users.sh \
  _scripts/hetzner-vps/20-harden-ssh.sh \
  _scripts/hetzner-vps/30-lockdown-ufw-tailscale.sh \
  _scripts/hetzner-vps/90-verify.sh
ssh hetzner-bootstrap 'sha256sum /usr/local/lib/hetzner-hardening/*.sh'
```

The paths differ; compare hashes by filename.

Gate 3:

- The host fingerprint matches the recorded value.
- The transfer directory contains only shell scripts and public-key files.
- The original root session is still open.

## 4. Audit the untouched host

Read-only, in the root session:

```sh
cd /usr/local/lib/hetzner-hardening
./00-audit.sh | tee /root/hetzner-audit-before.txt
```

Review:

- `/etc/os-release`, kernel, disks, and mounts match the provisioned server.
- No unexpected failed service exists.
- Only expected listeners exist; on a fresh image this should principally
      be SSH and provider/system services.
- Current sshd effective settings and snippets are recorded.
- No unexpected user or authorized key exists.
- Cloud-init is complete.

Gate 4: explain every listener, failed unit, user, and authorized key before
allowing mutation.

## 5. Patch Ubuntu and create `admin` and `coder`

Dry run:

```sh
cd /usr/local/lib/hetzner-hardening
./10-bootstrap-users.sh \
  --admin-keys /root/hetzner-hardening/keys/admin.keys \
  --coder-keys /root/hetzner-hardening/keys/coder.keys \
  --hostname <HOSTNAME>
```

Compare every printed fingerprint with 1Password/YubiKey records. Apply only
after they match:

```sh
./10-bootstrap-users.sh \
  --admin-keys /root/hetzner-hardening/keys/admin.keys \
  --coder-keys /root/hetzner-hardening/keys/coder.keys \
  --hostname <HOSTNAME> \
  --apply
```

Set the administrator's local sudo password interactively. A generated value
may be stored in 1Password, but it is not passed on a command line:

```sh
passwd admin
```

The `coder` password remains locked. The script does not enable SSH passwords.

From two new Mac terminals, test while root remains connected:

```sh
ssh -o User=admin -o IdentityFile=~/Downloads/hetzner-vps-keys/admin.pub \
  -o IdentitiesOnly=yes hetzner-bootstrap
sudo -v
id
```

```sh
ssh -o User=coder -o IdentityFile=~/Downloads/hetzner-vps-keys/coder.pub \
  -o IdentitiesOnly=yes hetzner-bootstrap
id
sudo -n true
```

Expected: `admin` can sudo after human authentication. `coder` is not in the
sudoers file and the last command fails.

If `/var/run/reboot-required` exists:

1. Reconfirm console/Rescue and both users' keys.
2. Reboot from the root session.
3. Reconnect as both users and repeat the tests.
4. Use `admin` for subsequent sudo commands; retain a root connection until
   SSH hardening completes if no reboot was required.

Gate 5:

- `admin` has working key login and sudo.
- `coder` has working key login and no sudo/docker membership.
- Both work after any required reboot.
- The baseline packages and update timers installed without errors.

## 6. Disable root and password SSH

Run from `admin` with a separate known-good `admin` session kept open.

Dry run:

```sh
cd /usr/local/lib/hetzner-hardening
sudo ./20-harden-ssh.sh --confirmed-fresh-logins
```

Apply:

```sh
sudo ./20-harden-ssh.sh --confirmed-fresh-logins --apply
```

The script writes `/etc/ssh/sshd_config.d/00-agent-host-hardening.conf`, backs
up an existing file, runs `sshd -t`, verifies effective values for both users,
and reloads SSH. It restores the previous file if validation or reload fails.

From fresh Mac terminals:

- Key login as `admin` succeeds.
- Key login as `coder` succeeds.
- Root login fails.
- Password-only login fails:

  ```sh
  ssh -o PubkeyAuthentication=no \
    -o PreferredAuthentications=password \
    admin@<PUBLIC_IPV4>
  ```

- `ssh -G hetzner-bootstrap | grep -i forwardagent` reports `no`.

Gate 6: do not close the known-good session until every fresh-connection test
has the expected result.

Source: [Ubuntu OpenSSH hardening](https://documentation.ubuntu.com/server/how-to/security/openssh-server/).

## 7. Take the reusable pre-Tailscale baseline snapshot

This is the reusable clean baseline. It contains the patched OS, replacement
users, authorized public keys, and hardened OpenSSH policy. It must not contain
Tailscale state, agent tooling, Git credentials, `op`, or application secrets.

1. Run the host-visible portion of the verifier. Tailscale and UFW failures are
   expected at this point; account, SSH, update, service, and listener checks
   must otherwise be understood:

   ```sh
   cd /usr/local/lib/hetzner-hardening
   sudo ./90-verify.sh || true
   ```

2. Confirm Tailscale has not been installed or enrolled:

   ```sh
   ! command -v tailscale
   test ! -e /var/lib/tailscale/tailscaled.state
   ```

3. Shut down cleanly:

   ```sh
   sudo poweroff
   ```

4. In Hetzner Console, wait until the server is fully off.
5. Create a snapshot named like
   `agent-vps-reusable-pre-tailscale-YYYY-MM-DD`.
6. Enable deletion protection on the snapshot.
7. Record beside it: **Reusable baseline; contains no Tailscale node state and
   no agent/Git/service credentials.**
8. Start the VPS and re-test fresh `admin` and `coder` public-IP sessions through
   the still source-restricted Hetzner Cloud Firewall rule.

Gate 7:

- The protected snapshot predates Tailscale and all development credentials.
- The restarted server accepts fresh key-only `admin` and `coder` sessions.
- Root and password SSH remain disabled.
- Daily backups remain enabled.

Sources: [Hetzner backups and snapshots](https://docs.hetzner.com/cloud/servers/backups-snapshots/overview/),
[backup/snapshot behavior](https://docs.hetzner.com/cloud/servers/backups-snapshots/faq/).

## 8. Install, constrain, and prove ordinary SSH over Tailscale

### 8.1 Enroll the server

Installation is manual because tailnet authentication requires the human:

```sh
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
tailscale status
tailscale ip
tailscale netcheck
```

Follow the browser enrollment URL. Do not store a reusable Tailscale auth key in
the dotfiles, VPS filesystem, or shell history. This runbook uses ordinary
OpenSSH over Tailscale, not the separate Tailscale SSH server feature.

### 8.2 Restrict tailnet access to this server

In the Tailscale admin console, edit the tailnet policy before public SSH is
removed. Use a tag such as `tag:agent-vps` for this non-human server and a grant
that permits only the designated Mac's Tailscale IPv4 address to reach TCP 22.
Merge this into the existing policy; do not erase unrelated controls.

Example with placeholders:

```json
{
  "tagOwners": {
    "tag:agent-vps": ["autogroup:admin"]
  },
  "grants": [
    {
      "src": ["<MAC_TAILSCALE_IPV4>/32"],
      "dst": ["tag:agent-vps"],
      "ip": ["tcp:22"]
    }
  ]
}
```

Then apply `tag:agent-vps` to the VPS from the Machines page. Applying a tag
replaces the device's user identity with a server/tag identity; that is intended
for this VPS, not for the Mac. Review the entire policy for broad ACLs or grants
that also reach `tag:agent-vps`: permissions are additive, so an existing
allow-all rule would defeat the narrow grant.

Before saving, use the Tailscale policy editor's validation and preview. After
saving, prove that:

- the designated Mac can `tailscale ping <TAILSCALE_NAME>`;
- another tailnet device, if available, cannot reach TCP 22 on the VPS;
- the Mac cannot reach any new VPS port merely because it can reach TCP 22.

If the Mac is re-enrolled and receives a new Tailscale IP, update the grant from
the provider console/public-recovery path before expecting SSH to work.

### 8.3 Make and record the key-expiry decision

Tagging a server disables Tailscale key expiry by default. For this single-user,
Tailscale-only VPS, the recommended choice is to keep expiry disabled and rely
on the tightly scoped grant, strong tailnet-account MFA, device review, and
prompt node removal if the VPS is retired or compromised.

If you deliberately enable expiry instead:

- record the expiry date in your private operations notes;
- set a reminder well before it;
- keep Hetzner console/Rescue access ready;
- never run `tailscale up --force-reauth` over the only remote session without
  an alternate recovery path, because reauthentication can drop connectivity.

Record the chosen state and rationale. Do not leave it as an accidental default.

### 8.4 Configure and test the Mac aliases

Add permanent Mac aliases using the Tailscale MagicDNS name or IP and the same
1Password public-key matching used during bootstrap:

```sshconfig
Host hetzner-admin
  HostName <TAILSCALE_NAME>
  User admin
  IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
  IdentityFile ~/.ssh/hetzner-admin.pub
  IdentitiesOnly yes
  ForwardAgent no

Host hetzner-coder
  HostName <TAILSCALE_NAME>
  User coder
  IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
  IdentityFile ~/.ssh/hetzner-coder.pub
  IdentitiesOnly yes
  ForwardAgent no
```

Test in separate fresh terminals:

```sh
ssh hetzner-admin
ssh hetzner-coder
```

Gate 8:

- Both users work from the designated Mac over Tailscale.
- The session used for the next phase terminates on the server's Tailscale IP.
- `tailscale status` reports the node online with `tag:agent-vps`.
- The TCP 22 grant is narrow and no broader additive policy bypasses it.
- The key-expiry decision and recovery path are recorded.
- No inbound Tailscale UDP port was opened merely as an optimization.

Sources: [Tailscale Linux installation](https://tailscale.com/docs/install/linux),
[SSH over Tailscale](https://tailscale.com/docs/reference/ssh-over-tailscale),
[Tailscale grants](https://tailscale.com/docs/features/access-control/grants),
[device tags](https://tailscale.com/docs/features/tags),
[key expiry](https://tailscale.com/docs/features/access-control/key-expiry),
[firewall behavior](https://tailscale.com/docs/integrations/firewalls).

## 9. Replace UFW rules with Tailscale-only SSH

Run from the tested `hetzner-admin` Tailscale session. Keep another Tailscale
session and the Hetzner console available.

Dry run:

```sh
cd /usr/local/lib/hetzner-hardening
sudo ./30-lockdown-ufw-tailscale.sh \
  --confirmed-tailscale-ssh \
  --reset-ufw
```

Apply:

```sh
sudo ./30-lockdown-ufw-tailscale.sh \
  --confirmed-tailscale-ssh \
  --reset-ufw \
  --apply
```

The script backs up `/etc/ufw`, resets existing UFW rules, denies incoming and
routed traffic, allows outbound traffic, permits TCP 22 only on `tailscale0`,
and enables UFW. If working from the Hetzner browser console rather than SSH,
add `--running-from-hetzner-console`.

From fresh Mac terminals:

```sh
ssh hetzner-admin
ssh hetzner-coder
```

After both succeed, manually remove public TCP 22 from the Hetzner Cloud
Firewall. Do not replace it with `0.0.0.0/0` or `::/0`.

Then confirm:

```sh
ssh -o ConnectTimeout=5 admin@<PUBLIC_IPV4>
ssh hetzner-admin
```

Expected: public-IP SSH fails; ordinary SSH over Tailscale succeeds.

Gate 9:

- New SSH-over-Tailscale connections work for both users.
- New public-IP connections fail.
- UFW and Hetzner Cloud Firewall expose no public TCP service.
- The current known-good Tailscale session remains open.

Source: [Tailscale UFW lockdown](https://tailscale.com/docs/how-to/secure-ubuntu-server-with-ufw).

## 10. Run the final host verification

From `hetzner-admin`:

```sh
cd /usr/local/lib/hetzner-hardening
set -o pipefail
sudo ./90-verify.sh | tee ~/hetzner-hardening-verification.txt
```

The script exits nonzero for host-visible failures. Its provider/external-access
warnings are mandatory manual checks, not failures it can prove locally.

- Zero verifier failures.
- Every listening socket is expected.
- Hetzner Cloud Firewall has no public TCP 22 rule.
- Public-IP SSH fails from the Mac.
- SSH over Tailscale works for both users.
- The narrow tailnet grant allows TCP 22 only from the designated Mac.
- The Tailscale key-expiry choice and recovery path are recorded.
- Deletion protection and backups remain enabled.
- Both YubiKeys and recovery paths remain accounted for.

Gate 10: resolve every failure and consciously sign off every manual warning.

## 11. Optionally take a non-clonable disaster-recovery snapshot

The reusable snapshot from Gate 7 is the preferred source for creating another
server. You may also take a powered-off disaster-recovery snapshot now for fast
replacement of this exact server. Unlike the reusable baseline, it contains the
Tailscale machine/node state under `/var/lib/tailscale`.

If you create it:

1. Run `90-verify.sh` after any required reboot.
2. Shut down cleanly and wait for Hetzner to report the server fully off.
3. Create `agent-vps-dr-nonclonable-YYYY-MM-DD` and enable deletion protection.
4. Record: **Contains Tailscale identity. Never boot concurrently with the
   original. A clone must be reset and re-enrolled as a new Tailscale node.**
5. Restart and re-test both SSH-over-Tailscale users.

Restore rules:

- Replacing the original while it is permanently off/deleted may reuse this DR
  state, but check the Tailscale Machines page for a **Duplicate node key** badge.
- To run a restored image alongside the original, keep its network isolated or
  use Hetzner console access, completely uninstall Tailscale and delete its
  Linux state as directed by the current Tailscale uninstall documentation,
  reinstall, re-enroll, reapply `tag:agent-vps`, update the source/destination
  policy as necessary, and only then permit normal network use.
- Never casually delete `/var/lib/tailscale` over the only Tailscale SSH path;
  doing so removes the route you are using for recovery.

Sources: [duplicate node-key recovery](https://tailscale.com/docs/reference/troubleshooting/network-configuration/multiple-devices-same-100.x-ip-address),
[Tailscale uninstall/reset](https://tailscale.com/docs/features/client/uninstall).

## 12. Hardening complete; development setup may begin

Only now proceed to the development phases in
`_docs/hetzner-vps-agent-coding-plan.md`:

- install Codex only as `coder`;
- use workspace-write sandboxing and approvals;
- keep agent network access off by default;
- keep the Hetzner API token and personal 1Password vault off the VPS;
- use repository-scoped Git credentials;
- do not add `coder` to the rootful `docker` group;
- use rootless containers or a disposable VPS for untrusted code.

For web projects, complete [development Phase 5a](hetzner-vps-agent-coding-plan.md#phase-5a---give-the-agent-a-clickable-debuggable-web-app)
before calling the agent environment ready:

- Record compatible Node, Codex, Playwright CLI, and Chromium versions;
      `admin` installs reviewed OS dependencies and `coder` runs the tools.
- The dev server binds to loopback, with start/stop, readiness, log, and
      fixture-reset instructions; each worktree has its own port and session.
- The actual VPS agent can navigate, fill/click, view screenshots, inspect
      console/request errors, and read server logs.
- The agent diagnoses an intentional local error, fixes the app, reloads,
      and verifies the corrected UI with before/after evidence.
- Browser access is scoped and checked separately from command sandbox
      access. The public IPv4/IPv6 perimeter remains closed to dev/control ports.
- Browser profiles and artifacts stay private; the browser/dev server stop
      cleanly and fixtures can be reset. Optional Mac viewing uses an SSH tunnel.

`setup.sh` and `90-verify.sh` cover host hardening. These development checks
require a running app and the real agent/browser session; record that evidence
separately from the host verifier's result.

## Emergency rollback

### SSH policy caused a lockout

Use the Hetzner console or Rescue System, then:

```sh
rm -f /etc/ssh/sshd_config.d/00-agent-host-hardening.conf
sshd -t
systemctl reload ssh
```

If the script reported a backup under `/var/backups`, restore that file instead
of removing the drop-in.

### UFW caused a lockout

From the Hetzner console:

```sh
ufw disable
ls -1t /var/backups/ufw-before-agent-lockdown.*.tgz
tar -C /etc -xzf /var/backups/<SELECTED-UFW-BACKUP>.tgz
ufw enable
ufw status verbose
```

Then add temporary public TCP 22 in the Hetzner Cloud Firewall only from the
current trusted `/32` or `/128` while diagnosing.

### Authorized keys are wrong

Use the still-open root session, console, or Rescue System to compare public-key
fingerprints and repair the relevant user's `authorized_keys`. Never transfer a
private key to fix this.

### General rule

Recover through the provider console/Rescue path or restore the pre-credential
snapshot. Do not solve a lockout by enabling public root/password SSH.
