# Hetzner Ubuntu VPS Hardening Checklist

Project progress is tracked in the [Local Markdown issue](../.scratch/hetzner-vps/issues/03-provision-and-validate-vps.md).
The procedures below are reusable reference instructions.

This is the ordered operator runbook for a fresh Hetzner Ubuntu VPS used for
cloud agentic coding and for always-on services and scheduled agents that run
while the Mac is off. It assumes Ubuntu 24.04 LTS or 26.04 LTS,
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
| 8 | VPS, Mac, phone, and Tailscale | Install/enroll Tailscale; restrict TCP 22; decide key expiry; add the phone | Only the designated Mac and phone can reach the VPS on TCP 22 |
| 9 | VPS and Hetzner | Dry-run/apply `30-lockdown-ufw-tailscale.sh`, then remove public SSH | SSH over Tailscale works; public-IP SSH fails |
| 10 | VPS and Hetzner | Run `90-verify.sh` and sign off manual warnings | Zero verifier failures |
| 11 | VPS and healthchecks.io | Add swap, a reboot window, lingering `coder` services, and a heartbeat | A forced failure reaches the phone; a `coder` timer runs after a reboot without a login |
| 12 | Hetzner Console | Optionally take a non-clonable disaster-recovery snapshot | Restore restrictions are recorded with the snapshot |
| 13 | VPS | Set up isolated development, always-on services, and headless browser feedback | No personal/control-plane credentials; development Phases 5a and 10 pass |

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
- proving fresh SSH connections from the Mac and phone;
- proving the public IP is unreachable from outside Hetzner;
- the always-on baseline in section 11, which is manual on both the one-stop
  and script-by-script paths.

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
scp -r _scripts/hetzner-vps hetzner-root:/root/
ssh -t hetzner-root 'cd /root/hetzner-vps && ./setup.sh'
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
distinct public keys, copy them to the VPS before the first invocation:

```sh
ssh hetzner-root 'install -d -m 0700 /root/hetzner-vps-keys'
scp ~/.ssh/hetzner-admin.pub hetzner-root:/root/hetzner-vps-keys/admin.keys
scp ~/.ssh/hetzner-coder.pub hetzner-root:/root/hetzner-vps-keys/coder.keys
```

Then provide them on that first invocation:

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
- Generate separate 1Password SSH keys for `admin` and `coder` in the
      Personal or Private vault, which the agent uses by default: **New Item ›
      SSH Key › Add Private Key › Generate a New Key**, Ed25519. Name them
      `Hetzner admin` and `Hetzner coder`. The original provisioned/root key
      is transitional.
- Save only the public halves. Copy each item's public key field, then run
  the matching pair of commands. The `grep` writes only lines shaped like a
  public key, so a mis-copied private key never reaches disk:

  ```sh
  pbpaste | grep -E '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp[0-9]+) ' > ~/.ssh/hetzner-admin.pub
  ssh-keygen -lf ~/.ssh/hetzner-admin.pub
  ```

  ```sh
  pbpaste | grep -E '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp[0-9]+) ' > ~/.ssh/hetzner-coder.pub
  ssh-keygen -lf ~/.ssh/hetzner-coder.pub
  ```

- These files become the VPS `authorized_keys` input. To let YubiKey FIDO2
      keys log in as `admin` too, also copy their public keys into the VPS
      `admin.keys` in section 3. Do not include private keys or non-resident
      handle files.
- Record every public-key fingerprint and its corresponding 1Password item
      or physical YubiKey.

`~/.ssh/config` is a symlink into this public repository, so host addresses
live in the untracked `~/.ssh/config.d/hetzner` instead. The tracked config's
first directive, `Include config.d/*`, loads it. This block rewrites the whole
file, so re-running it never duplicates entries. `hetzner-root` has no key
settings, so it behaves like the plain `ssh root@<PUBLIC_IPV4>` that the
provisioned key already allows:

