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
packages=(stow tmux emacs zsh omz git ssh npm mise uv ai-credits agents)
skill_options=(--target "$target")
[[ $action != --delete ]] || skill_options+=(--delete)
for option in "${options[@]}"; do
  [[ $option != --simulate ]] || skill_options+=(--simulate)
done
# Preflight skill ownership before Stow changes any other configuration.
python3 -B "$repo_root/_scripts/link-agent-skills.py" "${skill_options[@]}" --check
# Stow keeps runtime directories real. The agents ignore file delegates skill
# roots to the helper, which exposes complete skill directories to Codex and Claude Code.
stow --dir="$repo_root/STOWED" --target="$target" \
  "${options[@]}" "$action" "${packages[@]}"
python3 -B "$repo_root/_scripts/link-agent-skills.py" "${skill_options[@]}"
