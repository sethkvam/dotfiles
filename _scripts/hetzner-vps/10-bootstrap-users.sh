#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/lib.sh"

ADMIN_USER="admin"
CODER_USER="coder"
ADMIN_KEYS_FILE=
CODER_KEYS_FILE=
NEW_HOSTNAME=
APPLY=0
REPLACE_KEYS=0

usage() {
  cat <<'EOF'
Usage:
  sudo ./10-bootstrap-users.sh \
    --admin-keys /root/keys/admin.keys \
    --coder-keys /root/keys/coder.keys \
    [--hostname agent-vps-01] [--admin-user admin] [--coder-user coder] \
    [--replace-authorized-keys] [--apply]

Without --apply, validates inputs and prints the intended changes.
Key files may contain multiple OpenSSH public keys, one per line.
EOF
}

while [[ $# -gt 0 ]]; do
  case $1 in
    --admin-keys) ADMIN_KEYS_FILE=${2:?}; shift 2 ;;
    --coder-keys) CODER_KEYS_FILE=${2:?}; shift 2 ;;
    --hostname) NEW_HOSTNAME=${2:?}; shift 2 ;;
    --admin-user) ADMIN_USER=${2:?}; shift 2 ;;
    --coder-user) CODER_USER=${2:?}; shift 2 ;;
    --replace-authorized-keys) REPLACE_KEYS=1; shift ;;
    --apply) APPLY=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_root
require_supported_ubuntu
require_command ssh-keygen

