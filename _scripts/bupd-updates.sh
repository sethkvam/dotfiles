#!/usr/bin/env bash
set -euo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
manifest=$repo_root/STOWED/npm/bun-global-packages.txt
if [[ ! -t 0 ]]; then
  printf 'bupd needs an interactive terminal.\n' >&2
  exit 1
fi

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/bupd.XXXXXX")
ticker=''
candidate=''
cleanup() {
  if [[ -n $ticker ]]; then
    kill "$ticker" 2>/dev/null || true
    wait "$ticker" 2>/dev/null || true
  fi
  rm -f -- "$candidate"
  rm -rf -- "$work_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cp -p "$manifest" "$work_dir/manifest"
: > "$work_dir/mise-plan"
: > "$work_dir/bun-plan"
started=$SECONDS
progress=0

# Percentages track completed stages, not an estimate of time remaining.
show_progress() {
  local label=$1 cells=$((progress / 5)) bar='' i
  for ((i=0; i<20; i++)); do
    if (( i < cells )); then bar+='█'; else bar+='░'; fi
  done
  printf '\n bupd [%s] %3d%% | %s | total %ss\n' "$bar" "$((progress / 5 * 5))" "$label" "$((SECONDS - started))"
}

run_step() {
  local label=$1 finish=$2 step_started=$SECONDS result=0
  shift 2
  show_progress "$label"
  (
    sleeper=''
    trap '[[ -z $sleeper ]] || kill "$sleeper" 2>/dev/null; exit 0' TERM INT
    while true; do
      sleep 15 &
      sleeper=$!
      wait "$sleeper" || exit 0
      show_progress "$label — running $((SECONDS - step_started))s"
    done
  ) &
  ticker=$!
  "$@" </dev/tty || result=$?
  kill "$ticker" 2>/dev/null || true
  wait "$ticker" 2>/dev/null || true
  ticker=''
  if (( result != 0 )); then
    show_progress "FAILED: $label (${result}); stopped after $((SECONDS - step_started))s"
    exit "$result"
  fi
  progress=$finish
  show_progress "$label — done in $((SECONDS - step_started))s"
}

confirm() {
  local reply
  while true; do
    printf '%s [y/N] ' "$1"
    IFS= read -r reply </dev/tty || exit 130
    case "$reply" in
      y|Y|yes|YES|Yes) return 0 ;;
      ''|n|N|no|NO|No) return 1 ;;
      *) printf 'Please enter y or n.\n' ;;
    esac
  done
}

