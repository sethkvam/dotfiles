#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'HELP'
Usage: bupd [--check] [--verbose] [--help]

Scan Homebrew, Oh My Zsh, mise runtimes, and pinned Bun-global packages.
Select updates in one checklist, then confirm before applying them.

  --check    Show available updates and manual-review details; apply none.
  --verbose  Stream package-manager output instead of the quiet status line.
  --help     Show this help.

Scanning refreshes release metadata and package-manager caches.
Detailed logs are saved under ${XDG_STATE_HOME:-~/.local/state}/bupd.
HELP
}
check=no
verbose=no
for arg in "$@"; do
  case "$arg" in
    --check) check=yes ;;
    --verbose) verbose=yes ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$arg" >&2; usage >&2; exit 2 ;;
  esac
done
if [[ $check == no && ( ! -t 0 || ! -t 1 ) ]]; then
  printf 'bupd needs an interactive terminal. Use --check to scan without prompts.\n' >&2
  exit 1
fi
for tool in brew mise jq zsh git; do
  command -v "$tool" >/dev/null || { printf 'Missing required command: %s\n' "$tool" >&2; exit 1; }
done
if [[ $check == no ]] && ! command -v gum >/dev/null; then
  printf 'bupd needs Gum for its checklist. Install it with: brew install gum\n' >&2
  exit 1
fi
repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
manifest=$repo_root/STOWED/npm/bun-global-packages.txt
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/bupd.XXXXXX")
umask 077
log_root=${XDG_STATE_HOME:-$HOME/.local/state}/bupd
mkdir -p "$log_root"
log_dir=$(mktemp -d "$log_root/run-$(date +%Y%m%d-%H%M%S).XXXXXX")
run_log=$log_dir/run.log
ticker=''
reader=''
candidate=''
stop_ticker() {
  if [[ -n $ticker ]]; then
    kill "$ticker" 2>/dev/null || true
    wait "$ticker" 2>/dev/null || true
    ticker=''
  fi
}
cleanup() {
  stop_ticker
  [[ -z $reader ]] || kill "$reader" 2>/dev/null || true
  [[ -z $candidate ]] || rm -f -- "$candidate"
  rm -rf -- "$work_dir"
}
trap cleanup EXIT
trap 'stop_ticker; printf "\nCancelled. Details: %s\n" "$run_log"; exit 130' INT
trap 'exit 143' TERM
cp -p "$manifest" "$work_dir/manifest"
for file in choices selected mise-candidates bun-candidates manual details; do : > "$work_dir/$file"; done
started=$SECONDS
completed=0
total=0
step_number=0
manual_count=0
omz_state='Unavailable'
omz_root=${ZSH:-$HOME/.oh-my-zsh}
omz_script=$omz_root/tools/upgrade.sh
input=/dev/tty
[[ $check == no ]] || input=/dev/null

