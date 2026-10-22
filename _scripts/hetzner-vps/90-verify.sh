#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib.sh"

ADMIN_USER="admin"
CODER_USER="coder"
failures=0
warnings=0

while [[ $# -gt 0 ]]; do
  case $1 in
    --admin-user) ADMIN_USER=${2:?}; shift 2 ;;
    --coder-user) CODER_USER=${2:?}; shift 2 ;;
    -h | --help)
      printf 'Usage: sudo ./90-verify.sh [--admin-user admin] [--coder-user coder]\n'
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_root
[[ ${ADMIN_USER} =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid admin username"
[[ ${CODER_USER} =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid coder username"

pass_check() {
  printf 'PASS: %s\n' "$*"
}

fail_check() {
  printf 'FAIL: %s\n' "$*" >&2
  failures=$((failures + 1))
}

warn_check() {
  printf 'WARN: %s\n' "$*" >&2
  warnings=$((warnings + 1))
}

section "Operating system"
if require_supported_ubuntu; then
  pass_check "Supported Ubuntu release"
fi
failed_units=$(systemctl list-units --state=failed --no-legend --plain --no-pager || true)
if [[ -z ${failed_units} ]]; then
  pass_check "No failed systemd units"
else
  fail_check "Failed systemd units exist"
  printf '%s\n' "${failed_units}" >&2
fi

section "Accounts and keys"
for user in "${ADMIN_USER}" "${CODER_USER}"; do
  if getent passwd "${user}" >/dev/null; then
    pass_check "User exists: ${user}"
  else
    fail_check "User missing: ${user}"
    continue
  fi

  home=$(user_home "${user}")
  keys=${home}/.ssh/authorized_keys
  if [[ -s ${keys} ]]; then
    pass_check "authorized_keys exists for ${user}"
    ssh-keygen -lf "${keys}" || fail_check "Could not parse ${keys}"
  else
    fail_check "Missing or empty ${keys}"
  fi

  [[ $(stat -c '%a' "${home}/.ssh" 2>/dev/null) == "700" ]] || fail_check "${home}/.ssh is not mode 700"
  [[ $(stat -c '%a' "${keys}" 2>/dev/null) == "600" ]] || fail_check "${keys} is not mode 600"
  [[ $(stat -c '%a' "${home}" 2>/dev/null) == "750" ]] || fail_check "${home} is not mode 750"
  [[ $(stat -c '%U:%G' "${keys}" 2>/dev/null) == "${user}:$(id -gn "${user}")" ]] ||
    fail_check "${keys} has unexpected ownership"
done

if user_in_group "${ADMIN_USER}" sudo; then
  pass_check "${ADMIN_USER} belongs to sudo"
else
  fail_check "${ADMIN_USER} is not in sudo"
fi
if user_in_group "${CODER_USER}" sudo; then
  fail_check "${CODER_USER} belongs to sudo"
else
  pass_check "${CODER_USER} is not in sudo"
fi
if user_in_group "${CODER_USER}" docker; then
  fail_check "${CODER_USER} belongs to root-equivalent docker group"
else
  pass_check "${CODER_USER} is not in docker"
fi

section "OpenSSH"
if sshd -t; then
  pass_check "sshd configuration parses"
else
  fail_check "sshd configuration does not parse"
fi

effective=$(sshd -T 2>/dev/null || true)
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
  'permituserenvironment no'; do
  if grep -qx "${expected}" <<<"${effective}"; then
    pass_check "sshd: ${expected}"
  else
    fail_check "sshd expected: ${expected}"
  fi
done
# sshd -T prints one "allowusers" line per entry.
if [[ $(grep '^allowusers ' <<<"${effective}" | sort) == \
  "$(printf 'allowusers %s\n' "${ADMIN_USER}" "${CODER_USER}" | sort)" ]]; then
  pass_check "sshd restricts login users"
else
  fail_check "sshd AllowUsers does not equal '${ADMIN_USER} ${CODER_USER}'"
fi

section "Tailscale and UFW"
if systemctl is-active --quiet tailscaled &&
  [[ $(tailscale status --json 2>/dev/null | jq -r '.BackendState // empty') == "Running" ]]; then
  pass_check "Tailscale is running"
  tailscale ip || true
  tailscale status --json 2>/dev/null |
    jq '{self: {hostName: .Self.HostName, tailscaleIPs: .Self.TailscaleIPs, tags: .Self.Tags, keyExpiry: .Self.KeyExpiry}}' || true
else
  fail_check "Tailscale is not running"
fi

ufw_status=$(ufw status verbose 2>/dev/null || true)
if grep -q 'Status: active' <<<"${ufw_status}"; then
  pass_check "UFW is active"
else
  fail_check "UFW is not active"
fi
ufw_defaults=$(cat /etc/default/ufw 2>/dev/null || true)
if ufw_default_policies_match "${ufw_status}" "${ufw_defaults}"; then
  pass_check "UFW default policies match"
else
  fail_check 'UFW defaults must deny incoming, allow outgoing, and deny or disable routing, with saved DEFAULT_FORWARD_POLICY="DROP"'
  printf 'Observed UFW status:\n%s\n' "${ufw_status}" >&2
  forward_policy=$(sed -n '/^[[:space:]]*DEFAULT_FORWARD_POLICY=/p' <<<"${ufw_defaults}")
  printf 'Saved forwarding policy: %s\n' "${forward_policy:-missing or unreadable}" >&2
fi
if ufw show added | grep -Fq 'ufw allow in on tailscale0 to any port 22 proto tcp'; then
  pass_check "UFW allows SSH on tailscale0"
else
  fail_check "Expected UFW tailscale0 SSH rule is missing"
fi
extra_allow_rules=$(ufw show added |
  grep -E '^ufw allow' |
  grep -Fv 'ufw allow in on tailscale0 to any port 22 proto tcp' || true)
if [[ -n ${extra_allow_rules} ]]; then
  fail_check "Unexpected additional UFW allow rules exist"
  printf '%s\n' "${extra_allow_rules}" >&2
fi

section "Updates"
for timer in apt-daily.timer apt-daily-upgrade.timer; do
  if systemctl is-enabled --quiet "${timer}" && systemctl is-active --quiet "${timer}"; then
    pass_check "${timer} enabled and active"
  else
    fail_check "${timer} is not enabled and active"
  fi
done
# Interactive hosts disable automatic reboots; the always-on baseline enables a
# nightly window. Either explicit choice passes.
apt_config=$(apt-config dump)
reboot_setting=$(sed -n 's/^Unattended-Upgrade::Automatic-Reboot "\(.*\)";$/\1/p' <<<"${apt_config}")
reboot_time=$(sed -n 's/^Unattended-Upgrade::Automatic-Reboot-Time "\(.*\)";$/\1/p' <<<"${apt_config}")
case ${reboot_setting} in
  false) pass_check "Automatic reboot is disabled" ;;
  true) pass_check "Automatic reboot is enabled at ${reboot_time:-now}" ;;
  *) warn_check "Could not read the automatic-reboot setting" ;;
esac
if [[ -e /var/run/reboot-required ]]; then
  warn_check "A reboot is required"
else
  pass_check "No reboot-required marker"
fi

section "Listening sockets"
ss -lntup
warn_check "Review every listener above. This script cannot prove public reachability."

section "Manual provider checks still required"
warn_check "Confirm Hetzner Cloud Firewall has no public TCP 22 rule"
warn_check "Confirm deletion protection and backups are enabled"
warn_check "Confirm the protected reusable snapshot predates Tailscale and all agent/Git/service credentials"
warn_check "Confirm Tailscale policy permits TCP 22 only from the designated Mac and phone and no broader additive rule bypasses it"
warn_check "Confirm the Tailscale key-expiry choice and provider-console recovery path are recorded"
warn_check "If a post-Tailscale DR snapshot exists, confirm it is labeled non-clonable and includes the node-reset restore rule"
warn_check "From the Mac, confirm public-IP SSH fails and ordinary SSH over Tailscale succeeds"
warn_check "Confirm both YubiKeys and offline recovery methods are enrolled as intended"

section "Summary"
printf 'Failures: %d\nWarnings: %d\n' "${failures}" "${warnings}"
[[ ${failures} -eq 0 ]] || exit 1
