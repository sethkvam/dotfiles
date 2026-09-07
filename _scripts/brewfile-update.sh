#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if [[ $# -gt 1 || ${1:-} == -* ]]; then
  printf 'Usage: bash %s [Brewfile]\n' "$0" >&2
  exit 2
fi
brewfile=${1:-$repo_root/homebrew/Brewfile}
if [[ ! -f "$brewfile" || -L "$brewfile" ]]; then
  printf 'Expected an existing regular Brewfile: %s\n' "$brewfile" >&2
  exit 2
fi

# Keep the original until both export and parsing succeed. The candidate lives
# beside it so promotion is a rename on the same filesystem.
candidate=$(mktemp "${brewfile}.tmp.XXXXXX")
trap 'rm -f -- "$candidate"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cp -p -- "$brewfile" "$candidate"
brew bundle dump --file="$candidate" --force
if [[ ! -s "$candidate" ]]; then
  printf 'Export was empty; original Brewfile preserved.\n' >&2
  exit 1
fi
brew bundle list --file="$candidate" >/dev/null
mv -f -- "$candidate" "$brewfile"
printf 'Updated %s. Review its Git diff before committing.\n' "$brewfile"
