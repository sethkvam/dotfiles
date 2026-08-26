#!/usr/bin/env bash
set -euo pipefail

repo_root=$(git -C "$(dirname "${BASH_SOURCE[0]}")/.." rev-parse --show-toplevel)
manifest=${BUN_GLOBAL_PACKAGES_FILE:-$repo_root/STOWED/npm/bun-global-packages.txt}
bun_global_dir=${BUN_GLOBAL_INSTALL_DIR:-${BUN_INSTALL:-$HOME/.bun}/install/global}

if ! command -v bun >/dev/null 2>&1; then
  printf 'Bun is required to restore global Bun packages.\n' >&2
  exit 1
fi

if [[ ! -f $manifest ]]; then
  printf 'Bun global package manifest not found: %s\n' "$manifest" >&2
  exit 1
fi

installed=0
while read -r package trust_mode extra || [[ -n ${package:-} ]]; do
  [[ -z ${package:-} || $package == \#* ]] && continue

  if [[ -n ${extra:-} ]]; then
    printf 'Invalid Bun global package entry: %s %s %s\n' "$package" "${trust_mode:-}" "$extra" >&2
    exit 1
  fi

  package_name=${package%@*}
  package_version=${package##*@}
  if [[ -z $package_name || -z $package_version || $package_name == "$package" ]]; then
    printf 'Bun global packages must use exact name@version specs: %s\n' "$package" >&2
    exit 1
  fi

  args=(add --global --exact)
  case ${trust_mode:-} in
    "")
      printf 'Installing %s\n' "$package"
      ;;
    trust)
      # Keep Bun's trust record even though the repository-wide npm policy
      # blocks automatic lifecycle scripts.
      args+=(--trust --force)
      printf 'Installing and explicitly trusting %s\n' "$package"
      ;;
    *)
      printf 'Unknown Bun global package mode for %s: %s\n' "$package" "$trust_mode" >&2
      exit 1
      ;;
  esac

  bun "${args[@]}" "$package"

  if [[ ${trust_mode:-} == trust ]]; then
    package_dir=$bun_global_dir/node_modules/$package_name
    if [[ ! -d $package_dir ]]; then
      printf 'Trusted Bun package directory not found: %s\n' "$package_dir" >&2
      exit 1
    fi

    # STOWED/npm/.npmrc intentionally sets ignore-scripts=true. The manifest's
    # trust marker is the narrow, reviewed exception that permits this package's
    # own postinstall script to run explicitly.
    printf 'Running reviewed postinstall for %s\n' "$package_name"
    (
      cd "$package_dir"
      bun run postinstall
    )
  fi

  installed=$((installed + 1))
done < "$manifest"

printf 'Restored %s global Bun package(s).\n' "$installed"
