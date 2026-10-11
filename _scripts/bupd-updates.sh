#!/usr/bin/env bash
# bupd: parallel scan board, one review table, one checklist, one
# confirmation, live apply lines, and a summary card.
set -euo pipefail

usage() {
  cat <<'HELP'
Usage: bupd [--check] [--verbose] [--demo] [--help]

Scan Homebrew, Oh My Zsh, mise runtimes, and pinned Bun-global packages,
review every available update in one table, tick the ones to apply in a
checklist, confirm once, and watch them run.

  --check    Scan and print the review table; apply none.
  --verbose  Stream package-manager output while applying.
  --demo     Use built-in sample data and simulated steps; changes nothing.
  --help     Show this help.

Checklist keys: ↑/↓ move · x or tab toggle · a toggle all · enter apply · esc cancel.
Casks start unticked because they can close apps and ask for a password.
Detailed logs are saved under ${XDG_STATE_HOME:-~/.local/state}/bupd.
Set NO_COLOR=1 for plain output. Held packages include review commands.
HELP
}
check=no
verbose=no
demo=no
for arg in "$@"; do
  case "$arg" in
    --check) check=yes ;;
    --verbose) verbose=yes ;;
    --demo) demo=yes ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$arg" >&2; usage >&2; exit 2 ;;
  esac
done
if [[ $check == no && ( ! -t 0 || ! -t 1 ) ]]; then
  printf 'bupd needs an interactive terminal. Use --check to scan without prompts.\n' >&2
  exit 1
fi
required=(jq)
[[ $demo == yes ]] || required+=(brew mise zsh git)
for tool in "${required[@]}"; do
  command -v "$tool" >/dev/null || { printf 'Missing required command: %s\n' "$tool" >&2; exit 1; }
done
if [[ $check == no ]] && ! command -v gum >/dev/null; then
  printf 'bupd needs Gum for its prompts. Install it with: brew install gum\n' >&2
  exit 1
fi

