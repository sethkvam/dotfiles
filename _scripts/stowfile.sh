#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: bash %s [--simulate] [-S|-R|-D] [--target DIR]\n' "$0"
  printf 'Restows the selected packages by default. No shell reload or package updates.\n'
}

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
target=$HOME
action=--restow
options=(--verbose --no-folding '--ignore=(^|/)__pycache__(/|$)|\.py[co]$')

while [[ $# -gt 0 ]]; do
  case $1 in
    -n | --no | --simulate) options+=(--simulate) ;;
    -S | --stow) action=--stow ;;
    -R | --restow) action=--restow ;;
    -D | --delete) action=--delete ;;
    -t | --target)
      if [[ $# -lt 2 || -z $2 ]]; then
        printf 'Missing directory after %s\n' "$1" >&2
        exit 2
      fi
      target=$2
      shift
      ;;
    --target=*) target=${1#*=} ;;
    -h | --help) usage; exit 0 ;;
    *) printf 'Unsupported argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [[ ! -d $target ]]; then
  printf 'Stow target must be an existing directory: %s\n' "$target" >&2
  exit 2
fi

# The account watcher is copied by install-codex-limit-watch.py so it survives
# temporary worktree removal and changes to the checkout.
packages=(stow tmux emacs zsh omz git ssh npm mise uv ai-credits x-bookmarks agents)
# Stow plans the entire operation before applying it. Keeping directories real
# protects machine-local state without mkdir side effects during simulation.
exec stow --dir="$repo_root/STOWED" --target="$target" \
  "${options[@]}" "$action" "${packages[@]}"
