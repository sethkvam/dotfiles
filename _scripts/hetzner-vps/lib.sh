#!/usr/bin/env bash

set -Eeuo pipefail
export LC_ALL=C

section() {
  printf '\n== %s ==\n' "$1"
}

info() {
  printf 'INFO: %s\n' "$*"
}

warn() {
  printf 'WARN: %s\n' "$*" >&2
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

require_root() {
  [[ ${EUID} -eq 0 ]] || die "Run this script as root (for example, with sudo)."
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

require_supported_ubuntu() {
  local allow_unsupported

  [[ -r /etc/os-release ]] || die "/etc/os-release is missing"

  # shellcheck disable=SC1091
  source /etc/os-release
  [[ ${ID:-} == "ubuntu" ]] || die "This runbook supports Ubuntu only (found ${ID:-unknown})."

  case ${VERSION_ID:-} in
    24.04 | 26.04) ;;
    *)
      allow_unsupported=${ALLOW_UNSUPPORTED_UBUNTU:-${ALLOW_UNTESTED_UBUNTU:-0}}
      [[ ${allow_unsupported} == "1" ]] ||
        die "Ubuntu ${VERSION_ID:-unknown} is not in this bundle's supported allowlist (24.04, 26.04). Set ALLOW_UNSUPPORTED_UBUNTU=1 only after reviewing compatibility."
      [[ -z ${ALLOW_UNTESTED_UBUNTU:-} ]] ||
        warn "ALLOW_UNTESTED_UBUNTU is deprecated; use ALLOW_UNSUPPORTED_UBUNTU."
      warn "Continuing on unsupported Ubuntu ${VERSION_ID:-unknown}."
      ;;
  esac
}

require_apply() {
  local apply=${1:-0}
  [[ ${apply} == "1" ]] || {
    info "Dry run only. Re-run with --apply after reviewing the output and checklist gate."
    exit 0
  }
}

user_home() {
  getent passwd "$1" | cut -d: -f6
}

group_names() {
  id -nG "$1" 2>/dev/null || true
}

user_in_group() {
  local user=$1
  local wanted=$2
  local group

  for group in $(group_names "$user"); do
    [[ ${group} == "${wanted}" ]] && return 0
  done
  return 1
}

ufw_default_policies_match() {
  local status=$1
  local defaults=$2
  local forward_policy

  # UFW displays "disabled (routed)" when kernel IP forwarding is off,
  # hiding the saved policy. Require DROP even then so enabling forwarding
  # later cannot silently expose an allow-by-default routing policy.
  forward_policy=$(sed -n 's/^[[:space:]]*DEFAULT_FORWARD_POLICY="\([^"]*\)"[[:space:]]*$/\1/p' <<<"${defaults}")
  [[ ${forward_policy} == "DROP" ]] &&
    grep -Eq '^Default: deny \(incoming\), allow \(outgoing\), (deny|disabled) \(routed\)$' <<<"${status}"
}

validate_public_keys_file() {
  local input=$1
  local output=$2
  local line key_type
  local count=0

  [[ -r ${input} ]] || die "Public-key file is not readable: ${input}"
  : >"${output}"

  while IFS= read -r line || [[ -n ${line} ]]; do
    [[ -z ${line//[[:space:]]/} ]] && continue
    [[ ${line} =~ ^[[:space:]]*# ]] && continue
    [[ ${line} != *"PRIVATE KEY"* ]] || die "Private-key material detected in ${input}"

    key_type=${line%%[[:space:]]*}
    case ${key_type} in
      ssh-ed25519 | ssh-rsa | ecdsa-sha2-* | sk-ssh-ed25519@openssh.com | sk-ecdsa-sha2-nistp256@openssh.com) ;;
      *) die "Unsupported or restricted authorized_keys line in ${input}: ${key_type}" ;;
    esac

    printf '%s\n' "${line}" >>"${output}"
    count=$((count + 1))
  done <"${input}"

  [[ ${count} -gt 0 ]] || die "No public keys found in ${input}"
  chmod 0600 "${output}"
}

print_key_fingerprints() {
  local file=$1
  ssh-keygen -lf "${file}" || die "Could not parse public keys in ${file}"
}
