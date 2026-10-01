#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'HELP'
Usage: bupd [--check] [--verbose] [--help]

Scan Homebrew, Oh My Zsh, mise runtimes, and pinned Bun-global packages.
Answer y/n for each available update, then confirm before applying them.

  --check    Show available updates and manual-review details; apply none.
  --verbose  Stream package-manager output instead of the quiet status line.
  --help     Show this help.

Scanning refreshes release metadata and package-manager caches.
Detailed logs are saved under ${XDG_STATE_HOME:-~/.local/state}/bupd.
Set NO_COLOR=1 for plain output. Held packages include review commands.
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
  printf 'bupd needs Gum for its prompts. Install it with: brew install gum\n' >&2
  exit 1
fi
# Gum owns the palette; redirected output and NO_COLOR stay plain.
styled=no
if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]] && command -v gum >/dev/null; then styled=yes; fi
accent='#C4A7E7'
active='#7BDFF2'
success='#A3E0B5'
warning='#F6C177'
failure='#EB6F92'
muted='#908CAA'
text_color='#E0DEF4'
say() {
  local foreground=$1
  shift
  if [[ $styled == yes ]]; then
    CLICOLOR_FORCE=1 gum style --foreground "$foreground" -- "$@"
  else
    printf '%s\n' "$@"
  fi
}
section() { printf '\n'; say "$accent" " bupd · $1"; }
confirm_style=(--prompt.foreground '' --selected.foreground '' --selected.background ''
  --unselected.foreground '' --unselected.background '')
if [[ $styled == yes ]]; then
  confirm_style=(--prompt.foreground "$accent" --selected.foreground '#191724'
    --selected.background "$active" --unselected.foreground "$text_color" --unselected.background '')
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
for file in choices selected mise-candidates bun-candidates manual manual-commands manual-details details; do : > "$work_dir/$file"; done
started=$SECONDS
completed=0
total=0
step_number=0
manual_count=0
notes_count=0
apply_started=''
omz_state='Unavailable'
omz_root=${ZSH:-$HOME/.oh-my-zsh}
omz_script=$omz_root/tools/upgrade.sh
input=/dev/tty
[[ $check == no ]] || input=/dev/null