# One writer owns the quiet line; child output goes to a private log.
# The bar counts approved operations. Elapsed time is a separate measure.
status_line() {
  local label=$1 step_started=$2 cells=0 percent=0 bar='' i width limit
  width=$(tput cols 2>/dev/null) || width=80
  limit=$((width - 59)); (( limit >= 8 )) || limit=8
  label=${label:0:limit}
  if (( total == 0 )); then
    printf '\r\033[K ▸ Scan · %ss (total %ss) · %s' "$((SECONDS - step_started))" "$((SECONDS - started))" "$label"
    return
  fi
  cells=$((20 * completed / total)); percent=$((100 * completed / total))
  for ((i=0; i<20; i++)); do
    if (( i < cells )); then bar+='█'; else bar+='░'; fi
  done
  printf '\r\033[K [%s] %3d%% · %s/%s · %ss (total %ss) · %s' \
    "$bar" "$percent" "$completed" "$total" "$((SECONDS - step_started))" "$((SECONDS - started))" "$label"
}
summary() {
  local failed=${1:-0} pending=$((total - completed))
  pending=$((pending - failed))
  printf '\n bupd · %s/%s approved steps completed · %ss total\n' "$completed" "$total" "$((SECONDS - started))"
  printf ' Skipped choices: %s · Failed: %s · Pending: %s · Manual review: %s\n' \
    "$((choice_count - total))" "$failed" "$pending" "$manual_count"
  if ! cmp -s "$manifest" "$work_dir/manifest"; then printf ' Updated tracked pins: %s\n' "$manifest"; fi
  printf ' Details: %s\n' "$run_log"
}
run_step() {
  local label=$1 display=$2 step_started=$SECONDS result=0 step_log
  shift 2
  step_number=$((step_number + 1)); step_log=$log_dir/step-$step_number.log
  printf '\n--- %s ---\n' "$label" >> "$run_log"
  if [[ $verbose == yes || $display == terminal ]]; then
    printf ' ▸ %s\n' "$label"
    # Keep shell functions in this process; finish tee before reading logs.
    mkfifo "$work_dir/output"
    tee "$step_log" < "$work_dir/output" & reader=$!
    "$@" < "$input" > "$work_dir/output" 2>&1 || result=$?
    wait "$reader" || true
    reader=''
    rm "$work_dir/output"
  else
    if [[ -t 1 ]]; then
      status_line "$label" "$step_started"
      (
        sleeper=''
        trap '[[ -z $sleeper ]] || kill "$sleeper" 2>/dev/null; exit 0' TERM INT
        while true; do
          sleep 1 & sleeper=$!
          wait "$sleeper" || exit 0
          status_line "$label" "$step_started"
        done
      ) &
      ticker=$!
    fi
    "$@" < "$input" > "$step_log" 2>&1 || result=$?
    stop_ticker
    [[ ! -t 1 ]] || printf '\r\033[K'
  fi
  cat "$step_log" >> "$run_log"
  if (( result != 0 )); then
    printf ' ✗ FAILED: %s (exit %s, %ss)\n' "$label" "$result" "$((SECONDS - step_started))"
    if [[ $verbose == no && $display != terminal ]]; then tail -n 30 "$step_log"; fi
    if (( total > 0 )); then summary 1; else printf ' Details: %s\n' "$run_log"; fi
    exit "$result"
  fi
  printf ' ✓ %s · %ss\n' "$label" "$((SECONDS - step_started))"
  if [[ $verbose == no && $display != terminal ]] &&
      grep -Eiq 'warning:|error:|(^|[[:space:]])warn([[:space:]:]|$)|caveats|shadowed|not trusted|blocked' "$step_log"; then
    printf ' Package-manager notes:\n'; cat "$step_log"
  fi
}