```sh
grep -Eq '^Include +(~/\.ssh/)?config\.d/\*' ~/.ssh/config \
  || echo "STOP: ~/.ssh/config has no 'Include config.d/*' line"
mkdir -p -m 0700 ~/.ssh/config.d
cat > ~/.ssh/config.d/hetzner <<'EOF'
Host hetzner-root
  HostName <PUBLIC_IPV4>
  User root
  ForwardAgent no

Host hetzner-admin
  HostName <PUBLIC_IPV4>
  User admin
  IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
  IdentityFile ~/.ssh/hetzner-admin.pub
  IdentitiesOnly yes
  ForwardAgent no

Host hetzner-coder
  HostName <PUBLIC_IPV4>
  User coder
  IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
  IdentityFile ~/.ssh/hetzner-coder.pub
  IdentitiesOnly yes
  ForwardAgent no
EOF
chmod 0600 ~/.ssh/config.d/hetzner
ssh -G hetzner-admin | grep -E '^(hostname|user|identityfile|identitiesonly|forwardagent) '
```

Section 8.4 rewrites the same file to point `hetzner-admin` and
`hetzner-coder` at Tailscale.

Gate 1:

- Both YubiKeys and offline recovery are accounted for.
- The public-key fingerprints are known.
- No private key was exported from 1Password, and no Hetzner API token is in
  the dotfiles repo.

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
      trusted IPv4 `/32` and, only if used, trusted IPv6 `/128`. If your
      public address changes too often for that, use `0.0.0.0/0` as a
      temporary bootstrap exception: confirm key-only SSH in section 4, and
      finish through section 9, which deletes the rule, in one sitting. Use
      `::/0` instead only if your network has no IPv4 internet
      (`curl -4 -sS --max-time 10 https://api.ipify.org` fails).
- Add no other inbound rule. Leaving the outbound-rule list empty allows
      outbound traffic under Hetzner's documented firewall semantics.
- Open the browser console and locate the Rescue controls. Console login
      needs a password. A key-only root account has none, so the console
      becomes usable once `admin` has a password in section 5. Until then,
      Rescue is the recovery path.
- If console login is already possible, record the server host-key
      fingerprint:

  ```sh
  ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
  ```

Otherwise, use trust-on-first-use. After the first connection, record what the
Mac accepted with `ssh-keygen -lF <PUBLIC_IPV4>`, and confirm it through the
console in section 5.

Gate 2:

- Deletion protection and backups are enabled.
- Public SSH is the single TCP 22 rule, from a `/32` or temporarily from
  `0.0.0.0/0`.
- Console/Rescue access is understood.
- The expected host fingerprint is recorded or explicitly marked TOFU-pending.

