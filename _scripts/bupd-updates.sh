#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
manifest=$repo_root/STOWED/npm/bun-global-packages.txt
snapshot=$(mktemp "${TMPDIR:-/tmp}/bupd-manifest.XXXXXX")
trap 'rm -f -- "$snapshot" "${candidate:-}"' EXIT
cp -p "$manifest" "$snapshot"

if [[ ! -t 0 ]]; then
  printf 'bupd updates need an interactive terminal.\n' >&2
  exit 1
fi

confirm() {
  local reply
  printf '%s [y/N] ' "$1"
  IFS= read -r reply </dev/tty || return 1
  [[ $reply == [yY] || $reply == [yY][eE][sS] ]]
}

printf '\nMise-managed tools (including Bun):\n'
mise_updates=$(mise outdated --bump)
if [[ -n $mise_updates ]]; then
  printf '%s\n' "$mise_updates"
  if confirm 'Choose mise tools to upgrade?'; then
    mise upgrade --interactive --bump
  fi
else
  printf 'Up to date.\n'
fi

printf '\nBun global packages:\n'
mise exec -- bun outdated --global

while read -r package trust_mode extra || [[ -n ${package:-} ]]; do
  [[ -z ${package:-} || $package == \#* ]] && continue
  if [[ -n ${extra:-} || ( -n ${trust_mode:-} && $trust_mode != trust ) ]]; then
    printf 'Invalid Bun global manifest entry: %s\n' "$package" >&2
    exit 1
  fi

  name=${package%@*}
  pinned=${package##*@}
  if [[ $name == "$package" || -z $name || -z $pinned ]]; then
    printf 'Invalid Bun global package spec: %s\n' "$package" >&2
    exit 1
  fi

  if [[ ${trust_mode:-} == trust ]]; then
    printf '\n%s is pinned at %s and has a reviewed postinstall. Check its release and postinstall before changing the trust pin:\n' "$name" "$pinned"
    mise exec -- bun info "$name" dist-tags
    continue
  fi

  latest=$(mise exec -- bun info "$name" version)
  [[ $latest == "$pinned" ]] && continue
  printf '\n%s: pinned %s, latest %s\n' "$name" "$pinned" "$latest"
  if ! confirm "Install $name@$latest and update the tracked pin?"; then
    continue
  fi

  mise exec -- bun add --global --exact "$name@$latest"
  candidate=$(mktemp "${manifest}.tmp.XXXXXX")
  awk -v old="$package" -v new="$name@$latest" '$1 == old { $1 = new } { print }' "$manifest" > "$candidate"
  chmod "$(stat -f %Lp "$manifest")" "$candidate"
  mv "$candidate" "$manifest"
done < "$snapshot"