# Home-wide updates retain manager and channel ownership. Prevent implicit
# installs/self-updates; earlier scheduled mise maintenance may still run.
runtime() { MISE_AUTO_INSTALL=false MISE_AUTO_UPDATE=false mise -C "$HOME" "$@"; }
scan_tools() {
  runtime outdated --bump --json > "$work_dir/mise.json" || return
  jq -r 'to_entries[] | [.key, .value.requested, .value.current,
    (.value.bump // "-"), .value.latest] | @tsv' "$work_dir/mise.json" > "$work_dir/mise-outdated" || return
  while IFS=$'\t' read -r name requested current bump latest; do
    mode=bump
    if [[ $bump == '-' ]]; then latest=$(runtime latest "$name@$requested") || return; mode=keep; fi
    [[ $latest == "$current" ]] && continue
    printf '%s\t%s\t%s\t%s\n' "$name" "$current" "$latest" "$mode" >> "$work_dir/mise-candidates"
    printf 'mise · %s · %s → %s\tmise:%s\n' "$name" "$current" "$latest" "$name" >> "$work_dir/choices"
  done < "$work_dir/mise-outdated"
  while read -r package trust_mode extra || [[ -n ${package:-} ]]; do
    [[ -z ${package:-} || $package == \#* ]] && continue
    name=${package%@*}; pinned=${package##*@}
    if [[ -n ${extra:-} || $name == "$package" || -z $pinned ||
          ( -n ${trust_mode:-} && $trust_mode != trust ) ]]; then
      printf 'Invalid Bun global manifest entry: %s\n' "$package" >&2; return 1
    fi
    if [[ ${trust_mode:-} == trust ]]; then
      printf '%s · %s · manual postinstall review\n' "$name" "$pinned" >> "$work_dir/manual"
      printf '\n%s (%s): manual postinstall review; registry tags:\n' "$name" "$pinned" >> "$work_dir/details"
      runtime exec -- npm view "$name" dist-tags >> "$work_dir/details" || return
      continue
    fi
    # npm view works outside a project; Bun performs approved installations.
    latest=$(runtime exec -- npm view "$name" version) || return
    [[ $latest == "$pinned" ]] && continue
    printf '%s\t%s\t%s\n' "$name" "$pinned" "$latest" >> "$work_dir/bun-candidates"
    printf 'Bun · %s · %s → %s · saves pin\tbun:%s\n' "$name" "$pinned" "$latest" "$name" >> "$work_dir/choices"
  done < "$work_dir/manifest"
}
scan_brew() {
  brew update --quiet || return
  HOMEBREW_NO_AUTO_UPDATE=1 brew outdated --json=v2 > "$work_dir/brew.json" || return
  jq -r '[.formulae[] | [.full_name // .name, (.installed_versions | join(", ")), .current_version]],
    [.casks[] | [.full_token // .name, (.installed_versions | join(", ")), .current_version]] |
    .[] | @tsv' "$work_dir/brew.json" > "$work_dir/brew-candidates"
}
scan_omz() {
  [[ -f $omz_script ]] || return 0
  git -C "$omz_root" fetch --quiet origin || return
  omz_branch=$(git -C "$omz_root" symbolic-ref --quiet --short HEAD) || return
  omz_remote=$(git -C "$omz_root" rev-parse --verify "refs/remotes/origin/$omz_branch") || return
  omz_current=$(git -C "$omz_root" rev-parse HEAD) || return
  if git -C "$omz_root" merge-base --is-ancestor "$omz_remote" HEAD; then omz_state='Up to date'
  else
    omz_state='Update available'
    printf 'Oh My Zsh · %s → %s\tomz\n' "${omz_current:0:8}" "${omz_remote:0:8}" >> "$work_dir/choices"
  fi
}
printf '\n bupd · Scan\n'
run_step 'Check Homebrew releases' quiet scan_brew
brew_count=$(wc -l < "$work_dir/brew-candidates" | tr -d ' ')
brew_casks=$(jq '.casks | length' "$work_dir/brew.json")
if (( brew_count > 0 )); then printf 'Homebrew · %s packages (%s casks)\tbrew\n' "$brew_count" "$brew_casks" >> "$work_dir/choices"; fi
run_step 'Check mise and Bun releases' quiet scan_tools
run_step 'Check Oh My Zsh' quiet scan_omz
choice_count=$(wc -l < "$work_dir/choices" | tr -d ' ')
manual_count=$(wc -l < "$work_dir/manual" | tr -d ' ')
printf '\n bupd · Review · %s available choices\n' "$choice_count"
[[ -s $work_dir/brew-candidates ]] || printf ' Homebrew: up to date\n'
[[ -s $work_dir/mise-candidates ]] || printf ' mise: up to date\n'
[[ -s $work_dir/bun-candidates ]] || printf ' Bun automatic updates: up to date\n'
printf ' Oh My Zsh: %s\n' "$omz_state"
if (( manual_count > 0 )); then while IFS= read -r line; do printf ' ! %s\n' "$line"; done < "$work_dir/manual"; fi
if (( brew_casks > 0 )); then printf ' Cask updates may close applications and request an administrator password.\n'; fi
{
  printf '\nHomebrew versions (required dependencies may also be updated):\n'
  awk -F '\t' '{printf "  %s: %s → %s\n", $1, $2, $3}' "$work_dir/brew-candidates"
  printf '\nAvailable update choices:\n'; cut -f 1 "$work_dir/choices"
} >> "$work_dir/details"
cat "$work_dir/details" >> "$run_log"
if [[ $check == yes ]]; then cat "$work_dir/details"; summary; exit 0; fi
if (( choice_count == 0 )); then printf ' Nothing to update automatically.\n'; summary; exit 0; fi
printf 'View versions and manual-review details\t@details\n' >> "$work_dir/choices"
while true; do
  # Gum accepts labels for preselection and returns the corresponding values.
  selected=''
  while IFS=$'\t' read -r label id; do
    if grep -Fxq "$id" "$work_dir/selected"; then selected+="${selected:+,}$label"; fi
  done < "$work_dir/choices"
  if ! gum choose --no-limit --label-delimiter $'\t' --selected "$selected" \
      --height 10 --cursor-prefix '[ ] ' --selected-prefix '[x] ' --unselected-prefix '[ ] ' \
      --header 'Select updates. Enter reviews choices; Esc cancels.' \
      < "$work_dir/choices" > "$work_dir/selection"; then
    printf ' Cancelled; no upgrades applied.\n'; exit 130
  fi
  sed '/^@details$/d; /^$/d' "$work_dir/selection" > "$work_dir/selected"
  if grep -qx '@details' "$work_dir/selection"; then gum pager --soft-wrap < "$work_dir/details" || exit 130; continue; fi
  break
done
total=$(wc -l < "$work_dir/selected" | tr -d ' ')
if (( total == 0 )); then printf ' No updates selected.\n'; summary; exit 0; fi
while IFS= read -r id; do
  if ! awk -F '\t' -v id="$id" '$2 == id { found=1 } END { exit !found }' "$work_dir/choices"; then
    printf 'Unrecognized update selection: %s; no upgrades applied.\n' "$id" >&2
    exit 1
  fi
done < "$work_dir/selected"
printf '\n Selected updates:\n'
while IFS=$'\t' read -r label id; do
  if grep -Fxq "$id" "$work_dir/selected"; then printf '  %s\n' "$label"; fi
done < "$work_dir/choices"
if ! gum confirm --default=false --affirmative 'Apply selected' --negative 'Cancel' "Apply these $total updates?" < "$input"; then
  printf ' Cancelled; no upgrades applied.\n'; exit 130
fi
printf '\nApproved update choices:\n' >> "$run_log"
cat "$work_dir/selected" >> "$run_log"
install_bun_package() {
  local name=$1 pinned=$2 latest=$3
  runtime exec -- bun add --global --exact "$name@$latest" || return
  candidate=$(mktemp "${manifest}.tmp.XXXXXX") || return
  awk -v old="$name@$pinned" -v new="$name@$latest" '$1 == old { $1 = new } { print }' "$manifest" > "$candidate" || return
  chmod "$(stat -f %Lp "$manifest")" "$candidate" || return
  mv "$candidate" "$manifest"
  candidate=''
}
printf '\n bupd · Apply · %s approved steps\n' "$total"
if grep -Fxq brew "$work_dir/selected"; then
  brew_packages=()
  while IFS=$'\t' read -r name _current _latest; do brew_packages+=("$name"); done < "$work_dir/brew-candidates"
  display=quiet
  if (( brew_casks > 0 )); then display=terminal; printf ' Homebrew casks use the native terminal for application and password prompts.\n'; fi
  run_step "Update Homebrew ($brew_count packages)" "$display" env HOMEBREW_NO_AUTO_UPDATE=1 brew upgrade --no-ask --quiet "${brew_packages[@]}"
  completed=$((completed + 1))
fi
if grep -Fxq omz "$work_dir/selected"; then
  run_step 'Update Oh My Zsh' quiet zsh -f "$omz_script"
  completed=$((completed + 1))
fi
while IFS=$'\t' read -r name current latest mode; do
  grep -Fxq "mise:$name" "$work_dir/selected" || continue
  args=(upgrade --yes); [[ $mode != bump ]] || args+=(--bump)
  run_step "Update mise $name ($current → $latest)" quiet runtime "${args[@]}" "$name"
  completed=$((completed + 1))
done < "$work_dir/mise-candidates"
while IFS=$'\t' read -r name pinned latest; do
  grep -Fxq "bun:$name" "$work_dir/selected" || continue
  run_step "Update Bun $name ($pinned → $latest)" quiet install_bun_package "$name" "$pinned" "$latest"
  completed=$((completed + 1))
done < "$work_dir/bun-candidates"
printf ' ✓ Complete · 100%%\n'
summary
# The zsh wrapper uses this marker to reload only after an applied update.
if [[ -n ${BUPD_RESULT_FILE:-} ]]; then printf 'updated\n' > "$BUPD_RESULT_FILE"; fi