Sources: [Hetzner firewall creation](https://docs.hetzner.com/cloud/firewalls/getting-started/creating-a-firewall/),
[firewall behavior](https://docs.hetzner.com/cloud/firewalls/faq/),
[VNC console](https://docs.hetzner.com/cloud/servers/getting-started/vnc-console/),
[Rescue key replacement](https://docs.hetzner.com/cloud/servers/how-to-rescue/change-ssh-key/).

## 3. Make the first connection and transfer the runbook

Open the first root session from the Mac and keep it open:

```sh
ssh hetzner-root
```

From a second Mac terminal, copy the scripts and public keys:

```sh
cd ~/.dotfiles/_scripts/hetzner-vps
ssh hetzner-root 'install -d -m 0755 /usr/local/lib/hetzner-hardening && install -d -m 0700 /root/hetzner-hardening/keys'
scp lib.sh 00-audit.sh 10-bootstrap-users.sh 20-harden-ssh.sh \
  30-lockdown-ufw-tailscale.sh 90-verify.sh hetzner-root:/usr/local/lib/hetzner-hardening/
scp ~/.ssh/hetzner-admin.pub hetzner-root:/root/hetzner-hardening/keys/admin.keys
scp ~/.ssh/hetzner-coder.pub hetzner-root:/root/hetzner-hardening/keys/coder.keys
ssh hetzner-root 'chmod 0755 /usr/local/lib/hetzner-hardening/*.sh && chmod 0600 /root/hetzner-hardening/keys/*'
```

Prove the copies are exact. Expect `OK: VPS scripts match your Mac`, followed
by key fingerprints in matching pairs:

```sh
cd ~/.dotfiles/_scripts/hetzner-vps
diff <(shasum -a 256 lib.sh 00-audit.sh 10-bootstrap-users.sh 20-harden-ssh.sh 30-lockdown-ufw-tailscale.sh 90-verify.sh) \
  <(ssh hetzner-root 'cd /usr/local/lib/hetzner-hardening && sha256sum lib.sh 00-audit.sh 10-bootstrap-users.sh 20-harden-ssh.sh 30-lockdown-ufw-tailscale.sh 90-verify.sh') \
  && echo "OK: VPS scripts match your Mac"
ssh-keygen -lf ~/.ssh/hetzner-admin.pub
ssh hetzner-root 'ssh-keygen -lf /root/hetzner-hardening/keys/admin.keys'
ssh-keygen -lf ~/.ssh/hetzner-coder.pub
ssh hetzner-root 'ssh-keygen -lf /root/hetzner-hardening/keys/coder.keys'
```

Gate 3:

- Script hashes match, and key fingerprints match in pairs.
- Only shell scripts and public-key files were copied.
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
- `sshd -T | grep -Ei '^(passwordauthentication|kbdinteractiveauthentication) '`
      reports `no` for both. If either is `yes` while the firewall allows
      `0.0.0.0/0`, narrow the rule to your current `/32` until section 6.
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

From new Mac terminals, test while root remains connected:

```sh
ssh -t hetzner-admin 'id; sudo -v && echo "OK: admin can sudo"'
```

```sh
ssh hetzner-coder 'id; sudo -n true; echo "sudo exit code: $?"'
```

Expected: `admin` can sudo after human authentication. `coder` is not in the
sudoers file, so the last line is `sudo exit code: 1`.

Then log in to the Hetzner console as `admin` and run
`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. The fingerprint must match
the one recorded in section 2. This confirms both the host key and the console
recovery path.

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

From a fresh Mac terminal, prove that key logins work, root is refused, the
server offers only `publickey`, and the client does not forward the agent:

```sh
ssh -o BatchMode=yes hetzner-admin 'echo "OK: admin key login"'
ssh -o BatchMode=yes hetzner-coder 'echo "OK: coder key login"'
ssh -o BatchMode=yes -o ConnectTimeout=5 hetzner-root true 2>/dev/null \
  && echo "STOP: root can still log in" || echo "OK: root login refused"
ssh -o PreferredAuthentications=none -o BatchMode=yes -o ConnectTimeout=5 \
  admin@<PUBLIC_IPV4> 2>&1 | grep -o 'Permission denied.*'
ssh -G hetzner-admin | grep -i '^forwardagent'
```

Expected: three `OK` lines, exactly `Permission denied (publickey).`, and
`forwardagent no`. If the permission list also names `password` or
`keyboard-interactive`, stop.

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

Rewrite `~/.ssh/config.d/hetzner` so the aliases use the Tailscale MagicDNS
name. `hetzner-root` is dropped because root login stopped working in section
6. While public SSH is still allowed, `ssh -o HostName=<PUBLIC_IPV4>
hetzner-admin` reaches the public IP.

```sh
cat > ~/.ssh/config.d/hetzner <<'EOF'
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
EOF
ssh -G hetzner-admin | grep -E '^(hostname|user|identityfile|identitiesonly|forwardagent) '
```

Test from a fresh terminal. The first connection asks you to trust the new
host name. Accept it only if the ED25519 fingerprint matches section 2. Each
`OK` line should end with the VPS's `100.x.y.z 22` address:

```sh
tailscale ping --c 3 <TAILSCALE_NAME>
ssh hetzner-admin 'echo "OK: admin via $SSH_CONNECTION"'
ssh hetzner-coder 'echo "OK: coder via $SSH_CONNECTION"'
```

### 8.5 Add your phone as a second access device

The server is meant to keep working while the Mac is off, so the phone needs
its own way in. It gets its own key, held in Termius on the phone, and its own
entry in the grant.

1. In Termius on the phone, generate an Ed25519 key and copy its public key.
   With Universal Clipboard (same Apple ID, Handoff on), it is now on the Mac's
   clipboard. Save and fingerprint it:

   ```sh
   pbpaste | grep -E '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp[0-9]+) ' > ~/.ssh/hetzner-phone.pub
   ssh-keygen -lf ~/.ssh/hetzner-phone.pub
   ```

2. Add it to both users. The `grep` guard makes re-running harmless:

   ```sh
   k=$(cat ~/.ssh/hetzner-phone.pub)
   for u in admin coder; do
     ssh -o BatchMode=yes "hetzner-$u" "grep -qxF '$k' ~/.ssh/authorized_keys || echo '$k' >> ~/.ssh/authorized_keys; ssh-keygen -lf ~/.ssh/authorized_keys"
   done
   ```

3. Find the phone's Tailscale address with `tailscale status` on the Mac, and
   replace the grant from 8.2 with one that lists both devices:

   ```json
   {
     "src": ["<MAC_TAILSCALE_IPV4>/32", "<PHONE_TAILSCALE_IPV4>/32"],
     "dst": ["tag:agent-vps"],
     "ip": ["tcp:22"]
   }
   ```

4. In Termius, add a host with address `<TAILSCALE_NAME>`, port 22, and the new
   key. Use username `coder` day to day and `admin` when you need sudo. Connect
   as each user once from the phone.

Rerunning `10-bootstrap-users.sh` later would see the extra key and stop until
you add `--replace-authorized-keys`; that is expected.

Gate 8:

- Both users work from the designated Mac and the phone over Tailscale.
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

The script reads `SSH_CONNECTION` to prove the session arrived over Tailscale.
Plain `sudo` drops that variable, so pass it through explicitly.

Dry run:

```sh
cd /usr/local/lib/hetzner-hardening
sudo --preserve-env=SSH_CONNECTION ./30-lockdown-ufw-tailscale.sh \
  --confirmed-tailscale-ssh \
  --reset-ufw
```

Apply:

```sh
sudo --preserve-env=SSH_CONNECTION ./30-lockdown-ufw-tailscale.sh \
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
ssh -o BatchMode=yes hetzner-admin 'echo "OK: admin via $SSH_CONNECTION"'
ssh -o BatchMode=yes hetzner-coder 'echo "OK: coder via $SSH_CONNECTION"'
```

After both succeed, manually remove public TCP 22 from the Hetzner Cloud
Firewall. Do not replace it with `0.0.0.0/0` or `::/0`.

Then confirm:

```sh
ssh -o BatchMode=yes -o ConnectTimeout=5 admin@<PUBLIC_IPV4> true 2>&1 | grep -q 'timed out' \
  && echo "OK: public SSH times out" || echo "STOP: public SSH did not time out"
ssh -o BatchMode=yes hetzner-admin 'echo "OK: Tailscale SSH still works"'
```

Expected: both `OK` lines.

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
sudo ./90-verify.sh 2>&1 | tee ~/hetzner-hardening-verification.txt
```

The script exits nonzero for host-visible failures. Its provider/external-access
warnings are mandatory manual checks, not failures it can prove locally.

UFW may show `disabled (routed)` when kernel IP forwarding is off. The verifier
accepts either `deny (routed)` or `disabled (routed)` with deny incoming and allow
outgoing, and also requires the saved `DEFAULT_FORWARD_POLICY="DROP"` in
`/etc/default/ufw`. This checks that the routing default remains deny if
forwarding is enabled later. A defaults failure prints both the observed UFW
status and the saved forwarding policy.

- Zero verifier failures.
- Every listening socket is expected.
- Hetzner Cloud Firewall has no public TCP 22 rule.
- Public-IP SSH fails from the Mac.
- SSH over Tailscale works for both users.
- The narrow tailnet grant allows TCP 22 only from the designated Mac and phone.
- The Tailscale key-expiry choice and recovery path are recorded.
- Deletion protection and backups remain enabled.
- Both YubiKeys and recovery paths remain accounted for.

Gate 10: resolve every failure and consciously sign off every manual warning.

## 11. Add the always-on baseline

This section prepares the host to keep working, and to report problems, while
nobody is logged in and the Mac is off. Run each block from a `hetzner-admin`
session. Development Phase 10 builds services and scheduled agents on top of
it.

Add 4 GiB of swap so a memory spike from an agent, build, or browser slows the
host instead of triggering the out-of-memory killer. Every step checks first,
so re-running is harmless. Expect `Swap:` to show `4.0Gi`:

```sh
if ! sudo swapon --show=NAME --noheadings | grep -qx /swapfile; then
  test -e /swapfile || { sudo fallocate -l 4G /swapfile && sudo chmod 0600 /swapfile && sudo mkswap /swapfile; }
  sudo swapon /swapfile
fi
grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
free -h
```

Reboot for security updates in a fixed nightly window. Section 5 disabled
automatic reboots, which suits a host that someone is working on. An unattended
host should instead apply kernel fixes on its own. The host clock is UTC, so
`11:00` is 04:00 PDT or 03:00 PST. Expect `"true"` and `"11:00"`:

```sh
sudo tee /etc/apt/apt.conf.d/60agent-always-on-reboot >/dev/null <<'EOF'
// Reboot for security updates at 11:00 UTC (04:00 PDT / 03:00 PST).
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "11:00";
EOF
apt-config dump | grep -E 'Automatic-Reboot(-Time)? '
```

Let `coder`'s systemd user services start at boot and keep running without a
login. Expect `Linger=yes`:

```sh
sudo loginctl enable-linger coder
loginctl show-user coder --property=Linger
```

Set up a heartbeat so a dead server, a full disk, or a failed system service
reaches your phone:

1. Create a free [healthchecks.io](https://healthchecks.io/) account. Add an
   integration that reaches your phone: email works, and ntfy, Pushover, or
   Telegram give push notifications.
2. Add a check named `agent-vps heartbeat` with a 5-minute period and a
   10-minute grace time. Copy its ping URL.
3. Store the URL on the VPS. Paste the URL at the prompt; the block saves it
   only if it looks like a `hc-ping.com` URL:

   ```sh
   sudo install -d -m 0700 /etc/agent-vps
   read -rp "Heartbeat ping URL: " url
   [[ $url =~ ^https://hc-ping\.com/[A-Za-z0-9/_-]+$ ]] \
     && printf '%s\n' "$url" | sudo tee /etc/agent-vps/heartbeat-url >/dev/null \
     && sudo chmod 0600 /etc/agent-vps/heartbeat-url && echo "OK: saved" \
     || echo "STOP: that is not a hc-ping.com URL"
   unset url
   ```

4. Install the heartbeat script. It pings `/fail`, with the reason, when any
   disk is at least 85% full or a system unit has failed:

   ```sh
   sudo tee /usr/local/sbin/agent-vps-heartbeat >/dev/null <<'EOF'
   #!/usr/bin/env bash
   # Report host health to healthchecks.io: a full disk or failed unit pings /fail.
   set -uo pipefail
   url=$(cat /etc/agent-vps/heartbeat-url)
   problems=$(
     df --output=pcent,target -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs |
       awk 'NR > 1 && $1 + 0 >= 85 { print "disk " $2 " is " $1 " full" }'
     systemctl --failed --no-legend --plain | awk '{ print "failed unit: " $1 }'
   )
   if [[ -n $problems ]]; then
     curl -fsS -m 10 --retry 5 -o /dev/null --data-raw "$problems" "$url/fail"
   else
     curl -fsS -m 10 --retry 5 -o /dev/null "$url"
   fi
   EOF
   sudo chmod 0755 /usr/local/sbin/agent-vps-heartbeat
   ```

5. Run it every five minutes. Expect `OK: heartbeat sent`, and the check turns
   green on healthchecks.io:

   ```sh
   sudo tee /etc/systemd/system/agent-vps-heartbeat.service >/dev/null <<'EOF'
   [Unit]
   Description=Report host health to healthchecks.io
   Wants=network-online.target
   After=network-online.target

   [Service]
   Type=oneshot
   ExecStart=/usr/local/sbin/agent-vps-heartbeat
   EOF
   sudo tee /etc/systemd/system/agent-vps-heartbeat.timer >/dev/null <<'EOF'
   [Unit]
   Description=Report host health every 5 minutes

   [Timer]
   OnBootSec=2min
   OnUnitActiveSec=5min

   [Install]
   WantedBy=timers.target
   EOF
   sudo systemctl daemon-reload
   sudo systemctl enable --now agent-vps-heartbeat.timer
   sudo systemctl start agent-vps-heartbeat.service && echo "OK: heartbeat sent"
   ```

6. Prove an alert reaches the phone. Expect a notification within a minute,
   then a recovery notice after the next heartbeat:

   ```sh
   curl -fsS -m 10 -o /dev/null --data-raw "test alert from $(hostname)" \
     "$(sudo cat /etc/agent-vps/heartbeat-url)/fail" && echo "OK: test failure sent"
   ```

Prove a `coder` job keeps running across a reboot without a login. From a
`hetzner-coder` session, install this template timer. Expect
`example-job.timer` in the list:

```sh
mkdir -p ~/.config/systemd/user
cat > ~/.config/systemd/user/example-job.service <<'EOF'
[Unit]
Description=Example scheduled job (template; replace with real work)

[Service]
Type=oneshot
TimeoutStartSec=5min
ExecStart=/bin/sh -c 'date -Is >> %h/example-job.log'
EOF
cat > ~/.config/systemd/user/example-job.timer <<'EOF'
[Unit]
Description=Run the example job every 15 minutes

[Timer]
OnCalendar=*:0/15
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now example-job.timer
systemctl --user list-timers --no-pager
```

Reboot from the Mac with `ssh -t hetzner-admin 'sudo reboot'`. Wait until the
next quarter hour has passed, without logging in as `coder`. Then run the
command below. Expect the last log line to be later than the boot time that
`uptime -s` prints:

```sh
ssh -t hetzner-admin 'uptime -s; sudo tail -n 3 /home/coder/example-job.log; sudo systemctl --user -M coder@ list-timers --no-pager'
```

Disable the template with `systemctl --user disable --now example-job.timer`
once a real job replaces it.

Gate 11:

- Swap is active and listed in `/etc/fstab`.
- `apt-config dump` shows the automatic reboot enabled at `11:00`.
- `coder` has `Linger=yes`.
- The heartbeat check is green, and a forced failure reached the phone.
- After the reboot, the example job ran without a `coder` login, and SSH over
  Tailscale came back on its own.

Sources: [Ubuntu automatic updates](https://ubuntu.com/server/docs/how-to/software/automatic-updates/),
[healthchecks.io HTTP API](https://healthchecks.io/docs/http_api/).

## 12. Optionally take a non-clonable disaster-recovery snapshot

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

## 13. Hardening complete; development setup may begin

Only now proceed to the development phases in
`_docs/hetzner-vps-agent-coding-plan.md`. For always-on services and scheduled
agents, follow [development Phase 10](hetzner-vps-agent-coding-plan.md#phase-10---run-always-on-services-and-scheduled-agents):
systemd units, healthchecks.io checks per job, VPS-only secrets, and private
serving.

For T3 with Claude and Codex, follow
[the independent T3 environment setup](hetzner-vps-agent-coding-plan.md#use-the-vps-as-an-independent-t3-environment).
Its `coder` user service and T3 Connect route keep the environment available
from the phone while the Mac is asleep. Install and sign in to each provider
on the VPS, then select the VPS under T3's provider settings.

For all development work:

- install T3, Codex, and Claude Code only as `coder`;
- use workspace-write sandboxing and approvals;
- keep agent network access off by default;
- keep the Hetzner API token and personal 1Password vault off the VPS;
- use repository-scoped Git credentials;
- do not add `coder` to the rootful `docker` group;
- use rootless containers or a disposable VPS for untrusted code.

For web projects, complete [development Phase 5a](hetzner-vps-agent-coding-plan.md#phase-5a---give-the-agent-a-clickable-debuggable-web-app)
before calling the agent environment ready:

- Record T3, provider, and browser versions for the T3 route, or compatible
      Node, Codex, Playwright CLI, and Chromium versions for the standalone route;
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
