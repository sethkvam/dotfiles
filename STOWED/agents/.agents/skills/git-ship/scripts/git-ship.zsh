#!/bin/zsh

set -euo pipefail

program_name="${0:t}"
repo="."
remote="origin"
mode=""
message=""
push_requested=false
allow_master=false
staged_by_script=false
typeset -a selected_paths
selected_paths=()
skill_directory="${0:A:h:h}"
skills_directory="${skill_directory:h}"
pr_lint_script="$skills_directory/pr-writing/scripts/pr-lint.sh"
message_file=""

cleanup_message_file() {
  if [[ -n "$message_file" && -f "$message_file" ]]; then
    command rm -f -- "$message_file"
  fi
}

trap cleanup_message_file EXIT

usage() {
  cat <<'EOF'
Usage:
  git-ship.zsh [--repo PATH] (--all|--tracked|--staged|--path PATH...) --message MESSAGE [--push [--allow-master]]
  git-ship.zsh [--repo PATH] --push [--remote NAME] [--allow-master]

Options:
  --repo PATH       Repository or directory inside it (default: current directory)
  --all             Stage all tracked and untracked changes
  --tracked         Stage modifications and deletions to tracked files
  --staged          Commit only the existing staged index
  --path PATH       Stage one exact path; repeat for more paths
  --message MESSAGE Exact commit message; required when using a staging mode
  --push            Push the current branch without force
  --allow-master    Allow an explicitly requested push to master; requires --push
  --remote NAME     Push remote (default: origin)
  -h, --help        Show this help
EOF
}

fail() {
  print -u2 -- "${program_name}: $*"
  exit 1
}

choose_mode() {
  local requested="$1"
  if [[ -n "$mode" && "$mode" != "$requested" ]]; then
    fail "choose exactly one staging mode"
  fi
  mode="$requested"
}

rollback_staging() {
  if $staged_by_script; then
    if command git restore --staged -- . >/dev/null 2>&1; then
      staged_by_script=false
      print -u2 -- "${program_name}: restored the previously empty index"
    else
      print -u2 -- "${program_name}: WARNING: could not restore the index; review staged changes"
    fi
  fi
}

is_sensitive_path() {
  local path="${1:l}"
  local base="${path:t}"

  case "$base" in
    .env|.env.*)
      case "$base" in
        *.example|*.sample|*.template) return 1 ;;
      esac
      return 0
      ;;
    id_rsa|id_dsa|id_ecdsa|id_ed25519|*.pem|*.key|*.p8|*.p12|*.pfx|*.jks|*.kdbx|*.keystore)
      return 0
      ;;
    .netrc|.npmrc|.pypirc|credentials.json|service-account*.json|*service-account-key*.json)
      return 0
      ;;
  esac

  case "$path" in
    .aws/credentials|*/.aws/credentials|.docker/config.json|*/.docker/config.json|.config/gh/hosts.yml|*/.config/gh/hosts.yml)
      return 0
      ;;
  esac

  return 1
}

while (( $# > 0 )); do
  case "$1" in
    --repo)
      (( $# >= 2 )) || fail "--repo requires a path"
      repo="$2"
      shift 2
      ;;
    --remote)
      (( $# >= 2 )) || fail "--remote requires a name"
      remote="$2"
      shift 2
      ;;
    --message)
      (( $# >= 2 )) || fail "--message requires exact text"
      message="$2"
      shift 2
      ;;
    --all)
      choose_mode all
      shift
      ;;
    --tracked)
      choose_mode tracked
      shift
      ;;
    --staged)
      choose_mode staged
      shift
      ;;
    --path)
      (( $# >= 2 )) || fail "--path requires a path"
      choose_mode paths
      selected_paths+=("$2")
      shift 2
      ;;
    --push)
      push_requested=true
      shift
      ;;
    --allow-master)
      allow_master=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      (( $# == 0 )) || fail "unexpected positional arguments: $*"
      ;;
    *)
      fail "unknown argument: $1"
      ;;
  esac
done

[[ -d "$repo" ]] || fail "repository path does not exist: $repo"
cd "$repo"

root=$(command git rev-parse --show-toplevel 2>/dev/null) || fail "not inside a Git worktree: $repo"
cd "$root"
command git rev-parse --verify HEAD >/dev/null 2>&1 || fail "the repository has no commits yet"

branch=$(command git symbolic-ref --quiet --short HEAD 2>/dev/null) || fail "detached HEAD is not shippable"
if $allow_master; then
  $push_requested || fail "--allow-master requires --push"
  [[ "$branch" == master ]] || fail "--allow-master requires the current branch to be master"
fi
case "$branch" in
  main) fail "protected branch '$branch' is not shippable" ;;
  master)
    $allow_master || fail "protected branch 'master' requires an explicit push request with --push --allow-master"
    ;;
esac

