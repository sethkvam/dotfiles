#!/usr/bin/env bash
# bupd: a parallel scan that folds into one line, one review table, one
# checklist, one confirmation, then one live stage that collapses into a receipt.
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
Detailed logs and the durations behind each "usually" estimate are saved under
${XDG_STATE_HOME:-~/.local/state}/bupd.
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
# Rosé Pine tokens shared with Later's deploy output. Gum's prompts take the hex
# values; everything else paints with direct truecolor escapes so the live stage
# can redraw ten times a second.
styled=no
if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]]; then styled=yes; fi
# Cursor movement needs a capable terminal; colour is a separate choice.
live=no
if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then live=yes; fi
animated=$live
[[ $verbose == no ]] || animated=no
accent='#C4A7E7'
active='#7BDFF2'
success='#A3E0B5'
warning='#F6C177'
failure='#EB6F92'
muted='#908CAA'
text_color='#E0DEF4'
border='#413B50'
base='#191724'
ink() {
  local hex=${1#\#}
  [[ $styled == yes ]] || return 0
  printf '\033[38;2;%d;%d;%dm' "0x${hex:0:2}" "0x${hex:2:2}" "0x${hex:4:2}"
}
c_accent=$(ink "$accent")
c_active=$(ink "$active")
c_success=$(ink "$success")
c_warning=$(ink "$warning")
c_failure=$(ink "$failure")
c_muted=$(ink "$muted")
c_text=$(ink "$text_color")
c_border=$(ink "$border")
c_bold=''
c_dim=''
c_reset=''
if [[ $styled == yes ]]; then c_bold=$'\033[1m'; c_dim=$'\033[2m'; c_reset=$'\033[0m'; fi
# say COLOR LINE...: print each line in one colour (an escape from above, or '').
say() {
  local color=$1 line
  shift
  for line in "$@"; do printf '%s%s%s\n' "$color" "$line" "${color:+${c_reset}}"; done
}
size=$(stty size 2>/dev/null < /dev/tty) || size='0 0'
rows=${size%% *}
cols=${size##* }
(( rows > 0 )) || rows=50
(( cols > 0 )) || cols=100
# Spare columns keep a live line from wrapping at the right border.
width=$(( cols - 3 < 84 ? cols - 3 : 84 ))
(( width >= 20 )) || width=20
duration() {
  local s=$1
  if (( s >= 60 )); then printf '%dm %02ds' "$((s / 60))" "$((s % 60))"; else printf '%ds' "$s"; fi
}
# A rounded expectation such as ~14s or ~2m.
about() {
  local s=$1
  if (( s < 1 )); then printf '~1s'
  elif (( s < 60 )); then printf '~%ds' "$s"
  else printf '~%dm' "$(( (s + 30) / 60 ))"; fi
}
# fit TEXT ROOM: set REPLY to TEXT, cut with an ellipsis to ROOM columns.
fit() {
  REPLY=$1
  (( ${#REPLY} <= $2 )) || REPLY="${REPLY:0:$(( $2 > 1 ? $2 - 1 : 0 ))}…"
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
# grid FILE ROLE...: tab-separated rows as aligned columns under a quiet header.
# A role names a palette colour, or `change` (major in gold), `state` (coloured by
# its word), or `version` (the new version in mint once updated). The last column
# runs free, so only it may hold wide characters such as → and ·.
grid() {
  local file=$1
  shift
  awk -F'\t' -v roles="$*" -v accent="${c_accent}" -v active="${c_active}" -v success="${c_success}" \
    -v warning="${c_warning}" -v failure="${c_failure}" -v muted="${c_muted}" -v text="${c_text}" \
    -v dim="${c_dim}" -v reset="${c_reset}" '
    BEGIN {
      n = split(roles, role, " ")
      paint["accent"] = accent; paint["active"] = active; paint["muted"] = muted; paint["text"] = text
      word["updated"] = success; word["failed"] = failure; word["cancelled"] = warning; word["not run"] = warning
    }
    {
      for (i = 1; i <= n; i++) {
        cell[NR, i] = $i
        if (i < n && length($i) > w[i]) w[i] = length($i)
      }
    }
    END {
      for (i = 1; i < n; i++) if (w[i] > 28) w[i] = 28
      for (r = 1; r <= NR; r++) {
        line = "  "; state = ""
        for (i = 1; i <= n; i++) {
          v = cell[r, i]
          if (i < n) {
            v = length(v) > w[i] ? sprintf("%-" (w[i] - 1) "s", substr(v, 1, w[i] - 1)) "…" : sprintf("%-" w[i] "s", v)
            v = v "  "
          }
          if (r == 1) { line = line v; continue }
          if (role[i] == "change") color = cell[r, i] == "major" ? warning : cell[r, i] == "minor" ? text : muted
          else if (role[i] == "state") { state = cell[r, i]; color = (state in word) ? word[state] : muted }
          else if (role[i] == "version" && state == "updated" && split(v, part, " → ") == 2) {
            line = line muted part[1] " → " reset success part[2] reset
            continue
          }
          else color = (role[i] in paint) ? paint[role[i]] : muted
          line = line color v reset
        }
        print (r == 1 ? "  " muted dim substr(line, 3) reset : line)
      }
    }' "$file"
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
log_label=$run_log
[[ $run_log != "$HOME"/* ]] || log_label='~'/${run_log#"$HOME"/}
# Each successful step appends its seconds here; the demo keeps its own history.
history=$log_root/durations.tsv
[[ $demo == no ]] || history=$log_root/demo-durations.tsv
ticker=''
reader=''
candidate=''
scan_pids=()
stage_height=0
stop_ticker() {
  if [[ -n $ticker ]]; then
    kill "$ticker" 2>/dev/null || true
    wait "$ticker" 2>/dev/null || true
    ticker=''
  fi
}
# Fold the live lines away; whatever prints next takes their place.
clear_stage() {
  if (( stage_height > 0 )); then
    printf '\033[%dA\r\033[J\033[?25h' "$stage_height"
    stage_height=0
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
# Ctrl+C stops the queue; once updates have started, the receipt shows how far it got.
interrupted() {
  local job
  # A ticker forked just before the signal is not recorded yet, so stop every job.
  for job in $(jobs -p); do kill "$job" 2>/dev/null || true; wait "$job" 2>/dev/null || true; done
  ticker=''
  clear_stage
  if [[ -n ${apply_started:-} ]]; then summary cancelled
  else printf '\n'; say "${c_warning}" '  Cancelled.'; say "${c_muted}${c_dim}" "    logs $log_label"; fi
  exit 130
}
trap cleanup EXIT
trap interrupted INT
trap 'exit 143' TERM
if [[ -f $manifest ]]; then cp -p "$manifest" "$work_dir/manifest"; else : > "$work_dir/manifest"; fi
for file in rows selected brew-candidates mise-candidates bun-candidates manual manual-commands manual-details \
  choices-mise choices-bun choices-omz note-keys outcomes usuals plan; do : > "$work_dir/$file"; done
# Usual seconds per step id: the median of its last five successful runs.
if [[ -f $history ]]; then
  awk -F'\t' '
    NF == 2 { count[$1]++; seconds[$1, count[$1]] = $2 }
    END {
      for (id in count) {
        k = 0
        for (i = count[id] > 5 ? count[id] - 4 : 1; i <= count[id]; i++) v[++k] = seconds[id, i] + 0
        for (i = 2; i <= k; i++) for (j = i; j > 1 && v[j - 1] > v[j]; j--) { x = v[j]; v[j] = v[j - 1]; v[j - 1] = x }
        printf "%s\t%d\n", id, k % 2 ? v[(k + 1) / 2] : (v[k / 2] + v[k / 2 + 1]) / 2
      }
    }' "$history" > "$work_dir/usuals"
  # Recent runs are the ones that predict; keep the history short.
  if (( $(wc -l < "$history") > 2000 )); then
    tail -n 1000 "$history" > "$work_dir/history" && cat "$work_dir/history" > "$history"
  fi
fi
usual_of() { awk -F'\t' -v id="$1" '$1 == id { print $2; exit }' "$work_dir/usuals"; }
started=$SECONDS
scan_seconds=0
apply_started=''
completed=0
failed=0
total=0
choice_count=0
gap=no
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
  demo_step() {
    local phase
    for phase in Fetching Installing Linking; do
      echo "==> $phase $1 (simulated)"
      sleep "0.$(( (RANDOM % 7) + 3 ))"
    done
    [[ ${BUPD_DEMO_FAIL:-} != "$1" ]] || { echo "Error: simulated failure for $1"; return 1; }
  }
fi

# --- Scan: all sources in parallel, folding into one line --------------------
scan_names=(brew tools omz)
scan_labels=('Homebrew catalogue' 'mise runtimes + Bun pins' 'Oh My Zsh')
scan_words=(homebrew 'mise + bun' 'oh my zsh')
scan_usual=("$(usual_of scan:brew)" "$(usual_of scan:tools)" "$(usual_of scan:omz)")
spinner=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
frame=0
scan_time() {
  local end=$SECONDS
  [[ ! -f $work_dir/scan-$1.end ]] || end=$(<"$work_dir/scan-$1.end")
  duration "$((end - scan_started))"
}
draw_scans() {
  local i name rc tail usual line out=''
  (( stage_height == 0 )) || out=$'\033['"$stage_height"'A'
  for i in 0 1 2; do
    name=${scan_names[i]}
    tail="  $(scan_time "$name")"
    usual=''
    rc=''
    [[ ! -f $work_dir/scan-$name.rc ]] || rc=$(<"$work_dir/scan-$name.rc")
    if [[ -n $rc && $rc != 0 ]]; then tail="  exit $rc ·${tail# }"
    elif [[ -z $rc && -n ${scan_usual[i]} ]]; then usual=" · usually $(about "${scan_usual[i]}")"; fi
    (( width - 4 - ${#tail} - ${#usual} >= 12 )) || usual=''
    fit "${scan_labels[i]}" "$((width - 4 - ${#tail} - ${#usual}))"
    if [[ -z $rc ]]; then
      line="  ${c_active}${spinner[frame % 10]}${c_reset} ${c_text}${c_bold}${REPLY}${c_reset}${c_active}${tail}${c_reset}"
      [[ -z $usual ]] || line+="${c_muted}${c_dim}${usual}${c_reset}"
    elif [[ $rc == 0 ]]; then line="  ${c_success}✓${c_reset} ${c_muted}${REPLY}${tail}${c_reset}"
    else line="  ${c_failure}✗ ${REPLY}${tail}${c_reset}"; fi
    out+=$'\r\033[2K'"$line"$'\n'
  done
  printf '%s\033[?25l' "$out"
  stage_height=3
}
run_scans() {
  local i name pid pending rc line=' '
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
  while true; do
    pending=0
    for name in "${scan_names[@]}"; do [[ -f $work_dir/scan-$name.rc ]] || pending=1; done
    (( pending )) || break
    [[ $live == no ]] || draw_scans
    frame=$((frame + 1)); sleep 0.1
  done
  clear_stage
  for pid in "${scan_pids[@]}"; do wait "$pid" 2>/dev/null || true; done
  scan_pids=()
  scan_seconds=$((SECONDS - scan_started))
  for i in 0 1 2; do
    name=${scan_names[i]}
    printf '\n--- scan %s ---\n' "$name" >> "$run_log"; cat "$log_dir/scan-$name.log" >> "$run_log"
    if [[ $(<"$work_dir/scan-$name.rc") == 0 ]]; then
      line+=" ${c_success}✓ ${c_reset}${c_muted}${scan_words[i]} $(scan_time "$name")${c_reset} "
      printf 'scan:%s\t%s\n' "$name" "$(( $(<"$work_dir/scan-$name.end") - scan_started ))" >> "$history"
    else
      line+=" ${c_failure}✗ ${scan_words[i]} $(scan_time "$name")${c_reset} "
    fi
  done
  printf '%s\n' "${line% }"
  for i in 0 1 2; do
    name=${scan_names[i]}
    rc=$(<"$work_dir/scan-$name.rc")
    if [[ $rc != 0 ]]; then
      printf '\n  %s✗ %s%s%s%s  scan failed after %s · exit %s%s\n' "${c_failure}" "${c_bold}" "${scan_labels[i]}" \
        "${c_reset}" "${c_text}" "$(scan_time "$name")" "$rc" "${c_reset}"
      log_tail "$log_dir/scan-$name.log"
      say "${c_muted}${c_dim}" "    nothing applied · logs $log_label"
      exit "$rc"
    fi
  done
}
# The last lines a step logged, errors in rose; the full log stays on disk.
log_tail() {
  tail -n 10 "$1" | sed $'s/\033\\[[0-9;?]*[A-Za-z]//g' | awk -v edge="${c_border}" -v quiet="${c_muted}" \
    -v loud="${c_failure}" -v reset="${c_reset}" '{ print "    " edge "› " reset (tolower($0) ~ /error|fail|fatal/ ? loud : quiet) $0 reset }'
}

# --- Header -------------------------------------------------------------------
operation=update
[[ $check == no ]] || operation=check
demo_note=''
[[ $demo == no ]] || demo_note=' · demo, simulated'
# header META: the wordmark and one line about this run.
header() {
  printf '\n'
  if [[ $styled == yes ]]; then
    # "bupd" in six-row pixel glyphs, two rows per line with half blocks.
    say "${c_accent}" '  █    ▄  ▄ ▄▄▄     █' '  █▀▀▄ █  █ █  █ ▄▀▀█' '  █▄▄▀ ▀▄▄█ █▀▀  ▀▄▄█'
    printf '\n  %s%s%s   %s%s%s\n' "${c_text}" "$operation" "${c_reset}" "${c_muted}" "$1$demo_note" "${c_reset}"
  else
    printf '  bupd  %s   %s\n' "$operation" "$1$demo_note"
  fi
}
header 'homebrew · oh my zsh · mise · bun'
printf '\n'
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
status=''
for src in brew omz mise bun; do
  n=$(count_source "$src")
  if (( n == 0 )); then status+="✓ $src   "; else status+="● $src $n   "; fi
done
case $choice_count in
  0) heading='No updates' ;;
  1) heading='1 update' ;;
  *) heading="$choice_count updates" ;;
esac
(( manual_count == 0 )) || heading+=" · $manual_count held"
printf '\n  %s%s%s%s   %s%s%s\n' "${c_text}" "${c_bold}" "$heading" "${c_reset}" "${c_muted}" "${status%   }" "${c_reset}"
if (( choice_count > 0 )); then
  {
    printf 'source\tpackage\tinstalled\tavailable\tchange\tnotes\n'
    while IFS=$'\t' read -r src name current latest note id; do
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$src" "$name" "$current" "$latest" "$(bump_kind "$current" "$latest")" "$note"
    done < "$work_dir/rows"
  } > "$work_dir/table"
  printf '\n'
  grid "$work_dir/table" muted text muted active change muted
fi
if (( manual_count > 0 )); then
  printf '\n  %s%s⚑ New release held for postinstall review%s\n' "${c_warning}" "${c_bold}" "${c_reset}"
  while IFS=$'\t' read -r name pinned tags; do say "${c_text}" "    $name @ $pinned → $tags"; done < "$work_dir/manual"
  say "${c_muted}" '    These releases run postinstall code. Review the exact version' '    before installing; start with:'
  while IFS= read -r line; do say "${c_text}" "      $line"; done < "$work_dir/manual-commands"
  say "${c_muted}${c_dim}" '    Full review / apply steps: STOWED/npm/readme.md'
fi
{ printf '\nAvailable updates:\n'; cut -f 1-5 "$work_dir/rows"; cat "$work_dir/manual-details"; } >> "$run_log"

# --- Receipt: what remains in scrollback once the run ends ---------------------
# One result line, the times and counts, then (once updates ran) a table of every
# ticked update with its outcome and time, the notes they raised, and the log path.
summary() {
  local reason=${1:-} mark=✓ color=${c_success} title details usual='' skipped pending state seconds outcome
  local src name current latest note id key first
  stop_ticker
  clear_stage
  skipped=$((choice_count - total))
  pending=$((total - completed - failed))
  details="scan $(duration "$scan_seconds")"
  if [[ -n $apply_started ]]; then
    title="Applied $completed of $total in $(duration "$((SECONDS - apply_started))")"
    (( failed == 0 )) || title+=" · $failed failed"
    [[ -z $reason ]] || title+=" · $reason"
    if (( failed > 0 )) || [[ -n $reason ]]; then mark=✗; color=${c_failure}
    else
      # Compare with the usual total only when every ticked update has a history.
      usual=$(awk -F'\t' '$2 == "-" { missing = 1 } { s += $2 } END { if (!missing && s > 0) print s }' "$work_dir/plan")
    fi
    details+=" · total $(duration "$((SECONDS - started))")"
    (( skipped <= 0 )) || details+=" · $skipped skipped"
    (( pending <= 0 )) || details+=" · $pending not run"
  elif (( choice_count == 0 )); then
    title='Everything is current'
  elif [[ $check == yes ]]; then
    mark=●; color=${c_active}; title="${heading% · *} available"; details+=' · check only'
  else
    mark=·; color=${c_muted}; title='No updates applied'; details+=" · ${reason:-nothing ticked}"
  fi
  (( manual_count == 0 )) || details+=" · $manual_count held"
  (( notes_count == 0 )) || details+=" · $notes_count with notes"
  # The checklist leaves a blank line above itself; reuse it.
  if [[ $gap == yes ]]; then gap=no; else printf '\n'; fi
  printf '  %s%s %s%s%s' "$color" "$mark" "${c_bold}" "$title" "${c_reset}"
  [[ -z $usual ]] || printf '%s%s · usually %s%s' "${c_muted}" "${c_dim}" "$(about "$usual")" "${c_reset}"
  printf '\n'
  say "${c_muted}" "    $details"
  if [[ -f $manifest ]] && ! cmp -s "$manifest" "$work_dir/manifest"; then
    say "${c_text}" "    Pins updated: ${manifest#"$repo_root"/}"
  fi
  if [[ -n $apply_started ]]; then
    {
      printf 'source\tpackage\tstate\ttime\tversion\n'
      while IFS=$'\t' read -r src name current latest note id; do
        grep -Fxq "$id" "$work_dir/selected" || continue
        state='not run'; seconds=''
        outcome=$(awk -F'\t' -v id="$id" '$1 == id { print $2 "\t" $3; exit }' "$work_dir/outcomes")
        if [[ -n $outcome ]]; then
          IFS=$'\t' read -r state seconds <<< "$outcome"
          seconds=$(duration "$seconds")
        elif [[ $id == "$step_id" && $reason == cancelled ]]; then
          state=cancelled
        fi
        printf '%s\t%s\t%s\t%s\t%s\n' "$src" "$name" "$state" "$seconds" "$current → $latest"
      done < "$work_dir/rows"
    } > "$work_dir/receipt"
    printf '\n'
    grid "$work_dir/receipt" muted text state muted version
  fi
  if (( notes_count > 0 )); then
    while read -r key first; do
      printf '\n  %s!%s %s%s%s\n' "${c_warning}" "${c_reset}" "${c_text}" "$(<"$work_dir/note-$first.who")" "${c_reset}"
      say "${c_warning}" "$(show_notes "$work_dir/note-$first")"
    done < "$work_dir/note-keys"
  fi
  printf '\n'
  say "${c_muted}${c_dim}" "    logs $log_label"
  printf '\n'
}
if [[ $check == yes ]]; then
  if (( manual_count > 0 )); then
    sed 's/^./  &/' "$work_dir/manual-details"
  fi
  summary; exit 0
fi
if (( choice_count == 0 )); then summary; exit 0; fi

# --- Choose: one checklist, sensible defaults ---------------------------------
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
printf '\n'
gap=yes
gum choose --no-limit --height "$height" --label-delimiter $'\t' \
  --header "Tick the updates to apply ($choice_count available; casks start unticked)" \
  --selected "$selected_csv" --cursor '❯ ' --selected-prefix '◉ ' --unselected-prefix '○ ' --cursor-prefix '○ ' \
  --header.foreground "$accent" --cursor.foreground "$active" --selected.foreground "$success" --item.foreground "$text_color" \
  < "$work_dir/options" > "$work_dir/selected" 2>/dev/tty || choose_rc=$?
case $choose_rc in
  0) ;;
  1|130) summary cancelled; exit 130 ;;
  *) printf ' Checklist failed (exit %s); no upgrades applied.\n' "$choose_rc" >&2; exit "$choose_rc" ;;
esac
sed -i '' '/^$/d' "$work_dir/selected"
total=$(wc -l < "$work_dir/selected" | tr -d ' ')
if (( total == 0 )); then summary; exit 0; fi
gap=no
breakdown=''
for src in brew omz mise bun; do
  n=$(awk -F'\t' -v s="$src" 'NR==FNR { pick[$0]; next } $1 == s && ($6 in pick)' "$work_dir/selected" "$work_dir/rows" | wc -l | tr -d ' ')
  (( n == 0 )) || breakdown+="$n $src, "
done
breakdown=${breakdown%, }
while IFS=$'\t' read -r src name current latest note id; do
  if grep -Fxq "$id" "$work_dir/selected"; then say "${c_success}" "  ◉ $src  $name  $current → $latest"; fi
done < "$work_dir/rows"
if grep -q '^brew:cask:' "$work_dir/selected"; then
  say "${c_warning}" '  ! Casks run in the foreground and may close apps or ask for your password.'
fi
noun=updates
if (( total == 1 )); then noun=update; fi
if ! gum confirm --default=true --affirmative "Apply $total" --negative 'Back out' \
  --prompt.foreground "$accent" --selected.foreground "$base" --selected.background "$active" \
  --unselected.foreground "$text_color" "Apply $total $noun ($breakdown)?" < "$input"; then
  total=0; summary cancelled; exit 130
fi
printf '\nApproved update choices:\n' >> "$run_log"; cat "$work_dir/selected" >> "$run_log"
# Start the apply on a fresh screen under the header: scroll everything visible
# into scrollback (the review stays one scroll away), then move to the top.
if [[ $live == yes ]]; then
  screen=''
  for ((i = 0; i < rows; i++)); do screen+=$'\n'; done
  printf '%s\033[H' "$screen"
  header "$total $noun · $breakdown"
fi

# --- Apply: one live stage ----------------------------------------------------
# While an update runs, four lines redraw in place: finished updates as a
# breadcrumb, the current one with its elapsed and usual time, a progress bar
# weighted by usual durations, and the latest line it logged. The stage folds
# away before anything else prints, so only the receipt stays in scrollback.
# Weight each ticked update by its usual duration, else the mean for its source,
# else the mean of everything known; with no history each update counts once.
awk -F'\t' '
  FILENAME == ARGV[1] {
    if ($1 !~ /^scan:/) { usual[$1] = $2; src = $1; sub(/:.*/, "", src); sum[src] += $2; n[src]++; all += $2; known++ }
    next
  }
  FILENAME == ARGV[2] { pick[$0]; next }
  $6 in pick {
    w = ($6 in usual) ? usual[$6] : (n[$1] ? sum[$1] / n[$1] : (known ? all / known : 1))
    printf "%s\t%s\t%d\n", $6, (($6 in usual) ? usual[$6] : "-"), (w < 1 ? 1 : w + 0.5)
  }' "$work_dir/usuals" "$work_dir/selected" "$work_dir/rows" > "$work_dir/plan"
expected=$(awk -F'\t' '{ s += $3 } END { print s + 0 }' "$work_dir/plan")
estimated=no
if grep -qv '^scan:' "$work_dir/usuals"; then estimated=yes; fi
spent=0
# A shark chases a fish through three rows under the live stage; BUPD_SHARKS=0 hides it.
sharks=$animated
if [[ ${BUPD_SHARKS:-1} == 0 ]] || (( rows < 14 )); then sharks=no; fi
stage_lines=4
[[ $sharks == no ]] || stage_lines=7
stage_now=('' '' '' '' '' '' '')
stage_was=('' '' '' '' '' '' '')
shark_right=("         _/|" "|\\.--'''\`   ''--.._" "|/'-..______..--'o_>")
shark_left=("        |\\_" " _..--''   \`'''--./|" "<_o'--..______..-'\\|")
shark_fish=('><>' '<><')
shark_width=20
shark_lead=6
# Each row's outline runs from its first to its last mark; spaces inside it are the shark's body.
shark_from=()
shark_to=()
for shark_row in "${shark_right[@]}" "${shark_left[@]}"; do
  shark_trimmed=${shark_row#"${shark_row%%[! ]*}"}
  shark_from+=($((${#shark_row} - ${#shark_trimmed})))
  shark_to+=(${#shark_row})
done
# Tenths of a second the lane has swum, carried across steps so the shark never restarts.
shark_clock=0
# compose_lane TENTHS fills stage_now[4..6]. Ripples stay put; the swimmers cross out and back.
compose_lane() {
  local t=$1 w=$((width - 2)) span pos back=0 left fish_left fish_row r k c idx s ch role last line
  local drift=$(($1 / 5))
  span=$((w + shark_width + shark_lead + 3))
  pos=$(( (t * 6 / 10) % (2 * span) ))
  (( pos < span )) || { back=1; pos=$((pos - span)); }
  left=$((pos - shark_width - shark_lead - 3)); fish_left=$((left + shark_width + shark_lead))
  if (( back )); then fish_left=$((w - fish_left - 3)); left=$((w - left - shark_width)); fi
  fish_row=$((1 + (t * 3 / 10) % 2))
  for r in 0 1 2; do
    k=$((r + 3 * back))
    if (( back )); then s=${shark_left[r]}; else s=${shark_right[r]}; fi
    line='  '; last=''
    for ((c = 0; c < w; c++)); do
      ch=' '; role=$c_muted
      (( r != 0 || (c + drift) % 11 != 0 )) || ch='~'
      (( r != 2 || (c * 7 + drift) % 23 != 0 )) || ch='.'
      idx=$((c - left))
      if (( idx >= shark_from[k] && idx < shark_to[k] )); then ch=${s:idx:1}; role=$c_active; fi
      if (( r == fish_row && c >= fish_left && c < fish_left + 3 )); then
        ch=${shark_fish[back]:c - fish_left:1}; role=$c_success
      fi
      [[ $role == "$last" ]] || line+=$role
      last=$role
      line+=$ch
    done
    stage_now[r + 4]=$line$c_reset
  done
}
crumb_plain=()
crumb_paint=()
crumb_line=''
step_id=''
step_label=''
step_usual=''
step_weight=1
step_started=0
step_log=''
peek=''
# The latest line a step logged, as plain ASCII so the live line never miscounts its width.
peek_log() {
  tail -c 2048 "$step_log" 2>/dev/null | tr '\r\t' '\n ' | sed $'s/\033\\[[0-9;?]*[A-Za-z]//g' \
    | LC_ALL=C tr -cd '\n\40-\176' | awk 'NF { line = $0 } END { sub(/^ +/, "", line); print line }'
}
add_crumb() {
  fit "$2" 18
  if [[ $1 == ok ]]; then crumb_paint+=("${c_success}✓ ${c_reset}${c_muted}$REPLY${c_reset}")
  else crumb_paint+=("${c_failure}✗ $REPLY${c_reset}"); fi
  crumb_plain+=("✓ $REPLY")
}
# Finished updates, newest last, trimmed from the left to fit one line.
build_crumbs() {
  local i used=4
  crumb_line=''
  for ((i = ${#crumb_plain[@]} - 1; i >= 0; i--)); do
    if (( used + ${#crumb_plain[i]} + 2 > width )); then crumb_line="${c_muted}… ${c_reset}$crumb_line"; break; fi
    used=$((used + ${#crumb_plain[i]} + 2))
    crumb_line="${crumb_paint[i]}  $crumb_line"
  done
  if [[ -z $crumb_line ]]; then crumb_line="${c_muted}starting${c_reset}"; fi
  crumb_line="  $crumb_line"
}
compose_stage() {
  local elapsed=$((SECONDS - step_started)) clock usual='' room now label left cells filled i bar=''
  clock="  $(duration "$elapsed")"
  [[ -z $step_usual ]] || usual=" · usually $(about "$step_usual")"
  room=$((width - 4 - ${#clock} - ${#usual}))
  if (( room < 12 )); then usual=''; room=$((width - 4 - ${#clock})); fi
  fit "$step_label" "$room"
  stage_now[0]=$crumb_line
  stage_now[1]="  ${c_active}${spinner[frame % 10]}${c_reset} ${c_text}${c_bold}$REPLY${c_reset}${c_active}$clock${c_reset}"
  [[ -z $usual ]] || stage_now[1]+="${c_muted}${c_dim}$usual${c_reset}"
  now=$spent
  label="$step_number/$total"
  if [[ $estimated == yes ]]; then
    now=$((spent + (elapsed < step_weight ? elapsed : step_weight)))
    left=$((expected - now))
    (( left > 0 )) || left=1
    if [[ -n $step_usual ]] && (( elapsed > (step_usual > 1 ? step_usual : 1) )); then label+=' · running long'
    else label+=" · about $(duration "$left") left"; fi
  fi
  cells=$((width - ${#label} - 4))
  if (( cells < 10 )); then
    stage_now[2]="  ${c_muted}$label${c_reset}"
  else
    filled=$((cells * now / expected))
    for ((i = 0; i < filled; i++)); do bar+='━'; done
    bar+="${c_reset}${c_border}"
    for ((i = filled; i < cells; i++)); do bar+='╌'; done
    stage_now[2]="  ${c_active}$bar${c_reset}  ${c_muted}$label${c_reset}"
  fi
  stage_now[3]=''
  if [[ -n $peek ]]; then
    fit "$peek" $((width - 4))
    stage_now[3]="  ${c_border}› ${c_reset}${c_muted}${c_dim}$REPLY${c_reset}"
  fi
  if [[ $sharks == yes ]]; then
    # The lane waits two seconds so quick steps keep a still stage.
    if (( elapsed >= 2 )); then compose_lane $((shark_clock + ${ticks:-0}))
    else stage_now[4]=''; stage_now[5]=''; stage_now[6]=''; fi
  fi
}
# draw_stage full redraws the stage under one blank line; otherwise only changed lines.
draw_stage() {
  local i up out=''
  compose_stage
  if [[ ${1:-} == full ]]; then
    (( stage_height == 0 )) || out=$'\033['"$stage_height"'A'
    out+=$'\r\033[2K\n'
    for ((i = 0; i < stage_lines; i++)); do out+=$'\r\033[2K'"${stage_now[i]}"$'\n'; done
    out+=$'\033[?25l'
    stage_height=$((stage_lines + 1))
  else
    for ((i = 0; i < stage_lines; i++)); do
      [[ ${stage_now[i]} != "${stage_was[i]}" ]] || continue
      up=$((stage_lines - i))
      out+=$'\033['"$up"$'A\r\033[2K'"${stage_now[i]}"$'\r\033['"$up"'B'
    done
  fi
  stage_was=("${stage_now[@]}")
  printf '%s' "$out"
}
note_pattern='warning:|error:|(^|[[:space:]])warn([[:space:]:]|$)|caveats|shadowed|not trusted|blocked'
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
  awk '
    { if (NR <= 12) print "    │ " $0; else clipped = 1 }
    END { if (clipped) print "    │ … more in the log" }
  ' "$1"
}
# Warnings and caveats go to the receipt. A note repeated by several steps (such
# as one Homebrew tap warning) is kept once, under every step that raised it.
collect_notes() {
  local log=$1 who=$2 key first
  grep -Eiq "$note_pattern" "$log" || return 0
  key=$(note_lines "$log" | cksum | tr ' ' '-')
  first=$(awk -v key="$key" '$1 == key { print $2; exit }' "$work_dir/note-keys")
  if [[ -n $first ]]; then printf ', %s' "$who" >> "$work_dir/note-$first.who"; return 0; fi
  printf '%s %s\n' "$key" "$step_number" >> "$work_dir/note-keys"
  note_lines "$log" > "$work_dir/note-$step_number"
  printf '%s' "$who" > "$work_dir/note-$step_number.who"
  notes_count=$((notes_count + 1))
}
run_step() {
  local id=$1 label=$2 display=$3 result=0 elapsed name streamed=no
  shift 3
  step_number=$((step_number + 1)); step_log=$log_dir/step-$step_number.log
  step_id=$id; step_label=$label; step_started=$SECONDS; peek=''
  step_usual=''; step_weight=1
  IFS=$'\t' read -r _ step_usual step_weight < <(awk -F'\t' -v id="$id" '$1 == id' "$work_dir/plan") || true
  [[ $step_usual != - ]] || step_usual=''
  name=${label#* · }; name=${name%%  *}
  printf '\n--- %s ---\n' "$label" >> "$run_log"
  if [[ $verbose == yes || $display == terminal ]]; then
    streamed=yes
    clear_stage
    printf '\n  %s▸ %s%s  %soutput below%s\n' "${c_active}" "$label" "${c_reset}" "${c_muted}" "${c_reset}"
    mkfifo "$work_dir/output"
    tee "$step_log" < "$work_dir/output" & reader=$!
    "$@" < "$input" > "$work_dir/output" 2>&1 || result=$?
    wait "$reader" || true
    reader=''
    rm "$work_dir/output"
  elif [[ $animated == yes ]]; then
    build_crumbs
    draw_stage full
    (
      trap 'exit 0' TERM INT
      ticks=0
      while true; do
        sleep 0.1
        kill -0 $$ 2>/dev/null || exit 0  # never outlive bupd
        frame=$((frame + 1)); ticks=$((ticks + 1))
        if (( ticks % 3 == 0 )); then peek=$(peek_log) || peek=''; fi
        draw_stage
      done
    ) &
    ticker=$!
    "$@" < "$input" > "$step_log" 2>&1 || result=$?
    stop_ticker
  else
    say "${c_active}" '' "  ▸ $label"
    "$@" < "$input" > "$step_log" 2>&1 || result=$?
  fi
  elapsed=$((SECONDS - step_started))
  shark_clock=$((shark_clock + elapsed * 10))
  spent=$((spent + step_weight))
  cat "$step_log" >> "$run_log"
  if (( result != 0 )); then
    printf '%s\tfailed\t%s\n' "$id" "$elapsed" >> "$work_dir/outcomes"
    add_crumb failed "$name"
    clear_stage
    printf '\n  %s✗ %s%s%s%s  failed after %s · exit %s%s\n' "${c_failure}" "${c_bold}" "$label" "${c_reset}" "${c_text}" \
      "$(duration "$elapsed")" "$result" "${c_reset}"
    [[ $streamed == yes ]] || log_tail "$step_log"
    return "$result"
  fi
  printf '%s\tupdated\t%s\n' "$id" "$elapsed" >> "$work_dir/outcomes"
  printf '%s\t%s\n' "$id" "$elapsed" >> "$history"
  add_crumb ok "$name"
  if [[ $streamed == yes || $animated == no ]]; then
    printf '  %s✓%s %s%s%s  %s%s%s\n' "${c_success}" "${c_reset}" "${c_text}" "$label" "${c_reset}" "${c_muted}" \
      "$(duration "$elapsed")" "${c_reset}"
  fi
  collect_notes "$step_log" "${label%%  *}"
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

apply_started=$SECONDS
if [[ $demo == yes ]]; then
  while IFS=$'\t' read -r src name current latest note id; do
    picked "$id" || continue
    step "$id" "$src · $name  $current → $latest" quiet demo_step "$name"
  done < "$work_dir/rows"
else
  while IFS=$'\t' read -r name current latest kind; do
    picked "brew:$kind:$name" || continue
    display=quiet; [[ $kind != cask ]] || display=terminal
    step "brew:$kind:$name" "brew · $name  $current → $latest" "$display" \
      env HOMEBREW_NO_AUTO_UPDATE=1 brew upgrade --no-ask --quiet "--$kind" "$name"
  done < "$work_dir/brew-candidates"
  if picked omz; then step omz 'omz · oh-my-zsh' quiet zsh -f "$omz_script"; fi
  while IFS=$'\t' read -r name current latest mode; do
    picked "mise:$name" || continue
    args=(upgrade --yes); [[ $mode != bump ]] || args+=(--bump)
    step "mise:$name" "mise · $name  $current → $latest" quiet runtime "${args[@]}" "$name"
  done < "$work_dir/mise-candidates"
  while IFS=$'\t' read -r name pinned latest; do
    picked "bun:$name" || continue
    step "bun:$name" "bun · $name  $pinned → $latest" quiet install_bun_package "$name" "$pinned" "$latest"
  done < "$work_dir/bun-candidates"
fi
summary
# The zsh wrapper uses this marker to reload only after an applied update.
if (( completed > 0 )) && [[ $demo == no && -n ${BUPD_RESULT_FILE:-} ]]; then printf 'updated\n' > "$BUPD_RESULT_FILE"; fi
(( failed == 0 )) || exit 1
