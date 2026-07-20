# Hetzner Ubuntu VPS Hardening Checklist

This is the ordered operator runbook for a fresh Hetzner Ubuntu VPS used for
interactive cloud agentic coding. It assumes Ubuntu 24.04 LTS or 26.04 LTS,
`admin` as the human sudo account, `coder` as the non-sudo development account,
ordinary OpenSSH over Tailscale, and a Mac using the 1Password SSH agent.

The scripts live in `_scripts/hetzner-vps/`. They are dry-run by default and do
not contact or modify the VPS until you copy and run them there.

## Run order at a glance

| Order | Where | Action | Stop/go proof |
| --- | --- | --- | --- |
| 1 | Mac | Prepare 1Password keys, both YubiKeys, and offline recovery | Only public keys enter the transfer bundle |
| 2 | Hetzner Console | Enable account/provider safeguards and source-restricted SSH | Console/Rescue and expected host identity are recorded |
| 3 | Mac to VPS | Make the first root connection and copy scripts/public keys | Host fingerprint matches |
| 4 | VPS | Run `00-audit.sh` | Every listener, user, key, and failed unit is explained |
| 5 | VPS | Dry-run/apply `10-bootstrap-users.sh` | Fresh `admin` and `coder` sessions work; only `admin` can sudo |
| 6 | VPS | Dry-run/apply `20-harden-ssh.sh` | Fresh user logins work; root/password login fails |
| 7 | VPS and Mac | Install/enroll Tailscale | Fresh `admin` and `coder` Tailscale sessions work |
| 8 | VPS and Hetzner | Dry-run/apply `30-lockdown-ufw-tailscale.sh`, then remove public SSH | Tailscale SSH works; public-IP SSH fails |
| 9 | VPS and Hetzner | Run `90-verify.sh` and sign off manual warnings | Zero verifier failures |
| 10 | Hetzner Console | Power off and take protected pre-agent/Git-credential snapshot | Restarted host reconnects and re-verifies |

## Safety rules

- Keep the original root SSH session open until the checklist explicitly says
  a reboot is safe.
- Use a second terminal for every login test. An existing connection does not
  prove a new connection will work.
- Keep the Hetzner browser console or Rescue System available throughout.
- Run each mutating script once without `--apply`, review its output, then run
  the same command with `--apply`.
- Do not install Docker, Codex, Git write credentials, `op`, or other agent
  tooling until the clean pre-credential snapshot is complete.
- Never copy a private SSH key to the VPS. Only copy public keys.
- Do not put the Hetzner API token on the VPS.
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
- proving fresh SSH connections from the Mac;
- proving the public IP is unreachable from outside Hetzner.

## Script map

| Script | Mutates host | Purpose |
| --- | --- | --- |
| `00-audit.sh` | No | Inventory OS, services, sockets, SSH, users, firewall, Tailscale, and updates |
| `10-bootstrap-users.sh` | With `--apply` | Patch Ubuntu, install baseline packages, create users, install public keys, enable update timers |
| `20-harden-ssh.sh` | With `--apply` | Install and validate the key-only SSH policy, then reload SSH |
| `30-lockdown-ufw-tailscale.sh` | With all confirmation flags and `--apply` | Back up and replace UFW rules with Tailscale-only SSH |
| `90-verify.sh` | No | Fail/pass report for host-visible hardening controls |

## 1. Prepare identity and recovery on the Mac

Manual, before connecting:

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

- [ ] Create `admin.keys` and `coder.keys`, one OpenSSH public key per line.
      `admin.keys` may also contain both separately generated YubiKey FIDO2
      public keys. Do not include private keys or non-resident handle files.