[[ -n ${ADMIN_KEYS_FILE} ]] || die "--admin-keys is required"
[[ -n ${CODER_KEYS_FILE} ]] || die "--coder-keys is required"
[[ ${ADMIN_USER} != "root" && ${CODER_USER} != "root" ]] || die "Managed users cannot be root"
[[ ${ADMIN_USER} != "${CODER_USER}" ]] || die "Admin and coder users must differ"
[[ ${ADMIN_USER} =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid admin username"
[[ ${CODER_USER} =~ ^[a-z_][a-z0-9_-]*$ ]] || die "Invalid coder username"
[[ -z ${NEW_HOSTNAME} || ${NEW_HOSTNAME} =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]] || die "Invalid hostname"

admin_keys=$(mktemp)
coder_keys=$(mktemp)
trap 'rm -f "${admin_keys}" "${coder_keys}"' EXIT
validate_public_keys_file "${ADMIN_KEYS_FILE}" "${admin_keys}"
validate_public_keys_file "${CODER_KEYS_FILE}" "${coder_keys}"

section "Validated public keys"
printf '%s fingerprints:\n' "${ADMIN_USER}"
print_key_fingerprints "${admin_keys}"
printf '%s fingerprints:\n' "${CODER_USER}"
print_key_fingerprints "${coder_keys}"

section "Planned changes"
info "Update Ubuntu packages and install the minimal hardening/development baseline"
info "Create or validate sudo administrator: ${ADMIN_USER}"
info "Create or validate non-sudo coding user: ${CODER_USER}"
info "Install the supplied public keys with strict permissions"
info "Create private src/worktrees directories for ${CODER_USER}"
info "Enable Ubuntu unattended security-update timers with automatic reboot disabled"
[[ -z ${NEW_HOSTNAME} ]] || info "Set hostname to ${NEW_HOSTNAME}"

preflight_existing_keys() {
  local user=$1
  local source_file=$2
  local home target

  getent passwd "${user}" >/dev/null || return 0
  home=$(user_home "${user}")
  [[ -n ${home} && ${home} == /* ]] || die "Existing user ${user} has an invalid home directory"
  target=${home}/.ssh/authorized_keys
  if [[ -f ${target} ]] && ! cmp -s "${source_file}" "${target}" && [[ ${REPLACE_KEYS} != "1" ]]; then
    die "${target} already differs. Merge it manually or add --replace-authorized-keys after reviewing both files."
  fi
}

preflight_existing_keys "${ADMIN_USER}" "${admin_keys}"
preflight_existing_keys "${CODER_USER}" "${coder_keys}"
if getent passwd "${CODER_USER}" >/dev/null &&
  { user_in_group "${CODER_USER}" sudo || user_in_group "${CODER_USER}" docker; }; then
  die "Existing ${CODER_USER} unexpectedly belongs to sudo or docker. Remove that membership manually and review why it existed."
fi

require_apply "${APPLY}"

if command -v cloud-init >/dev/null 2>&1; then
  cloud-init status --wait
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get upgrade -y
apt-get install -y \
  apt-listchanges \
  build-essential \
  ca-certificates \
  curl \
  fd-find \
  fzf \
  git \
  git-lfs \
  gnupg \
  jq \
  openssh-server \
  pkg-config \
  ripgrep \
  tmux \
  ufw \
  unattended-upgrades \
  unzip \
  zip

[[ -z ${NEW_HOSTNAME} ]] || hostnamectl set-hostname "${NEW_HOSTNAME}"
timedatectl set-timezone UTC

create_user_if_missing() {
  local user=$1
  if getent passwd "${user}" >/dev/null; then
    info "User already exists: ${user}"
  else
    useradd --create-home --user-group --shell /bin/bash "${user}"
    passwd -l "${user}"
  fi
}

create_user_if_missing "${ADMIN_USER}"
create_user_if_missing "${CODER_USER}"
usermod -aG sudo "${ADMIN_USER}"

if user_in_group "${CODER_USER}" sudo || user_in_group "${CODER_USER}" docker; then
  die "${CODER_USER} unexpectedly belongs to sudo or docker. Remove that membership manually, review why it existed, then re-run."
fi

install_authorized_keys() {
  local user=$1
  local source_file=$2
  local home group target backup

  home=$(user_home "${user}")
  group=$(id -gn "${user}")
  target=${home}/.ssh/authorized_keys

  chmod 0750 "${home}"
  install -d -o "${user}" -g "${group}" -m 0700 "${home}/.ssh"

  if [[ -f ${target} ]] && ! cmp -s "${source_file}" "${target}"; then
    [[ ${REPLACE_KEYS} == "1" ]] || die "${target} already differs. Merge it manually or re-run with --replace-authorized-keys after reviewing both files."
    backup=${target}.before-bootstrap.$(date -u +%Y%m%dT%H%M%SZ)
    cp -a "${target}" "${backup}"
    info "Backed up existing keys to ${backup}"
  fi

  install -o "${user}" -g "${group}" -m 0600 "${source_file}" "${target}"
}

install_authorized_keys "${ADMIN_USER}" "${admin_keys}"
install_authorized_keys "${CODER_USER}" "${coder_keys}"

coder_home=$(user_home "${CODER_USER}")
coder_group=$(id -gn "${CODER_USER}")
install -d -o "${CODER_USER}" -g "${coder_group}" -m 0700 \
  "${coder_home}/src" "${coder_home}/worktrees"

cat >/etc/apt/apt.conf.d/52agent-hardening-local <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
Unattended-Upgrade::Automatic-Reboot "false";
EOF
chmod 0644 /etc/apt/apt.conf.d/52agent-hardening-local
systemctl enable --now apt-daily.timer apt-daily-upgrade.timer

section "Bootstrap complete"
info "Set a strong local sudo password interactively: passwd ${ADMIN_USER}"
info "Do not enable password SSH authentication; this password is for sudo/console use."
info "Keep the root session open and test fresh SSH sessions for ${ADMIN_USER} and ${CODER_USER}."
info "Confirm '${ADMIN_USER}' can sudo and '${CODER_USER}' cannot before running 20-harden-ssh.sh."
[[ ! -e /var/run/reboot-required ]] || warn "Reboot required. Test both users again after reboot before SSH hardening."
