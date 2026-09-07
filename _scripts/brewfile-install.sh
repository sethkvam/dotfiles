#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if [[ $# -gt 1 || ${1:-} == -* ]]; then
  printf 'Usage: bash %s [Brewfile]\n' "$0" >&2
  exit 2
fi
brewfile=${1:-$repo_root/homebrew/Brewfile}
if [[ ! -f "$brewfile" ]]; then
  printf 'Brewfile not found: %s\n' "$brewfile" >&2
  exit 2
fi
exec brew bundle install --no-upgrade --file="$brewfile"
