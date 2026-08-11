#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
manifest="${NPX_PACKAGES_FILE:-$repo_root/STOWED/npm/npx-packages.txt}"

if ! command -v npm >/dev/null 2>&1; then
  printf 'npm is required to restore the npx cache.\n' >&2
  exit 1
fi

if [[ ! -f "$manifest" ]]; then
  printf 'npx package manifest not found: %s\n' "$manifest" >&2
  exit 1
fi

while IFS= read -r package || [[ -n "$package" ]]; do
  [[ -z "$package" || "$package" == \#* ]] && continue
  printf 'Caching %s\n' "$package"
  npm exec --yes --package="$package" -- node -e ''
done < "$manifest"

printf 'Tracked npx packages are available in the npm cache.\n'