for marker in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do
  marker_path=$(command git rev-parse --git-path "$marker")
  [[ ! -f "$marker_path" ]] || fail "Git operation in progress ($marker)"
done

for directory in rebase-merge rebase-apply; do
  operation_path=$(command git rev-parse --git-path "$directory")
  [[ ! -d "$operation_path" ]] || fail "Git operation in progress ($directory)"
done

[[ -z "$(command git ls-files -u)" ]] || fail "resolve index conflicts before shipping"

if [[ -n "$mode" ]]; then
  [[ -n "$message" ]] || fail "--message is required when committing"
elif [[ -n "$message" ]]; then
  fail "--message requires a staging mode"
elif ! $push_requested; then
  fail "choose a staging mode, --push, or both"
fi

if [[ "$mode" == paths && ${#selected_paths[@]} -eq 0 ]]; then
  fail "provide at least one --path"
fi

if [[ -n "$mode" ]]; then
  [[ -f "$pr_lint_script" ]] || fail "required pr-writing linter is missing: $pr_lint_script"
  message_file=$(command mktemp "${TMPDIR:-/tmp}/git-ship-message.XXXXXX") || fail "could not create a temporary commit message file"
  print -r -- "$message" >| "$message_file"

  if ! message_lint_output=$(command bash "$pr_lint_script" "$message_file" 2>&1); then
    [[ -z "$message_lint_output" ]] || print -u2 -- "$message_lint_output"
    fail "commit message failed pr-writing; Git state is unchanged"
  fi
  print -- "$message_lint_output"
  print -- "git-ship: message-lint=passed"
fi

if [[ -n "$mode" && "$mode" != staged ]]; then
  command git diff --cached --quiet || fail "the index already contains changes; use --staged after review or clear it before staging a new scope"
  staged_by_script=true

  case "$mode" in
    all)
      if ! command git add -A; then
        rollback_staging
        fail "staging failed"
      fi
      ;;
    tracked)
      if ! command git add -u; then
        rollback_staging
        fail "staging failed"
      fi
      ;;
    paths)
      if ! command git add --dry-run -- "${selected_paths[@]}" >/dev/null; then
        rollback_staging
        fail "one or more selected paths cannot be staged"
      fi
      if ! command git add -- "${selected_paths[@]}"; then
        rollback_staging
        fail "staging failed"
      fi
      ;;
  esac
fi

typeset -a sensitive_paths
sensitive_paths=()
while IFS= read -r -d '' staged_path; do
  if is_sensitive_path "$staged_path"; then
    sensitive_paths+=("$staged_path")
  fi
done < <(command git diff --cached --name-only -z)

if (( ${#sensitive_paths[@]} > 0 )); then
  print -u2 -- "${program_name}: refusing sensitive staged path(s):"
  for sensitive_path in "${sensitive_paths[@]}"; do
    print -u2 -- "  $sensitive_path"
  done
  rollback_staging
  fail "nothing was committed or pushed"
fi

if ! diff_check=$(command git diff --cached --check); then
  [[ -z "$diff_check" ]] || print -u2 -- "$diff_check"
  rollback_staging
  fail "staged diff validation failed; nothing was committed or pushed"
fi

print -- "git-ship: branch=$branch"

if [[ -n "$mode" ]]; then
  if command git diff --cached --quiet; then
    print -- "git-ship: commit=skipped (no staged changes)"
    staged_by_script=false
  else
    command git commit --cleanup=verbatim --file "$message_file"
    staged_by_script=false
    commit_sha=$(command git rev-parse HEAD)
    print -- "git-ship: commit=$commit_sha"
  fi
fi

if $push_requested; then
  [[ -n "$remote" && "$remote" != -* ]] || fail "invalid push remote name: $remote"
  command git check-ref-format "refs/remotes/$remote/placeholder" >/dev/null 2>&1 || fail "invalid push remote name: $remote"
  command git remote get-url --push "$remote" >/dev/null 2>&1 || fail "push remote '$remote' is not configured"

  if upstream=$(command git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null); then
    upstream_remote="${upstream%%/*}"
    [[ "$upstream_remote" == "$remote" ]] || fail "branch tracks '$upstream_remote', not requested remote '$remote'"
  fi

  command git push --set-upstream "$remote" "HEAD:refs/heads/$branch"

  local_head=$(command git rev-parse HEAD)
  remote_line=$(command git ls-remote --heads "$remote" "refs/heads/$branch") || fail "push completed but remote parity could not be checked"
  [[ -n "$remote_line" ]] || fail "push completed but remote branch was not found"
  remote_head="${remote_line%%[[:space:]]*}"
  [[ "$remote_head" == "$local_head" ]] || fail "remote parity failed: local and remote HEAD differ"

  print -- "git-ship: pushed=$remote/$branch"
  print -- "git-ship: remote-head=$remote_head (verified)"
fi