# One writer owns the quiet line; child output goes to a private log.
# The bar counts approved operations. Elapsed time is a separate measure.
status_line() {
  local step_started=$1 cells=0 percent=0 bar='' i width line
  width=$(stty size < /dev/tty 2>/dev/null) || width='0 80'
  width=${width##* }
  if (( total == 0 )); then
    printf -v line '   Scan · %ss elapsed' "$((SECONDS - step_started))"
  elif (( width < 65 )); then
    printf -v line '   Step %s/%s · %ss elapsed' "$((completed + 1))" "$total" "$((SECONDS - step_started))"
  else
    cells=$((20 * completed / total)); percent=$((100 * completed / total))
    for ((i=0; i<20; i++)); do
      if (( i < cells )); then bar+='█'; else bar+='░'; fi
    done
    printf -v line ' [%s] %3d%% · step %s/%s · %ss elapsed' \
      "$bar" "$percent" "$((completed + 1))" "$total" "$((SECONDS - step_started))"
  fi
  printf '\r\033[K%s' "$(say "$active" "$line")"
}
summary() {
  local failed=${1:-0} pending=$((total - completed)) counts='' skipped=$((choice_count - total)) line color=$accent
  pending=$((pending - failed))
  if [[ -n $apply_started ]]; then
    printf -v line ' bupd · %s/%s approved steps completed · %ss apply · %ss total' \
      "$completed" "$total" "$((SECONDS - apply_started))" "$((SECONDS - started))"
    color=$success
    (( failed == 0 )) || color=$failure
  else
    printf -v line ' bupd · No updates applied · %ss total' "$((SECONDS - started))"
  fi
  printf '\n'; say "$color" "$line"
  (( skipped == 0 )) || counts+="Skipped: $skipped · "
  (( failed == 0 )) || counts+="Failed: $failed · "
  (( pending == 0 )) || counts+="Pending: $pending · "
  (( manual_count == 0 )) || counts+="Manual review: $manual_count · "
  (( notes_count == 0 )) || counts+="Notes: $notes_count · "
  [[ -z $counts ]] || say "$warning" " ${counts% · }"
  if ! cmp -s "$manifest" "$work_dir/manifest"; then say "$text_color" " Updated tracked pins: $manifest"; fi
  say "$muted" " Details: $run_log"
}
show_notes() {
  # Keep bounded warning/caveat blocks; routine manager output stays in the log.
  # Unknown formats still have their complete output in run.log.
  awk '
    { lower = tolower($0) }
    lower ~ /warning:|error:|(^|[[:space:]])warn([[:space:]:]|$)|caveats|shadowed|not trusted|blocked/ { active = 1 }
    /^==>/ && lower !~ /caveats/ { active = 0 }
    /^(Removing:|installed |Resolving |Resolved,|Saved lockfile|[0-9]+ packages installed)/ { active = 0 }
    active {
      if (printed < 24) { print "   " $0; printed++ }
      else clipped = 1
    }
    END { if (clipped) print "   More notes are available in the log." }
  ' "$1"
}
run_step() {
  local label=$1 display=$2 step_started=$SECONDS result=0 step_log
  shift 2
  step_number=$((step_number + 1)); step_log=$log_dir/step-$step_number.log
  printf '\n--- %s ---\n' "$label" >> "$run_log"
  say "$active" " ▸ $label"
  if [[ $verbose == yes || $display == terminal ]]; then
    # Keep shell functions in this process; finish tee before reading logs.
    mkfifo "$work_dir/output"
    tee "$step_log" < "$work_dir/output" & reader=$!
    "$@" < "$input" > "$work_dir/output" 2>&1 || result=$?
    wait "$reader" || true
    reader=''
    rm "$work_dir/output"
  else
    if [[ -t 1 ]]; then
      status_line "$step_started"
      (
        sleeper=''
        trap '[[ -z $sleeper ]] || kill "$sleeper" 2>/dev/null; exit 0' TERM INT
        while true; do
          sleep 1 & sleeper=$!
          wait "$sleeper" || exit 0
          status_line "$step_started"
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
    say "$failure" " ✗ FAILED: $label (exit $result, $((SECONDS - step_started))s)"
    if [[ $verbose == no && $display != terminal ]]; then tail -n 30 "$step_log"; fi
    if (( total > 0 )); then summary 1; else say "$muted" " Details: $run_log"; fi
    exit "$result"
  fi
  say "$success" " ✓ $label · $((SECONDS - step_started))s"
  if grep -Eiq 'warning:|error:|(^|[[:space:]])warn([[:space:]:]|$)|caveats|shadowed|not trusted|blocked' "$step_log"; then
    notes_count=$((notes_count + 1))
    if [[ $verbose == no && $display != terminal ]]; then
      say "$warning" ' Package-manager notes (full output in log):'
      say "$warning" "$(show_notes "$step_log")"
    fi
  fi
}

# Home-wide updates retain manager and channel ownership. Prevent implicit
# installs/self-updates; earlier scheduled mise maintenance may still run.
runtime() { MISE_AUTO_INSTALL=false MISE_AUTO_UPDATE=false mise -C "$HOME" "$@"; }
manual_review_commands() {
  local name=$1 pinned=$2 package_dir metadata_command files_command
  package_dir=${BUN_GLOBAL_INSTALL_DIR:-${BUN_INSTALL:-$HOME/.bun}/install/global}/node_modules/$name
  # %q produces copyable shell arguments, including spaces and metacharacters.
  printf -v metadata_command 'npm view %q scripts repository.url dist.tarball' "$name@$pinned"
  printf -v files_command 'less -- %q' "$package_dir/package.json"
  if [[ -f $package_dir/postinstall.mjs ]]; then
    printf -v files_command '%s %q' "$files_command" "$package_dir/postinstall.mjs"
  fi
  printf '   %s\n   %s\n' "$metadata_command" "$files_command"
}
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
      printf '  %s:\n' "$name" >> "$work_dir/manual-commands"
      manual_review_commands "$name" "$pinned" >> "$work_dir/manual-commands"
      printf '\n%s (%s): manual postinstall review; registry tags:\n' "$name" "$pinned" >> "$work_dir/manual-details"
      runtime exec -- npm view "$name" dist-tags >> "$work_dir/manual-details" || return
      printf 'Review the exact version and its lifecycle scripts before installing.\n' >> "$work_dir/manual-details"
      manual_review_commands "$name" "$pinned" >> "$work_dir/manual-details"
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
  jq -r '[.formulae[] | [.full_name // .name, (.installed_versions | join(", ")), .current_version, "formula"]],
    [.casks[] | [.full_token // .token // .name, (.installed_versions | join(", ")), .current_version, "cask"]] |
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
printf '\n'
if [[ $styled == yes ]]; then
  CLICOLOR_FORCE=1 gum style --border rounded --border-foreground "$accent" --foreground "$accent" \
    --padding '0 2' --bold -- 'bupd · Fresh tools, fresh start'
else
  printf ' bupd · Fresh tools, fresh start\n'
fi
section 'Scan'
run_step 'Check Homebrew releases' quiet scan_brew
brew_count=$(wc -l < "$work_dir/brew-candidates" | tr -d ' ')
brew_casks=$(jq '.casks | length' "$work_dir/brew.json")
while IFS=$'\t' read -r name current latest kind; do
  printf 'Homebrew %s · %s · %s → %s\tbrew:%s:%s\n' "$kind" "$name" "$current" "$latest" "$kind" "$name" >> "$work_dir/choices"
done < "$work_dir/brew-candidates"
run_step 'Check mise and Bun releases' quiet scan_tools
run_step 'Check Oh My Zsh' quiet scan_omz
choice_count=$(wc -l < "$work_dir/choices" | tr -d ' ')
manual_count=$(wc -l < "$work_dir/manual" | tr -d ' ')
section "Review · $choice_count available updates"
[[ -s $work_dir/brew-candidates ]] || say "$success" ' ✓ Homebrew: up to date'
[[ -s $work_dir/mise-candidates ]] || say "$success" ' ✓ mise: up to date'
[[ -s $work_dir/bun-candidates ]] || say "$success" ' ✓ Bun automatic updates: up to date'
say "$text_color" " Oh My Zsh: $omz_state"
if (( manual_count > 0 )); then
  printf '\n'; say "$warning" ' ! Held for manual review'
  while IFS= read -r line; do say "$warning" "   $line"; done < "$work_dir/manual"
  say "$text_color" ' These packages run postinstall code. Start with these read-only checks:'
  say "$muted" "$(cat "$work_dir/manual-commands")"
  say "$muted" " Full review / apply steps: $repo_root/STOWED/npm/readme.md"
fi
if (( brew_count > 0 )); then say "$muted" ' Homebrew may also update required dependencies.'; fi
if (( brew_casks > 0 )); then say "$warning" ' Cask updates may close applications and request an administrator password.'; fi
{
  printf '\nAvailable updates:\n'; cut -f 1 "$work_dir/choices"
  cat "$work_dir/manual-details"
  if (( manual_count > 0 )); then printf 'Full review / apply steps: %s/STOWED/npm/readme.md\n' "$repo_root"; fi
} >> "$work_dir/details"
cat "$work_dir/details" >> "$run_log"
if [[ $check == yes ]]; then say "$text_color" "$(cat "$work_dir/details")"; summary; exit 0; fi
if (( choice_count == 0 )); then say "$success" ' ✓ Automatic updates are all caught up.'; summary; exit 0; fi
printf '\n'; say "$muted" ' y = select · n / Enter / Esc = skip · Ctrl+C = cancel run'
choice_number=0
while IFS=$'\t' read -r label id; do
  choice_number=$((choice_number + 1))
  answer=0
  gum confirm "${confirm_style[@]}" --default=false --no-show-help --affirmative 'Yes' --negative 'No' \
    "[$choice_number/$choice_count] Update $label?" < "$input" || answer=$?
  case "$answer" in
    0) printf '%s\n' "$id" >> "$work_dir/selected"; say "$success" " + Selected: $label" ;;
    1) say "$muted" " - Skipped: $label" ;;
    130) say "$warning" ' Cancelled; no upgrades applied.'; exit 130 ;;
    *) printf ' Update prompt failed (exit %s); no upgrades applied.\n' "$answer" >&2; exit "$answer" ;;
  esac