- [ ] Record every public-key fingerprint and its corresponding 1Password item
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
scp _scripts/hetzner-vps/*.sh \
  hetzner-bootstrap:/usr/local/lib/hetzner-hardening/
scp ~/Downloads/hetzner-vps-keys/admin.keys \
  ~/Downloads/hetzner-vps-keys/coder.keys \
  hetzner-bootstrap:/root/hetzner-hardening/keys/
ssh hetzner-bootstrap \
  'chmod 0755 /usr/local/lib/hetzner-hardening/*.sh; chmod 0600 /root/hetzner-hardening/keys/*'
```

Optional integrity comparison:

```sh
shasum -a 256 _scripts/hetzner-vps/*.sh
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

- [ ] `/etc/os-release`, kernel, disks, and mounts match the provisioned server.
- [ ] No unexpected failed service exists.
- [ ] Only expected listeners exist; on a fresh image this should principally
      be SSH and provider/system services.
- [ ] Current sshd effective settings and snippets are recorded.
- [ ] No unexpected user or authorized key exists.
- [ ] Cloud-init is complete.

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

- [ ] Key login as `admin` succeeds.
- [ ] Key login as `coder` succeeds.
- [ ] Root login fails.
- [ ] Password-only login fails:

  ```sh
  ssh -o PubkeyAuthentication=no \
    -o PreferredAuthentications=password \
    admin@<PUBLIC_IPV4>
  ```

- [ ] `ssh -G hetzner-bootstrap | grep -i forwardagent` reports `no`.

Gate 6: do not close the known-good session until every fresh-connection test
has the expected result.

Source: [Ubuntu OpenSSH hardening](https://documentation.ubuntu.com/server/how-to/security/openssh-server/).

## 7. Install and prove ordinary SSH over Tailscale

Installation is manual because tailnet authentication requires the human:

```sh
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
tailscale status
tailscale ip
tailscale netcheck
```

Follow the browser enrollment URL. Do not store a reusable Tailscale auth key in
the dotfiles or VPS shell history.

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

Gate 7:

- Both users work over Tailscale.
- The current session used for the next phase is itself connected to the
  server's Tailscale address.
- `tailscale status` reports the node online.
- No inbound Tailscale UDP port was opened merely as an optimization.

Sources: [Tailscale Linux installation](https://tailscale.com/docs/install/linux),
[SSH over Tailscale](https://tailscale.com/docs/reference/ssh-over-tailscale),
[firewall behavior](https://tailscale.com/kb/1181/firewalls).

## 8. Replace UFW rules with Tailscale-only SSH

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

Expected: public-IP SSH fails; Tailscale SSH succeeds.

Gate 8:

- New Tailscale connections work for both users.
- New public-IP connections fail.
- UFW and Hetzner Cloud Firewall expose no public TCP service.
- The current known-good Tailscale session remains open.

Source: [Tailscale UFW lockdown](https://tailscale.com/docs/how-to/secure-ubuntu-server-with-ufw).

## 9. Run the final host verification

From `hetzner-admin`:

```sh
cd /usr/local/lib/hetzner-hardening
set -o pipefail
sudo ./90-verify.sh | tee ~/hetzner-hardening-verification.txt
```

The script exits nonzero for host-visible failures. Its provider/external-access
warnings are mandatory manual checks, not failures it can prove locally.

- [ ] Zero verifier failures.
- [ ] Every listening socket is expected.
- [ ] Hetzner Cloud Firewall has no public TCP 22 rule.
- [ ] Public-IP SSH fails from the Mac.
- [ ] Tailscale SSH works for both users.
- [ ] Deletion protection and backups remain enabled.
- [ ] Both YubiKeys and recovery paths remain accounted for.

Gate 9: resolve every failure and consciously sign off every currently
applicable manual warning. The clean-snapshot warning remains pending until the
next step.

## 10. Take the clean pre-credential snapshot

Do this before installing/authenticating Codex, Git write access, 1Password CLI,
or application credentials. The snapshot necessarily contains the already
enrolled Tailscale node identity used to reach the hardened server.

1. Run the verifier once more after any required reboot.
2. Shut down cleanly:

   ```sh
   sudo poweroff
   ```

3. In Hetzner Console, wait until the server is fully off.
4. Create a snapshot named like `agent-vps-clean-hardened-YYYY-MM-DD`.
5. Enable deletion protection on the snapshot.
6. Start the VPS.
7. Re-test both Tailscale SSH users and run `90-verify.sh` again.

Gate 10:

- The protected snapshot predates all agent/Git/service authentication.
- Backups remain enabled.
- The restarted server passes verification and both users can reconnect.

Sources: [Hetzner backups and snapshots](https://docs.hetzner.com/cloud/servers/backups-snapshots/overview/),
[backup/snapshot behavior](https://docs.hetzner.com/cloud/servers/backups-snapshots/faq/).

## 11. Hardening complete; development setup may begin

Only now proceed to the development phases in
`_docs/hetzner-vps-agent-coding-plan.md`:

- install Codex only as `coder`;
- use workspace-write sandboxing and approvals;
- keep agent network access off by default;
- keep the Hetzner API token and personal 1Password vault off the VPS;
- use repository-scoped Git credentials;
- do not add `coder` to the rootful `docker` group;
- use rootless containers or a disposable VPS for untrusted code.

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
