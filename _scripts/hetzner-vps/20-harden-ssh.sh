#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib.sh"

ADMIN_USER="admin"
CODER_USER="coder"
APPLY=0
CONFIRM_LOGINS=0
TARGET=/etc/ssh/sshd_config.d/00-agent-host-hardening.conf

usage() {
  cat <<'EOF'
Usage:
  sudo ./20-harden-ssh.sh [--admin-user admin] [--coder-user coder] \
    --confirmed-fresh-logins [--apply]

Without --apply, prints the proposed sshd drop-in. The confirmation flag means
both replacement users were tested from separate, fresh SSH sessions.
EOF
}

while [[ $# -gt 0 ]]; do
  case $1 in
    --admin-user) ADMIN_USER=${2:?}; shift 2 ;;
    --coder-user) CODER_USER=${2:?}; shift 2 ;;
    --confirmed-fresh-logins) CONFIRM_LOGINS=1; shift ;;
    --apply) APPLY=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_root
require_supported_ubuntu
require_command sshd
[[ ${ADMIN_USER} != "${CODER_USER}" ]] || die "Admin and coder users must differ"
[[ ${ADMIN_USER} =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid admin username"
[[ ${CODER_USER} =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid coder username"

for user in "${ADMIN_USER}" "${CODER_USER}"; do
  getent passwd "${user}" >/dev/null || die "User does not exist: ${user}"
  home=$(user_home "${user}")
  [[ -s ${home}/.ssh/authorized_keys ]] || die "Missing or empty authorized_keys for ${user}"
  ! grep -q "PRIVATE KEY" "${home}/.ssh/authorized_keys" || die "Private-key material found in ${user}'s authorized_keys"
done
user_in_group "${ADMIN_USER}" sudo || die "${ADMIN_USER} is not in sudo"
! user_in_group "${CODER_USER}" sudo || die "${CODER_USER} must not be in sudo"
! user_in_group "${CODER_USER}" docker || die "${CODER_USER} must not be in docker"
sshd -t

candidate=$(mktemp)
trap 'rm -f "${candidate}"' EXIT
cat >"${candidate}" <<EOF
# Managed by the Hetzner VPS hardening runbook.
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
AllowUsers ${ADMIN_USER} ${CODER_USER}
X11Forwarding no
AllowAgentForwarding no
AllowTcpForwarding yes
GatewayPorts no
PermitTunnel no
PermitUserEnvironment no
EOF
chmod 0600 "${candidate}"

section "Proposed ${TARGET}"
cat "${candidate}"

[[ ${CONFIRM_LOGINS} == "1" ]] || die "Refusing to continue without --confirmed-fresh-logins"
require_apply "${APPLY}"

backup=
had_existing=0
if [[ -f ${TARGET} ]]; then
  had_existing=1
  backup=/var/backups/$(basename "${TARGET}").$(date -u +%Y%m%dT%H%M%SZ)
  install -m 0600 "${TARGET}" "${backup}"
  info "Backed up existing drop-in to ${backup}"
fi

restore_previous() {
  if [[ ${had_existing} == "1" ]]; then
    install -m 0644 "${backup}" "${TARGET}"
  else
    rm -f "${TARGET}"
  fi
}

install -m 0644 "${candidate}" "${TARGET}"

if ! sshd -t; then
  restore_previous
  die "sshd rejected the new configuration; previous state restored"
fi

check_effective_for_user() {
  local user=$1
  local effective host expected
  host=$(hostname -f 2>/dev/null || hostname)
  effective=$(sshd -T -C "user=${user},host=${host},addr=127.0.0.1")

  for expected in \
    'pubkeyauthentication yes' \
    'passwordauthentication no' \
    'kbdinteractiveauthentication no' \
    'permitrootlogin no' \
    'x11forwarding no' \
    'allowagentforwarding no' \
    'allowtcpforwarding yes' \
    'gatewayports no' \
    'permittunnel no' \
    'permituserenvironment no' \
    "allowusers ${ADMIN_USER}" \
    "allowusers ${CODER_USER}"; do
    grep -qx "${expected}" <<<"${effective}" || {
      warn "Effective sshd setting for ${user} lacks: ${expected}"
      return 1
    }
  done
  # sshd -T prints one "allowusers" line per entry; anything beyond our two widens access.
  [[ $(grep -c '^allowusers ' <<<"${effective}") == 2 ]] || {
    warn "Effective sshd AllowUsers for ${user} has entries beyond ${ADMIN_USER} and ${CODER_USER}"
    return 1
  }
}

if ! check_effective_for_user "${ADMIN_USER}" || ! check_effective_for_user "${CODER_USER}"; then
  restore_previous
  sshd -t || true
  die "Effective sshd policy did not match the requested hardening; previous state restored. Inspect earlier sshd/config snippets."
fi

if ! systemctl reload ssh; then
  restore_previous
  sshd -t
  systemctl reload ssh || true
  die "SSH reload failed; previous state restored"
fi

section "SSH hardening applied"
sshd -T | awk '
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
warn "DO NOT close the current session yet. Open fresh ${ADMIN_USER} and ${CODER_USER} sessions now."
warn "Verify root, password, and keyboard-interactive SSH login all fail before proceeding."