done < "$work_dir/choices"
total=$(wc -l < "$work_dir/selected" | tr -d ' ')
if (( total == 0 )); then summary; exit 0; fi
printf '\n'; say "$accent" ' Selected updates:'
while IFS=$'\t' read -r label id; do
  if grep -Fxq "$id" "$work_dir/selected"; then say "$text_color" "  $label"; fi
done < "$work_dir/choices"
if ! gum confirm "${confirm_style[@]}" --default=false --affirmative 'Apply selected' --negative 'Cancel' "Apply these $total selected updates?" < "$input"; then
  say "$warning" ' Cancelled; no upgrades applied.'; exit 130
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
section "Apply · $total approved steps"
apply_started=$SECONDS
while IFS=$'\t' read -r name current latest kind; do
  grep -Fxq "brew:$kind:$name" "$work_dir/selected" || continue
  display=quiet
  if [[ $kind == cask ]]; then display=terminal; say "$warning" ' This cask uses the native terminal for application and password prompts.'; fi
  run_step "Homebrew $kind · $name ($current → $latest)" "$display" \
    env HOMEBREW_NO_AUTO_UPDATE=1 brew upgrade --no-ask --quiet "--$kind" "$name"
  completed=$((completed + 1))
done < "$work_dir/brew-candidates"
if grep -Fxq omz "$work_dir/selected"; then
  run_step 'Oh My Zsh' quiet zsh -f "$omz_script"
  completed=$((completed + 1))
fi
while IFS=$'\t' read -r name current latest mode; do
  grep -Fxq "mise:$name" "$work_dir/selected" || continue
  args=(upgrade --yes); [[ $mode != bump ]] || args+=(--bump)
  run_step "mise · $name ($current → $latest)" quiet runtime "${args[@]}" "$name"
  completed=$((completed + 1))
done < "$work_dir/mise-candidates"
while IFS=$'\t' read -r name pinned latest; do
  grep -Fxq "bun:$name" "$work_dir/selected" || continue
  run_step "Bun · $name ($pinned → $latest)" quiet install_bun_package "$name" "$pinned" "$latest"
  completed=$((completed + 1))
done < "$work_dir/bun-candidates"
say "$success" ' ✓ Complete · 100% · Tools refreshed. Back to building.'
summary
# The zsh wrapper uses this marker to reload only after an applied update.
if [[ -n ${BUPD_RESULT_FILE:-} ]]; then printf 'updated\n' > "$BUPD_RESULT_FILE"; fi
