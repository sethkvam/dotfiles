# 1Password, YubiKey, and a Hetzner development VPS

Research snapshot: 2026-07-15. Sources are first-party documentation from 1Password, Yubico, OpenSSH, and Hetzner.

## Recommended separation of responsibilities

Use three distinct mechanisms rather than treating them as interchangeable:

1. **Initial SSH access:** use the existing software SSH key through the 1Password SSH agent on the Mac. Only its public key belongs on the VPS.
2. **Human account protection:** register both YubiKeys as 1Password security keys. This protects 1Password sign-in/reauthorization; it does not make each use of the software SSH key hardware-backed.
3. **Optional stronger SSH access:** later enroll a separate FIDO2 SSH credential on each YubiKey and add both public keys to the VPS. This provides touch, and optionally PIN, per SSH authentication without exporting private-key material.

For secrets needed by unattended jobs on the VPS, use a dedicated, read-only service account with access to a purpose-built vault. Do not give a cloud coding agent access to the personal vault.

## Existing SSH key in 1Password

- The 1Password SSH agent signs locally; the private key never leaves the 1Password app and SSH clients cannot read it. Therefore, **do not export or copy the private key to Hetzner**. The server needs only the matching public key in the target user's `~/.ssh/authorized_keys`. [1Password SSH agent](https://www.1password.dev/ssh/agent), [OpenSSH `ssh-keygen`](https://man.openbsd.org/ssh-keygen), [Hetzner changing an SSH key](https://docs.hetzner.com/cloud/servers/how-to-rescue/change-ssh-key/)
- If the key was selected when the server was created, Hetzner injected its public key with cloud-init. Adding a key to Hetzner Console later does not modify an existing server; add it while logged in or through the rescue system. [Hetzner server FAQ](https://docs.hetzner.com/cloud/servers/faq/)
- On macOS, the 1Password socket is `~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock`. `IdentityAgent` in `~/.ssh/config` is more targeted than a global `SSH_AUTH_SOCK`; `IdentityAgent` takes precedence when both are present. [1Password client compatibility](https://www.1password.dev/ssh/agent/compatibility), [OpenSSH `ssh_config`](https://man.openbsd.org/ssh_config)
- To force a particular 1Password key for the host, download only its public key and use `IdentityFile` plus `IdentitiesOnly yes`. 1Password explicitly documents that the private key stays in 1Password:

  ```sshconfig
  Host hetzner-agent
    HostName 203.0.113.10
    User coder
    IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
    IdentityFile ~/.ssh/hetzner-agent.pub
    IdentitiesOnly yes
    ForwardAgent no
  ```

  [1Password advanced SSH-agent use](https://www.1password.dev/ssh/agent/advanced)
- `~/.config/1Password/ssh/agent.toml` controls which vaults/items the agent exposes and their offer order. It is local, is not synced by 1Password, and may be managed as a dotfile. Prefer a single `item` entry (and optionally vault/account) over exposing an entire vault. An empty file overrides the defaults and exposes no keys. [1Password agent config](https://www.1password.dev/ssh/agent/config)
- 1Password SSH Bookmarks can instead generate `~/.ssh/1Password/config` and per-host `.pub` files. The generated config contains unencrypted host URLs and public keys and is app-managed, so it is a poor Stow target; include it from the authored SSH config if using the beta feature. [1Password SSH Bookmarks](https://www.1password.dev/ssh/bookmarks)

## What belongs in dotfiles

Reasonable to track:

- authored `~/.ssh/config` host aliases and hardened client options, accepting that hostnames/IPs are disclosed;
- the narrow `agent.toml`, accepting that item/vault/account names or IDs are metadata;
- secret-reference templates such as `op://Cloud-Agent/GitHub/token`, accepting that vault/item/field names are metadata;
- shell functions that invoke `op run` or `op inject`.

Do not track:

- private SSH keys, service-account tokens, `OP_SESSION`, `OP_SERVICE_ACCOUNT_TOKEN`, rendered secret files, or `.env` files containing resolved values;
- YubiKey non-resident key-handle files (they do not contain the hardware private key, but are required together with that specific key and should be protected); or
- 1Password's generated SSH Bookmark directory as though it were authored configuration.

## 1Password CLI on the headless VPS

- 1Password recommends app-based CLI sign-in for stronger guarantees. Manual CLI sign-in stores an encrypted session on disk and a wrapper key in the current shell; any process under the same OS user may potentially access the account. For non-interactive remote shells, 1Password directs users to a service account or Connect server. [Manual CLI sign-in](https://www.1password.dev/cli/sign-in-manually)
- A service account authenticates through `OP_SERVICE_ACCOUNT_TOKEN`. Vault access and permissions are selected at creation and are immutable; the token is shown once and must be protected like a password. Service accounts cannot access built-in Personal, Private, Employee, or default Shared vaults. [Service-account setup](https://www.1password.dev/service-accounts/get-started), [service-account security](https://www.1password.dev/service-accounts/security)
- Create a dedicated vault such as `Cloud Agent - <project>` and a separate read-only service account for the VPS/project. Do not allow vault creation or writes unless the workload demonstrably requires them. Rotate/revoke the service account if the VPS or token is compromised.
- `op run` resolves `op://` references into a child process's environment for that process; `op inject` resolves a checked-in template into configuration. These reduce secrets at rest, but the target process can still read any secret it receives. An autonomous agent running as the same user should therefore be treated as able to exfiltrate all injected values. [Loading secrets into scripts](https://www.1password.dev/cli/secrets-scripts)
- Shell plugins are designed for interactive use with the 1Password desktop app and system/biometric authentication. They are useful on the Mac, but not the primary headless-VPS pattern. [1Password shell-plugin requirements](https://developer.1password.com/docs/cli/shell-plugins/mysql/)
- Do not store the service-account token only in the same vault that the token must unlock. Provision it through a separate bootstrap path, minimize its lifetime/access, and ensure it is unreadable by other OS users. A token stored persistently on the VPS is still a bearer credential; `op run` does not change that fact.

## YubiKeys as 1Password security keys

- 1Password supports FIDO U2F-compatible YubiKeys as a second factor. Register **both** physical keys before depending on them. A security key is required when reauthorizing an existing device or signing in on a new device, but it is not documented as a per-use approval mechanism for the 1Password SSH agent. [1Password security keys](https://support.1password.com/security-key/)
- Keep a separate authenticator app only if accepting it as a fallback: 1Password can use its six-digit code when a security key is unavailable. This fallback is less phishing-resistant but avoids a lockout. [1Password security keys](https://support.1password.com/security-key/)
- Security keys are **not account-recovery credentials**. An individual/family recovery code replaces the account password and Secret Key but leaves two-factor authentication enabled. Thus a recovery code alone does not solve loss of every registered security key/authenticator. Family/team administrator recovery resets two-factor authentication; individual/family users should also keep their Emergency Kit/recovery code and recovery plan outside the vault. [1Password recovery codes](https://support.1password.com/recovery-codes/), [family/team recovery](https://support.1password.com/recovery/), [family recovery plan](https://support.1password.com/family-recovery-plan/)
- Hetzner Accounts separately supports YubiKey OTP as a 2FA method. Hetzner supplies a recovery key that disables 2FA; losing it can require manual verification. This is separate from both VPS SSH and 1Password. [Hetzner two-factor authentication](https://docs.hetzner.com/general/security-and-identify/two-factor-authentication/)

## YubiKey-backed FIDO2 SSH

- OpenSSH 8.2+ supports `ecdsa-sk` and `ed25519-sk`; 8.3+ is needed to recover resident credentials with `ssh-keygen -K`, and 8.4+ for `verify-required`. The client build must include FIDO/libfido2 support. Apple's bundled OpenSSH does not, so use Homebrew OpenSSH on the Mac. The Ubuntu VPS only needs an OpenSSH server that accepts the corresponding public-key algorithm; the YubiKey remains attached to the client. [Yubico FIDO2 SSH guide](https://developers.yubico.com/SSH/Securing_SSH_with_FIDO2.html), [OpenSSH `ssh-keygen`](https://man.openbsd.org/ssh-keygen)
- A resident/discoverable credential stores the key handle on the YubiKey, can be recovered onto another client with `ssh-keygen -K`, requires a FIDO2 PIN, and is more portable. OpenSSH notes that storing both parts on the authenticator increases the risk from theft. A non-resident credential leaves its handle file on disk; loss of that file prevents use even with the YubiKey. [OpenSSH `ssh-keygen`](https://man.openbsd.org/ssh-keygen)
- A suitable enrollment command on a compatible YubiKey is:

  ```sh
  ssh-keygen -t ed25519-sk -O resident -O verify-required -C "hetzner-agent-primary"
  ```

  This requires touch and PIN for use. Check the actual YubiKey firmware/model first; older hardware may require `ecdsa-sk` or may not support resident/verified credentials. [Yubico FIDO2 SSH guide](https://developers.yubico.com/SSH/Securing_SSH_with_FIDO2.html)
- FIDO2 private keys cannot be exported or cloned. Generate a distinct credential on the backup YubiKey and add **both public keys** to the coding user's `authorized_keys`. Keep a record mapping fingerprints to devices and every service/server where each is enrolled; if one key is lost, remove that key's public key everywhere. [Yubico Git/FIDO2 lifecycle guidance](https://developers.yubico.com/SSH/Securing_git_with_SSH_and_FIDO2.html), [Yubico backup guidance](https://www.yubico.com/blog/backup-recovery-plan/)
- Do not remove the working 1Password key or root recovery route until both YubiKeys have been tested in separate new SSH sessions. Physical redundancy is not a substitute for Hetzner console/rescue recovery.

## SSH agent forwarding

- Default to `ForwardAgent no`. OpenSSH warns that a privileged attacker on the remote host can use a forwarded agent to authenticate elsewhere even though the private key itself cannot be extracted. [OpenSSH `ssh_config`](https://man.openbsd.org/ssh_config)
- 1Password adds that authorizing a forwarded request permits any process running as the same remote OS user to use the key for the authorization window. This is especially risky for agentic coding, where repository code and tools execute under that user. [1Password agent forwarding](https://www.1password.dev/ssh/agent/forwarding)
- Prefer HTTPS Git credentials injected with narrow scope, deploy keys, or a dedicated Git SSH identity on the VPS. If forwarding is unavoidable, enable it only on a specific host alias for a short task, expose only the necessary 1Password key, and disconnect when finished.

## Key caveats

- Putting an SSH key in 1Password and registering a YubiKey on the 1Password account are two independent controls; the latter does not turn the former into a hardware-backed, touch-per-use SSH key.
- `op run` prevents routine plaintext persistence, not disclosure to the command or coding agent receiving the secret.
- Two YubiKeys are two separately enrolled credentials, not clones. Register both with 1Password, and generate/enroll a separate FIDO2 SSH public key from each if using hardware-backed SSH.
- Do not use agent forwarding as the normal way for an untrusted cloud workspace to reach Git hosts.
