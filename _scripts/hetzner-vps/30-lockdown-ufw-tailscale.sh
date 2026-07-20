#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib.sh"

APPLY=0
CONFIRM_TAILSCALE=0
RESET_UFW=0
CONFIRM_CONSOLE=0

usage() {
  cat <<'EOF'
Usage:
  sudo ./30-lockdown-ufw-tailscale.sh \
    --confirmed-tailscale-ssh --reset-ufw [--running-from-hetzner-console] \
    [--apply]

This intentionally replaces existing UFW rules with:
  default deny incoming
  default allow outgoing
  default deny routed
  allow TCP 22 only on tailscale0

Run it from a tested SSH session whose server-side address is a Tailscale IP,
or from the Hetzner console. Existing UFW files are backed up first.
EOF
}

while [[ $# -gt 0 ]]; do
  case $1 in
    --confirmed-tailscale-ssh) CONFIRM_TAILSCALE=1; shift ;;
    --reset-ufw) RESET_UFW=1; shift ;;
    --running-from-hetzner-console) CONFIRM_CONSOLE=1; shift ;;
    --apply) APPLY=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_root
require_supported_ubuntu
require_command ip
require_command jq
require_command tailscale
require_command ufw

[[ ${CONFIRM_TAILSCALE} == "1" ]] || die "Refusing to continue without --confirmed-tailscale-ssh"
[[ ${RESET_UFW} == "1" ]] || die "Refusing to replace UFW rules without --reset-ufw"
systemctl is-active --quiet tailscaled || die "tailscaled is not active"
ip link show tailscale0 >/dev/null 2>&1 || die "tailscale0 does not exist"
[[ $(tailscale status --json | jq -r '.BackendState') == "Running" ]] || die "Tailscale backend is not Running"

mapfile -t tailscale_ips < <(tailscale ip)
[[ ${#tailscale_ips[@]} -gt 0 ]] || die "Tailscale has no assigned IP"

if [[ -n ${SSH_CONNECTION:-} ]]; then
  read -r _client_ip _client_port server_ip _server_port <<<"${SSH_CONNECTION}"
  over_tailscale=0
  for ip_addr in "${tailscale_ips[@]}"; do
    [[ ${server_ip} == "${ip_addr}" ]] && over_tailscale=1
  done
  [[ ${over_tailscale} == "1" ]] || die "Current SSH session terminates on ${server_ip}, not a Tailscale IP. Reconnect over Tailscale before applying."
else
  [[ ${CONFIRM_CONSOLE} == "1" ]] ||
    die "SSH_CONNECTION is unset. Re-run from Tailscale SSH, or use --running-from-hetzner-console only when actually using the Hetzner console."
  warn "SSH_CONNECTION is unset; explicit Hetzner-console confirmation supplied."
fi

section "Current UFW state"
ufw status verbose
ufw show added || true

section "Planned replacement"
info "Back up /etc/ufw under /var/backups"
info "Reset UFW, deny inbound/routed traffic, allow outbound traffic"
info "Allow TCP 22 only on tailscale0"
info "Enable low-level UFW logging and UFW"

require_apply "${APPLY}"

backup=/var/backups/ufw-before-agent-lockdown.$(date -u +%Y%m%dT%H%M%SZ).tgz
was_active=0
ufw status | grep -q 'Status: active' && was_active=1
tar -C /etc -czf "${backup}" ufw
chmod 0600 "${backup}"
info "Backed up UFW configuration to ${backup}"

rollback_needed=1
rollback_ufw() {
  local rc=$?
  [[ ${rollback_needed} == "1" ]] || return "${rc}"
  warn "UFW application failed; restoring ${backup}"
  ufw --force disable || true
  tar -C /etc -xzf "${backup}" || true
  if [[ ${was_active} == "1" ]]; then
    ufw --force enable || true
  else
    ufw --force disable || true
  fi
  exit "${rc}"
}
trap rollback_ufw ERR

ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw default deny routed
ufw allow in on tailscale0 to any port 22 proto tcp comment 'SSH over Tailscale only'
ufw logging low
ufw --force enable

section "Applied UFW state"
ufw status verbose
ufw show added

if ! ufw status | grep -q 'Status: active'; then
  warn "UFW did not become active"
  false
fi
if ! ufw show added | grep -Fq 'ufw allow in on tailscale0 to any port 22 proto tcp'; then
  warn "Expected Tailscale SSH rule is missing"
  false
fi

rollback_needed=0
trap - ERR

warn "Keep this session open. Test fresh admin and coder SSH sessions over Tailscale."
warn "After those pass, remove public TCP 22 from the Hetzner Cloud Firewall manually."