# Home-wide updates should not select a project's local mise configuration.
runtime() { mise -C "$HOME" "$@"; }
scan_tools() {
  runtime outdated --bump --json > "$work_dir/mise.json" || return
  jq -r 'to_entries[] | [.key, .value.requested, .value.current,
    (.value.bump // "-"), .value.latest] | @tsv' "$work_dir/mise.json" > "$work_dir/mise-candidates" || return
  while IFS=$'\t' read -r name requested current bump latest; do
    mode=bump
    if [[ $bump == '-' ]]; then
      # Aliases such as lts must stay in their configured release channel.
      latest=$(runtime latest "$name@$requested") || return
      mode=keep
    fi
    [[ $latest == "$current" ]] && continue
    printf '%s\t%s\t%s\t%s\n' "$name" "$current" "$latest" "$mode" >> "$work_dir/mise-plan-candidates"
  done < "$work_dir/mise-candidates"

  while read -r package trust_mode extra || [[ -n ${package:-} ]]; do
    [[ -z ${package:-} || $package == \#* ]] && continue
    name=${package%@*}
    pinned=${package##*@}
    if [[ -n ${extra:-} || $name == "$package" || -z $pinned ||
          ( -n ${trust_mode:-} && $trust_mode != trust ) ]]; then
      printf 'Invalid Bun global manifest entry: %s\n' "$package" >&2
      return 1
    fi
    if [[ ${trust_mode:-} == trust ]]; then
      printf '\n%s (%s): postinstall review required; available tags:\n' "$name" "$pinned"
      runtime exec -- npm view "$name" dist-tags || return
      continue
    fi
    printf 'Checking %s...\n' "$name"
    # Bun 1.4.2's info command fails outside a project; npm view only needs
    # the package name and works from the home directory used by runtime.
    latest=$(runtime exec -- npm view "$name" version) || return
    [[ $latest == "$pinned" ]] && continue
    printf '%s\t%s\t%s\n' "$name" "$pinned" "$latest" >> "$work_dir/bun-candidates"
  done < "$work_dir/manifest"
}

for tool in brew mise jq zsh; do command -v "$tool" >/dev/null; done
run_step 'Refresh Homebrew catalogue' 5 brew update
brew outdated --verbose > "$work_dir/brew"
: > "$work_dir/mise-plan-candidates"
: > "$work_dir/bun-candidates"
run_step 'Check mise and Bun releases' 15 scan_tools

show_progress 'Choose all updates; installs start after the last answer'
update_brew=no
update_omz=no
if [[ -s $work_dir/brew ]]; then
  cat "$work_dir/brew"
  if confirm 'Upgrade these Homebrew packages?'; then update_brew=yes; fi
fi
omz_script=${ZSH:-$HOME/.oh-my-zsh}/tools/upgrade.sh
if [[ -f $omz_script ]] && confirm 'Update Oh My Zsh?'; then update_omz=yes; fi
while IFS=$'\t' read -r name current latest mode; do
  if confirm "mise: $name $current → $latest?"; then
    printf '%s\t%s\n' "$name" "$mode" >> "$work_dir/mise-plan"
  fi
done < "$work_dir/mise-plan-candidates"
while IFS=$'\t' read -r name pinned latest; do
  if confirm "Bun: $name $pinned → $latest (update tracked pin)?"; then
    printf '%s\t%s\t%s\n' "$name" "$pinned" "$latest" >> "$work_dir/bun-plan"
  fi
done < "$work_dir/bun-candidates"
progress=20
show_progress 'Choices recorded; applying approved updates'

if [[ $update_brew == yes ]]; then
  run_step 'Upgrade Homebrew packages' 50 env HOMEBREW_NO_AUTO_UPDATE=1 brew upgrade
else
  progress=50; show_progress 'Homebrew upgrades skipped'
fi
if [[ $update_omz == yes ]]; then
  run_step 'Update Oh My Zsh' 55 zsh -f "$omz_script"
else
  progress=55; show_progress 'Oh My Zsh skipped'
fi

total=$(wc -l < "$work_dir/mise-plan")
completed=0
while IFS=$'\t' read -r name mode; do
  args=(upgrade --yes)
  [[ $mode != bump ]] || args+=(--bump)
  completed=$((completed + 1))
  run_step "Update mise tool $name" "$((55 + 20 * completed / total))" runtime "${args[@]}" "$name"
done < "$work_dir/mise-plan"
progress=75
show_progress 'Mise updates complete'

install_bun_package() {
  local name=$1 pinned=$2 latest=$3
  runtime exec -- bun add --global --exact "$name@$latest" || return
  candidate=$(mktemp "${manifest}.tmp.XXXXXX") || return
  awk -v old="$name@$pinned" -v new="$name@$latest" '$1 == old { $1 = new } { print }' "$manifest" > "$candidate" || return
  chmod "$(stat -f %Lp "$manifest")" "$candidate" || return
  mv "$candidate" "$manifest"
}
total=$(wc -l < "$work_dir/bun-plan")
completed=0
while IFS=$'\t' read -r name pinned latest; do
  completed=$((completed + 1))
  run_step "Update Bun package $name" "$((75 + 20 * completed / total))" install_bun_package "$name" "$pinned" "$latest"
done < "$work_dir/bun-plan"
progress=100
show_progress 'Complete — approved updates finished; shell can reload'