# --- Palette and output helpers ---------------------------------------------
styled=no
if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]] && command -v gum >/dev/null; then styled=yes; fi
accent='#C4A7E7'
active='#7BDFF2'
success='#A3E0B5'
warning='#F6C177'
failure='#EB6F92'
muted='#908CAA'
text_color='#E0DEF4'
base='#191724'
# Plain ANSI truecolor keeps the 10 Hz live lines cheap; Gum draws the boxes.
say() {
  local hex=${1#\#} line
  shift
  for line in "$@"; do
    if [[ $styled == yes ]]; then
      printf '\033[38;2;%d;%d;%dm%s\033[0m\n' "0x${hex:0:2}" "0x${hex:2:2}" "0x${hex:4:2}" "$line"
    else
      printf '%s\n' "$line"
    fi
  done
}
# A bordered card; plain mode prints the title and indented body.
card() {
  local color=$1 title=$2
  shift 2
  if [[ $styled == yes ]]; then
    CLICOLOR_FORCE=1 gum style --border rounded --border-foreground "$color" --padding '0 1' --margin '0 1' \
      -- "$(CLICOLOR_FORCE=1 gum style --bold --foreground "$color" -- "$title")" "$@"
  else
    printf ' %s\n' "$title"; printf '   %s\n' "$@"
  fi
}
# Section rule: "── Scan ─────────── 3 sources"
section() {
  local title=$1 meta=${2:-} width rule='' fill i
  width=$(stty size 2>/dev/null < /dev/tty) || width='0 80'
  width=${width##* }; (( width <= 100 )) || width=100
  fill=$((width - ${#title} - ${#meta} - 8)); (( fill > 3 )) || fill=3
  for ((i=0; i<fill; i++)); do rule+='─'; done
  printf '\n'
  if [[ $styled == yes ]]; then
    printf ' %s %s %s %s\n' "$(say "$muted" '──')" "$(CLICOLOR_FORCE=1 gum style --bold --foreground "$accent" -- "$title")" \
      "$(say "$muted" "$rule")" "$(say "$muted" "$meta")"
  else
    printf ' -- %s -- %s\n' "$title" "$meta"
  fi
}
# Tab-separated rows with a header line.
table() {
  if [[ $styled == yes ]]; then
    CLICOLOR_FORCE=1 gum table --print -s $'\t' --border rounded --border.foreground "$muted" \
      --header.foreground "$accent" --cell.foreground "$text_color" < "$1" | sed 's/^/ /'
  else
    column -t -s $'\t' < "$1" | sed 's/^/   /'
  fi
}
duration() {
  local s=$1
  if (( s >= 60 )); then printf '%dm %02ds' "$((s / 60))" "$((s % 60))"; else printf '%ds' "$s"; fi
}
# Classify a version change by the first differing dotted component.
bump_kind() {
  local old=${1%%[-+_ ,]*} new=${2%%[-+_ ,]*} a b i
  IFS=. read -r -a a <<< "$old"; IFS=. read -r -a b <<< "$new"
  for i in 0 1 2; do
    [[ ${a[i]:-0} == "${b[i]:-0}" ]] && continue
    [[ ${a[i]:-} =~ ^[0-9]+$ && ${b[i]:-} =~ ^[0-9]+$ ]] || { printf 'change'; return; }
    case $i in 0) printf 'major' ;; 1) printf 'minor' ;; 2) printf 'patch' ;; esac
    return
  done
  printf 'build'
}

# --- Run state ----------------------------------------------------------------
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
scan_pids=()
stop_ticker() {
  if [[ -n $ticker ]]; then
    kill "$ticker" 2>/dev/null || true
    wait "$ticker" 2>/dev/null || true
    ticker=''
  fi
}
cleanup() {
  stop_ticker
  (( ${#scan_pids[@]} == 0 )) || kill "${scan_pids[@]}" 2>/dev/null || true
  [[ -z $reader ]] || kill "$reader" 2>/dev/null || true
  [[ -z $candidate ]] || rm -f -- "$candidate"
  [[ ! -t 1 ]] || printf '\033[?25h'
  rm -rf -- "$work_dir"
}
trap cleanup EXIT
trap 'stop_ticker; printf "\n"; say "$warning" " Cancelled. Details: $run_log"; exit 130' INT
trap 'exit 143' TERM
if [[ -f $manifest ]]; then cp -p "$manifest" "$work_dir/manifest"; else : > "$work_dir/manifest"; fi
for file in rows selected brew-candidates mise-candidates bun-candidates manual manual-commands manual-details \
  choices-mise choices-bun choices-omz note-keys; do : > "$work_dir/$file"; done
started=$SECONDS
scan_seconds=0
apply_started=''
completed=0
failed=0
total=0
step_number=0
manual_count=0
notes_count=0
omz_state='Unavailable'
omz_root=${ZSH:-$HOME/.oh-my-zsh}
omz_script=$omz_root/tools/upgrade.sh
input=/dev/tty
[[ $check == no ]] || input=/dev/null

# --- Package-manager adapters (same behaviour as bupd-updates.sh) -------------
runtime() { MISE_AUTO_INSTALL=false MISE_AUTO_UPDATE=false mise -C "$HOME" "$@"; }
manual_review_commands() {
  local name=$1 pinned=$2 package_dir metadata_command files_command
  package_dir=${BUN_GLOBAL_INSTALL_DIR:-${BUN_INSTALL:-$HOME/.bun}/install/global}/node_modules/$name
  printf -v metadata_command 'npm view %q scripts repository.url dist.tarball' "$name@$pinned"
  printf -v files_command 'less -- %q' "$package_dir/package.json"
  if [[ -f $package_dir/postinstall.mjs ]]; then
    printf -v files_command '%s %q' "$files_command" "$package_dir/postinstall.mjs"
  fi
  printf '%s\n%s\n' "$metadata_command" "$files_command"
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
    note='bumps pin'; [[ $mode == bump ]] || note="keeps $requested"
    printf 'mise\t%s\t%s\t%s\t%s\tmise:%s\n' "$name" "$current" "$latest" "$note" "$name" >> "$work_dir/choices-mise"
  done < "$work_dir/mise-outdated"
  while read -r package trust_mode extra || [[ -n ${package:-} ]]; do
    [[ -z ${package:-} || $package == \#* ]] && continue
    name=${package%@*}; pinned=${package##*@}
    if [[ -n ${extra:-} || $name == "$package" || -z $pinned ||
          ( -n ${trust_mode:-} && $trust_mode != trust ) ]]; then
      printf 'Invalid Bun global manifest entry: %s\n' "$package" >&2; return 1
    fi
    if [[ ${trust_mode:-} == trust ]]; then
      # Hold a trusted package only when no registry tag points at its pin.
      runtime exec -- npm view "$name" dist-tags --json > "$work_dir/tags.json" || return
      jq -e --arg pinned "$pinned" 'any(.[]; . == $pinned)' "$work_dir/tags.json" > /dev/null && continue
      tags=$(jq -r 'to_entries | map("\(.key) \(.value)") | join(", ")' "$work_dir/tags.json") || return
      printf '%s\t%s\t%s\n' "$name" "$pinned" "$tags" >> "$work_dir/manual"
      manual_review_commands "$name" "$pinned" >> "$work_dir/manual-commands"
      printf '\n%s (%s): manual postinstall review; registry tags:\n' "$name" "$pinned" >> "$work_dir/manual-details"
      printf '%s\n' "$tags" >> "$work_dir/manual-details"
      printf 'Review the exact version and its lifecycle scripts before installing.\n' >> "$work_dir/manual-details"
      manual_review_commands "$name" "$pinned" | sed 's/^/   /' >> "$work_dir/manual-details"
      continue
    fi
    latest=$(runtime exec -- npm view "$name" version) || return
    [[ $latest == "$pinned" ]] && continue
    printf '%s\t%s\t%s\n' "$name" "$pinned" "$latest" >> "$work_dir/bun-candidates"
    printf 'bun\t%s\t%s\t%s\tsaves pin\tbun:%s\n' "$name" "$pinned" "$latest" "$name" >> "$work_dir/choices-bun"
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
  [[ -f $omz_script ]] || { echo 'Unavailable' > "$work_dir/omz-state"; return 0; }
  git -C "$omz_root" fetch --quiet origin || return
  omz_branch=$(git -C "$omz_root" symbolic-ref --quiet --short HEAD) || return
  omz_remote=$(git -C "$omz_root" rev-parse --verify "refs/remotes/origin/$omz_branch") || return
  omz_current=$(git -C "$omz_root" rev-parse HEAD) || return
  if git -C "$omz_root" merge-base --is-ancestor "$omz_remote" HEAD; then echo 'Up to date' > "$work_dir/omz-state"
  else
    echo 'Update available' > "$work_dir/omz-state"
    printf 'omz\toh-my-zsh\t%s\t%s\tgit pull\tomz\n' "${omz_current:0:8}" "${omz_remote:0:8}" >> "$work_dir/choices-omz"
  fi
}
install_bun_package() {
  local name=$1 pinned=$2 latest=$3
  runtime exec -- bun add --global --exact "$name@$latest" || return
  candidate=$(mktemp "${manifest}.tmp.XXXXXX") || return
  awk -v old="$name@$pinned" -v new="$name@$latest" '$1 == old { $1 = new } { print }' "$manifest" > "$candidate" || return
  chmod "$(stat -f %Lp "$manifest")" "$candidate" || return
  mv "$candidate" "$manifest"
  candidate=''
}

# Demo adapters: realistic shapes and timings, no package-manager calls.
if [[ $demo == yes ]]; then
  scan_brew() {
    sleep 3
    printf '%s\t%s\t%s\t%s\n' gh 2.80.0 2.81.0 formula  ripgrep 14.1.1 15.0.0 formula \
      git 2.51.0 2.51.1 formula  node 24.9.0 24.10.0 formula  ghostty 1.2.0 1.2.1 cask > "$work_dir/brew-candidates"
    echo '{"casks":[{}]}' > "$work_dir/brew.json"
    echo 'Warning: demo catalogue is synthetic'
  }
  scan_tools() {
    sleep 2
    printf 'mise\tbun\t1.2.22\t1.3.0\tbumps pin\tmise:bun\n' > "$work_dir/choices-mise"
    printf 'mise\tnode\t24.9.0\t24.10.0\tkeeps lts\tmise:node\n' >> "$work_dir/choices-mise"
    printf 'bun\t@mermaid-js/mermaid-cli\t11.11.0\t11.12.0\tsaves pin\tbun:@mermaid-js/mermaid-cli\n' > "$work_dir/choices-bun"
    printf '@opencode-ai/cli\t0.0.0-beta-18684\tbeta 0.0.0-beta-18702\n' > "$work_dir/manual"
    printf 'npm view @opencode-ai/cli@0.0.0-beta-18684 scripts repository.url dist.tarball\n' > "$work_dir/manual-commands"
  }
  scan_omz() {
    sleep 1
    echo 'Update available' > "$work_dir/omz-state"
    printf 'omz\toh-my-zsh\tabcdef12\tfedcba98\tgit pull\tomz\n' > "$work_dir/choices-omz"
  }
  demo_step() { sleep "$(( (RANDOM % 3) + 1 ))"; echo "simulated: $*"; [[ ${BUPD_DEMO_FAIL:-} != "$1" ]]; }
fi

# --- Scan board: all sources in parallel, one live line each ------------------
scan_names=(brew tools omz)
scan_labels=('Homebrew catalogue' 'mise runtimes + Bun pins' 'Oh My Zsh')
draw_board() {
  local frame=$1 final=${2:-no} i name label state elapsed icon color detail line
  local spin=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  for i in 0 1 2; do
    name=${scan_names[i]}; label=${scan_labels[i]}
    elapsed=$(( $(cat "$work_dir/scan-$name.end" 2>/dev/null || echo "$SECONDS") - scan_started ))
    if [[ -f $work_dir/scan-$name.rc ]]; then
      state=$(cat "$work_dir/scan-$name.rc")
      if [[ $state == 0 ]]; then icon='✓'; color=$success; detail="done · $(duration "$elapsed")"
      else icon='✗'; color=$failure; detail="failed (exit $state) · $(duration "$elapsed")"; fi
    else
      icon=${spin[frame % 10]}; color=$active; detail="checking · $(duration "$elapsed")"
    fi
    printf -v line '   %s  %-26s %s' "$icon" "$label" "$detail"
    if [[ -t 1 ]]; then printf '\r\033[K'; fi
    say "$color" "$line"
  done
  [[ $final == yes ]] || printf '\033[3A'
}
run_scans() {
  local i name pid frame=0 pending
  scan_started=$SECONDS
  for i in 0 1 2; do
    (
      job=${scan_names[i]}  # scan functions reuse the global name variable
      rc=0
      "scan_$job" > "$log_dir/scan-$job.log" 2>&1 < /dev/null || rc=$?
      echo "$SECONDS" > "$work_dir/scan-$job.end"
      # Publish the exit code atomically; its presence marks the scan done.
      echo "$rc" > "$work_dir/scan-$job.rc.tmp" && mv "$work_dir/scan-$job.rc.tmp" "$work_dir/scan-$job.rc"
    ) &
    scan_pids+=("$!")
  done
  # The board polls result files; the waits below only reap the jobs.
  [[ ! -t 1 ]] || printf '\033[?25l'
  while true; do
    pending=0
    for name in "${scan_names[@]}"; do [[ -f $work_dir/scan-$name.rc ]] || pending=1; done
    (( pending )) || break
    [[ ! -t 1 ]] || draw_board "$frame"
    frame=$((frame + 1)); sleep 0.1
  done
  draw_board "$frame" yes
  [[ ! -t 1 ]] || printf '\033[?25h'
  for pid in "${scan_pids[@]}"; do wait "$pid" 2>/dev/null || true; done
  scan_pids=()
  scan_seconds=$((SECONDS - scan_started))
  local rc
  for i in 0 1 2; do
    name=${scan_names[i]}
    printf '\n--- scan %s ---\n' "$name" >> "$run_log"; cat "$log_dir/scan-$name.log" >> "$run_log"
    rc=$(cat "$work_dir/scan-$name.rc")
    if [[ $rc != 0 ]]; then
      printf '\n'; say "$failure" " ✗ Scan failed: ${scan_labels[i]} (exit $rc). Last output:"
      tail -n 20 "$log_dir/scan-$name.log" | sed 's/^/   /'
      say "$muted" " Details: $run_log"
      exit "$rc"
    fi
  done
}

# --- Header -------------------------------------------------------------------
mode='interactive'
[[ $check == no ]] || mode='check only · applies nothing'
[[ $demo == no ]] || mode="demo · simulated data"
printf '\n'
if [[ $styled == yes ]]; then
  CLICOLOR_FORCE=1 gum style --border rounded --border-foreground "$accent" --padding '0 2' --margin '0 1' -- \
    "$(CLICOLOR_FORCE=1 gum style --bold --foreground "$accent" -- 'bupd · fresh tools, fresh start')" \
    "$(say "$muted" 'Homebrew · Oh My Zsh · mise · Bun')" "$(say "$muted" "$mode")"
else
  printf ' bupd · fresh tools, fresh start (%s)\n' "$mode"
fi

section 'Scan' '3 sources in parallel'
run_scans
omz_state=$(cat "$work_dir/omz-state" 2>/dev/null || echo "$omz_state")

# Merge every source into one row file: source, name, current, latest, note, id.
while IFS=$'\t' read -r name current latest kind; do
  note=$kind; [[ $kind != cask ]] || note='cask · may need password'
  printf 'brew\t%s\t%s\t%s\t%s\tbrew:%s:%s\n' "$name" "${current//, / }" "$latest" "$note" "$kind" "$name" >> "$work_dir/rows"
done < "$work_dir/brew-candidates"
cat "$work_dir/choices-omz" "$work_dir/choices-mise" "$work_dir/choices-bun" >> "$work_dir/rows"
choice_count=$(wc -l < "$work_dir/rows" | tr -d ' ')
manual_count=$(wc -l < "$work_dir/manual" | tr -d ' ')

# --- Review: one table that stays in scrollback -------------------------------
count_source() { awk -F'\t' -v s="$1" '$1 == s' "$work_dir/rows" | wc -l | tr -d ' '; }
section 'Review' "$choice_count updates · $manual_count held"
if (( choice_count > 0 )); then
  {
    printf 'Source\tPackage\tInstalled\tAvailable\tChange\tNotes\n'
    while IFS=$'\t' read -r src name current latest note id; do
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$src" "$name" "$current" "$latest" "$(bump_kind "$current" "$latest")" "$note"
    done < "$work_dir/rows"
  } > "$work_dir/table"
  table "$work_dir/table"
fi
status=''
for src in brew omz mise bun; do
  n=$(count_source "$src")
  if (( n == 0 )); then status+="✓ $src   "; else status+="● $src $n   "; fi
done
say "$muted" "   ${status%   }"
if (( manual_count > 0 )); then
  held=()
  while IFS=$'\t' read -r name pinned tags; do held+=("$name @ $pinned → $tags"); done < "$work_dir/manual"
  printf '\n'
  card "$warning" "⚑ New release held for postinstall review" "${held[@]}"
  say "$text_color" '   These releases run postinstall code. Review the exact version before installing; start with:'
  while IFS= read -r line; do say "$muted" "     $line"; done < "$work_dir/manual-commands"
  say "$muted" "   Full review / apply steps: STOWED/npm/readme.md"
fi
{ printf '\nAvailable updates:\n'; cut -f 1-5 "$work_dir/rows"; cat "$work_dir/manual-details"; } >> "$run_log"

summary() {
  local lines=() color=$success title
  if [[ -n $apply_started ]]; then
    title="bupd · $completed of $total applied"
    (( failed == 0 )) || { color=$failure; title+=" · $failed failed"; }
  else
    title='bupd · no updates applied'; color=$accent
  fi
  lines+=("$(say "$text_color" "Scan $(duration "$scan_seconds") · Apply $(duration "$(( apply_started ? SECONDS - apply_started : 0 ))") · Total $(duration "$((SECONDS - started))")")")
  local skipped=$((choice_count - total)) pending=$((total - completed - failed)) counts=''
  if [[ $check == yes ]]; then counts+="● $choice_count available   "
  elif (( skipped > 0 )); then counts+="⊘ $skipped skipped   "; fi
  (( pending <= 0 )) || counts+="… $pending not run   "
  (( manual_count == 0 )) || counts+="⚑ $manual_count held   "
  (( notes_count == 0 )) || counts+="! $notes_count with notes   "
  [[ -z $counts ]] || lines+=("$(say "$warning" "${counts%   }")")
  if [[ -f $manifest ]] && ! cmp -s "$manifest" "$work_dir/manifest"; then lines+=("$(say "$text_color" "Pins updated: ${manifest#"$repo_root"/}")"); fi
  printf '\n'; card "$color" "$title" "${lines[@]}"
  say "$muted" "   Log: $run_log"
}
if [[ $check == yes ]]; then
  if (( manual_count > 0 )); then
    cat "$work_dir/manual-details"
  fi
  summary; exit 0
fi
if (( choice_count == 0 )); then printf '\n'; say "$success" ' ✓ Everything is current. Nothing to do.'; summary; exit 0; fi

# --- Choose: one checklist, sensible defaults ---------------------------------
section 'Choose' 'x toggles · a toggles all · enter continues'
preselected=()
w_name=7
while IFS=$'\t' read -r src name current latest note id; do (( ${#name} <= w_name )) || w_name=${#name}; done < "$work_dir/rows"
(( w_name <= 32 )) || w_name=32
: > "$work_dir/options"
while IFS=$'\t' read -r src name current latest note id; do
  printf -v label '%-4s  %-*s  %s → %s  · %s · %s' "$src" "$w_name" "$name" "$current" "$latest" "$(bump_kind "$current" "$latest")" "$note"
  printf '%s\t%s\n' "$label" "$id" >> "$work_dir/options"
  [[ $note == cask* ]] || preselected+=("$label")
done < "$work_dir/rows"
selected_csv=$(IFS=,; printf '%s' "${preselected[*]:-}")
height=$(( choice_count + 1 )); (( height <= 18 )) || height=18
choose_rc=0
gum choose --no-limit --height "$height" --label-delimiter $'\t' \
  --header "Tick the updates to apply ($choice_count available; casks start unticked)" \
  --selected "$selected_csv" --cursor '❯ ' --selected-prefix '◉ ' --unselected-prefix '○ ' --cursor-prefix '○ ' \
  --header.foreground "$accent" --cursor.foreground "$active" --selected.foreground "$success" --item.foreground "$text_color" \
  < "$work_dir/options" > "$work_dir/selected" 2>/dev/tty || choose_rc=$?
case $choose_rc in
  0) ;;
  1|130) say "$warning" ' Cancelled; no upgrades applied.'; summary; exit 130 ;;
  *) printf ' Checklist failed (exit %s); no upgrades applied.\n' "$choose_rc" >&2; exit "$choose_rc" ;;
esac
sed -i '' '/^$/d' "$work_dir/selected"
total=$(wc -l < "$work_dir/selected" | tr -d ' ')
if (( total == 0 )); then say "$muted" ' Nothing ticked.'; summary; exit 0; fi
breakdown=''
for src in brew omz mise bun; do
  n=$(awk -F'\t' -v s="$src" 'NR==FNR { pick[$0]; next } $1 == s && ($6 in pick)' "$work_dir/selected" "$work_dir/rows" | wc -l | tr -d ' ')
  (( n == 0 )) || breakdown+="$n $src, "
done
breakdown=${breakdown%, }
while IFS=$'\t' read -r src name current latest note id; do
  if grep -Fxq "$id" "$work_dir/selected"; then say "$success" "   ◉ $src  $name  $current → $latest"; fi
done < "$work_dir/rows"
if grep -q '^brew:cask:' "$work_dir/selected"; then
  say "$warning" '   ! Casks run in the foreground and may close apps or ask for your password.'
fi
noun=updates
if (( total == 1 )); then noun=update; fi
if ! gum confirm --default=true --affirmative "Apply $total" --negative 'Back out' \
  --prompt.foreground "$accent" --selected.foreground "$base" --selected.background "$active" \
  --unselected.foreground "$text_color" "Apply $total $noun ($breakdown)?" < "$input"; then
  say "$warning" ' Cancelled; no upgrades applied.'; total=0; summary; exit 130
fi
printf '\nApproved update choices:\n' >> "$run_log"; cat "$work_dir/selected" >> "$run_log"

# --- Apply: one live line per step, overall bar on the same line -------------
# Narrow terminals drop the bar so the live line never wraps.
cols=$(stty size 2>/dev/null < /dev/tty) || cols='0 80'
cols=${cols##* }
progress_bar() {
  (( cols >= 80 )) || return 0
  local cells=$((16 * completed / total)) bar='' i
  for ((i=0; i<16; i++)); do if (( i < cells )); then bar+='━'; else bar+='╌'; fi; done
  printf '%s %3d%%' "$bar" "$((100 * completed / total))"
}
step_line() {
  local icon=$1 color=$2 label=$3 tail=$4 line
  printf -v line '   %s  %-5s %s' "$icon" "$step_number/$total" "$label"
  printf '\r\033[K%s  %s' "$(say "$color" "$line")" "$(say "$muted" "$tail")"
}
note_lines() {
  awk '
    { lower = tolower($0) }
    lower ~ /warning:|error:|(^|[[:space:]])warn([[:space:]:]|$)|caveats|shadowed|not trusted|blocked/ { active = 1 }
    /^==>/ && lower !~ /caveats/ { active = 0 }
    /^(Removing:|installed |Resolving |Resolved,|Saved lockfile|[0-9]+ packages installed)/ { active = 0 }
    active
  ' "$1"
}
show_notes() {
  note_lines "$1" | awk '
    { if (NR <= 12) print "        │ " $0; else clipped = 1 }
    END { if (clipped) print "        │ … more in the log" }
  '
}
run_step() {
  local label=$1 display=$2 step_started=$SECONDS result=0 step_log
  shift 2
  step_number=$((step_number + 1)); step_log=$log_dir/step-$step_number.log
  printf '\n--- %s ---\n' "$label" >> "$run_log"
  if [[ $verbose == yes || $display == terminal ]]; then
    step_line '▸' "$active" "$label" 'output below'; printf '\n'
    mkfifo "$work_dir/output"
    tee "$step_log" < "$work_dir/output" & reader=$!
    "$@" < "$input" > "$work_dir/output" 2>&1 || result=$?
    wait "$reader" || true
    reader=''
    rm "$work_dir/output"
  else
    if [[ -t 1 ]]; then
      printf '\033[?25l'
      (
        spin=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏); frame=0
        trap 'exit 0' TERM INT
        while true; do
          step_line "${spin[frame % 10]}" "$active" "$label" "$(duration "$((SECONDS - step_started))")  $(progress_bar)"
          frame=$((frame + 1)); sleep 0.1
        done
      ) &
      ticker=$!
    fi
    "$@" < "$input" > "$step_log" 2>&1 || result=$?
    stop_ticker
    [[ ! -t 1 ]] || printf '\033[?25h'
  fi
  cat "$step_log" >> "$run_log"
  if (( result != 0 )); then
    step_line '✗' "$failure" "$label" "exit $result · $(duration "$((SECONDS - step_started))")"; printf '\n'
    [[ $verbose == yes || $display == terminal ]] || tail -n 15 "$step_log" | sed 's/^/        │ /'
    return "$result"
  fi
  step_line '✓' "$success" "$label" "$(duration "$((SECONDS - step_started))")"; printf '\n'
  if grep -Eiq 'warning:|error:|(^|[[:space:]])warn([[:space:]:]|$)|caveats|shadowed|not trusted|blocked' "$step_log"; then
    # Identical notes from several steps (such as one Homebrew tap warning)
    # are shown and counted once; later steps point back to the first.
    local note_key first_step
    note_key=$(note_lines "$step_log" | cksum | tr ' ' '-')
    first_step=$(awk -v key="$note_key" '$1 == key { print $2; exit }' "$work_dir/note-keys")
    if [[ -n $first_step ]]; then
      [[ $verbose == yes || $display == terminal ]] || say "$muted" "        │ same note as step $first_step"
    else
      printf '%s %s\n' "$note_key" "$step_number" >> "$work_dir/note-keys"
      notes_count=$((notes_count + 1))
      [[ $verbose == yes || $display == terminal ]] || say "$warning" "$(show_notes "$step_log")"
    fi
  fi
}
# After a failure, ask whether to keep going; the default stops the queue.
step() {
  local rc=0 remaining
  run_step "$@" || rc=$?
  if (( rc == 0 )); then completed=$((completed + 1)); return; fi
  failed=$((failed + 1)); remaining=$((total - completed - failed))
  if (( remaining > 0 )) && gum confirm --default=false --affirmative 'Continue' --negative 'Stop here' \
       --prompt.foreground "$warning" --selected.foreground "$base" --selected.background "$warning" \
       "Step failed. Continue with the remaining $remaining?" < "$input"; then
    return
  fi
  summary; exit "$rc"
}
picked() { grep -Fxq "$1" "$work_dir/selected"; }

section 'Apply' "$total steps · $breakdown"
apply_started=$SECONDS
if [[ $demo == yes ]]; then
  while IFS=$'\t' read -r src name current latest note id; do
    picked "$id" || continue
    step "$src · $name  $current → $latest" quiet demo_step "$name"
  done < "$work_dir/rows"
else
  while IFS=$'\t' read -r name current latest kind; do
    picked "brew:$kind:$name" || continue
    display=quiet; [[ $kind != cask ]] || display=terminal
    step "brew · $name  $current → $latest" "$display" \
      env HOMEBREW_NO_AUTO_UPDATE=1 brew upgrade --no-ask --quiet "--$kind" "$name"
  done < "$work_dir/brew-candidates"
  if picked omz; then step 'omz · oh-my-zsh' quiet zsh -f "$omz_script"; fi
  while IFS=$'\t' read -r name current latest mode; do
    picked "mise:$name" || continue
    args=(upgrade --yes); [[ $mode != bump ]] || args+=(--bump)
    step "mise · $name  $current → $latest" quiet runtime "${args[@]}" "$name"
  done < "$work_dir/mise-candidates"
  while IFS=$'\t' read -r name pinned latest; do
    picked "bun:$name" || continue
    step "bun · $name  $pinned → $latest" quiet install_bun_package "$name" "$pinned" "$latest"
  done < "$work_dir/bun-candidates"
fi
summary
# The zsh wrapper uses this marker to reload only after an applied update.
if (( completed > 0 )) && [[ $demo == no && -n ${BUPD_RESULT_FILE:-} ]]; then printf 'updated\n' > "$BUPD_RESULT_FILE"; fi
(( failed == 0 )) || exit 1
