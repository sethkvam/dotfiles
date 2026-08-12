#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib.sh"

require_supported_ubuntu

section "Host identity"
hostnamectl || true
uname -a
printf 'Current user: '
id

section "Cloud-init"
if command -v cloud-init >/dev/null 2>&1; then
  cloud-init status --long || true
else
  info "cloud-init is not installed"
fi

section "Storage"
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
df -hT

section "Failed services"
systemctl --failed --no-pager || true

section "Listening sockets"
if [[ ${EUID} -eq 0 ]]; then
  ss -lntup
else
  ss -lntu
  warn "Run as root to include process information."
fi

section "OpenSSH configuration"
if command -v sshd >/dev/null 2>&1; then
  if [[ ${EUID} -eq 0 ]]; then
    sshd -t
    sshd -T | awk '
      $1 == "port" ||
      $1 == "pubkeyauthentication" ||
      $1 == "passwordauthentication" ||
      $1 == "kbdinteractiveauthentication" ||
      $1 == "permitrootlogin" ||
      $1 == "allowusers" ||
      $1 == "allowagentforwarding" ||
      $1 == "allowtcpforwarding" ||
      $1 == "gatewayports" ||
      $1 == "x11forwarding" ||
      $1 == "permittunnel" ||
      $1 == "permituserenvironment" { print }
    '
    find /etc/ssh/sshd_config.d -maxdepth 1 -type f -print 2>/dev/null | sort
  else
    warn "Run as root to validate and print effective sshd settings."
  fi
else
  warn "sshd is not installed"
fi

section "Accounts"
for user in root admin coder; do
  if getent passwd "${user}" >/dev/null; then
    getent passwd "${user}"
    printf 'Groups for %s: %s\n' "${user}" "$(group_names "${user}")"
    home=$(user_home "${user}")
    if [[ -f ${home}/.ssh/authorized_keys ]]; then
      stat -c '%A %U:%G %n' "${home}" "${home}/.ssh" "${home}/.ssh/authorized_keys"
      ssh-keygen -lf "${home}/.ssh/authorized_keys" || true
    fi
  else
    info "User does not exist yet: ${user}"
  fi
done

section "Host firewall"
if command -v ufw >/dev/null 2>&1; then
  if [[ ${EUID} -eq 0 ]]; then
    ufw status verbose
    ufw show added || true
  else
    warn "Run as root to inspect UFW."
  fi
else
  info "UFW is not installed"
fi

section "Tailscale"
if command -v tailscale >/dev/null 2>&1; then
  tailscale status || true
  tailscale ip || true
  tailscale netcheck || true
else
  info "Tailscale is not installed"
fi

section "Security updates"
systemctl status apt-daily.timer apt-daily-upgrade.timer --no-pager || true
apt-config dump | grep -iE 'APT::Periodic|Unattended-Upgrade::Automatic-Reboot' || true
if [[ -e /var/run/reboot-required ]]; then
  warn "A reboot is required."
  [[ ! -r /var/run/reboot-required.pkgs ]] || cat /var/run/reboot-required.pkgs
else
  info "No reboot-required marker is present."
fi

section "Audit limitation"
info "This host audit cannot see Hetzner Cloud Firewall, deletion protection, backups, snapshots, Tailscale grants/key-expiry policy, 1Password, or YubiKey enrollment. Check those manually."
