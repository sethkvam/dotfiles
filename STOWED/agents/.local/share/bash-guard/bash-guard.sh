#!/bin/bash

set -euo pipefail

deny() {
  printf 'Blocked: %s\n' "$1" >&2
  exit 2
}

if ! command -v jq >/dev/null 2>&1; then
  deny 'jq is required to inspect commands safely'
fi

INPUT=''
IFS= read -r -d '' INPUT || true

if ! CMD=$(jq -er \
  '.tool_input.command | select(type == "string" and length > 0)' \
  <<<"$INPUT" 2>/dev/null); then
  deny 'hook input must contain a nonempty string tool_input.command'
fi

if ! CWD=$(jq -er \
  '.cwd | select(type == "string" and length > 0 and startswith("/"))' \
  <<<"$INPUT" 2>/dev/null); then
  deny 'hook input must contain an absolute cwd string'
fi

if [[ $CWD != / ]]; then
  CWD=${CWD%/}
fi

# Removing quote characters lets the policy recognize commands nested inside
# common shell wrappers without evaluating or otherwise executing the input.
SCAN=${CMD//\"/ }
SCAN=${SCAN//\'/ }

PRIVILEGED_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?(sudo|doas|diskutil|mkfs([.][A-Za-z0-9_-]+)?)([;&|()[:space:]]|$)'
DD_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?dd([;&|()[:space:]]|$)'
DEVICE_OUTPUT_RE='(^|[[:space:]])of=/dev/[^;&|()[:space:]]+'

if [[ $SCAN =~ $PRIVILEGED_RE ]]; then
  deny 'privileged or filesystem-management command'
fi

if [[ $SCAN =~ $DD_RE && $SCAN =~ $DEVICE_OUTPUT_RE ]]; then
  deny 'dd targeting a device'
fi

RM_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?rm([;&|()[:space:]]|$)'

if [[ $SCAN =~ $RM_RE ]]; then
  deny "rm is disabled for agent commands; move files aside with mv <paths> \"\$TMPDIR/\""
fi

GIT_FORCE_PUSH_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?git([^;&|()]*)[[:space:]]push([^;&|()]*)(--force([=][^;&|()[:space:]]*)?|--force-with-lease([=][^;&|()[:space:]]*)?|--force-if-includes|-f)([;&|()[:space:]]|$)'
GIT_RESET_HARD_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?git([^;&|()]*)[[:space:]]reset([^;&|()]*)[[:space:]]--hard([;&|()[:space:]]|$)'
GIT_CLEAN_FORCE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?git([^;&|()]*)[[:space:]]clean([^;&|()]*)(-[A-Za-z]*f[A-Za-z]*|--force)([;&|()[:space:]]|$)'
GIT_BRANCH_DELETE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?git([^;&|()]*)[[:space:]]branch([^;&|()]*)(-D|-d|--delete)([;&|()[:space:]]|$)'
GIT_CHECKOUT_DISCARD_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?git([^;&|()]*)[[:space:]]checkout([^;&|()]*)[[:space:]]--([;&|()[:space:]]|$)'
GIT_RESTORE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?git([^;&|()]*)[[:space:]]restore([;&|()[:space:]]|$)'

if [[ $SCAN =~ $GIT_FORCE_PUSH_RE ]]; then
  deny 'force push must be performed manually'
fi

if [[ $SCAN =~ $GIT_RESET_HARD_RE ]]; then
  deny 'hard reset must be performed manually'
fi

if [[ $SCAN =~ $GIT_CLEAN_FORCE_RE ]]; then
  deny 'forced Git cleanup must be performed manually'
fi

if [[ $SCAN =~ $GIT_BRANCH_DELETE_RE ]]; then
  deny 'branch deletion must be performed manually'
fi

if [[ $SCAN =~ $GIT_CHECKOUT_DISCARD_RE || $SCAN =~ $GIT_RESTORE_RE ]]; then
  deny 'discarding working-tree changes must be performed manually'
fi

GH_PR_MERGE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?gh([^;&|()]*)[[:space:]]pr[[:space:]]+merge([;&|()[:space:]]|$)'
GH_REPO_DELETE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?gh([^;&|()]*)[[:space:]]repo[[:space:]]+delete([;&|()[:space:]]|$)'
GH_RELEASE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?gh([^;&|()]*)[[:space:]]release[[:space:]]+(create|delete|upload)([;&|()[:space:]]|$)'

if [[ $SCAN =~ $GH_PR_MERGE_RE ]]; then
  deny 'pull request merge must be performed manually'
fi

if [[ $SCAN =~ $GH_REPO_DELETE_RE ]]; then
  deny 'repository deletion must be performed manually'
fi

if [[ $SCAN =~ $GH_RELEASE_RE ]]; then
  deny 'release mutation must be performed manually'
fi

NPM_PUBLISH_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?(npm|pnpm)[[:space:]]+(publish|unpublish)([;&|()[:space:]]|$)'
YARN_PUBLISH_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?yarn[[:space:]]+(publish|npm[[:space:]]+publish)([;&|()[:space:]]|$)'
LANGUAGE_PUBLISH_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?(cargo|poetry|uv)[[:space:]]+publish([;&|()[:space:]]|$)'
GEM_PUBLISH_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?gem[[:space:]]+(push|yank)([;&|()[:space:]]|$)'
TWINE_PUBLISH_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?twine[[:space:]]+upload([;&|()[:space:]]|$)'
PYTHON_TWINE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?python3?[[:space:]]+-m[[:space:]]+twine[[:space:]]+upload([;&|()[:space:]]|$)'
CONTAINER_PUSH_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?(docker|podman)[[:space:]]+push([;&|()[:space:]]|$)'

if [[ $SCAN =~ $NPM_PUBLISH_RE || $SCAN =~ $YARN_PUBLISH_RE ||
      $SCAN =~ $LANGUAGE_PUBLISH_RE || $SCAN =~ $GEM_PUBLISH_RE ||
      $SCAN =~ $TWINE_PUBLISH_RE || $SCAN =~ $PYTHON_TWINE_RE ||
      $SCAN =~ $CONTAINER_PUSH_RE ]]; then
  deny 'artifact publishing must be performed manually'
fi

INFRA_DESTROY_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?(terraform|tofu|pulumi)[[:space:]]+destroy([;&|()[:space:]]|$)'
KUBECTL_DELETE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?kubectl[[:space:]]+delete([;&|()[:space:]]|$)'
HELM_UNINSTALL_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?helm[[:space:]]+uninstall([;&|()[:space:]]|$)'
CDK_DESTROY_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?cdk[[:space:]]+destroy([;&|()[:space:]]|$)'
SERVERLESS_REMOVE_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?serverless[[:space:]]+remove([;&|()[:space:]]|$)'

if [[ $SCAN =~ $INFRA_DESTROY_RE || $SCAN =~ $KUBECTL_DELETE_RE ||
      $SCAN =~ $HELM_UNINSTALL_RE || $SCAN =~ $CDK_DESTROY_RE ||
      $SCAN =~ $SERVERLESS_REMOVE_RE ]]; then
  deny 'destructive infrastructure command must be performed manually'
fi

FILE_OPERATION_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?(rm|mv|rsync|shred|trash)([;&|()[:space:]]|$)'

# A heredoc body is data for its command, so the path check skips it, unless a
# shell, ssh, eval, source or xargs on the same line could run it as commands.
HEREDOC_RE='(^|[^<])<<-?[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)'
HEREDOC_RUNNER_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?(sh|bash|zsh|dash|ksh|fish|ssh|eval|source|xargs)([;&|()[:space:]]|$)'
OP_SCAN=''
PENDING_DELIMS=''

while IFS= read -r line || [[ -n $line ]]; do
  if [[ -n $PENDING_DELIMS ]]; then
    delim=${PENDING_DELIMS%% *}
    if [[ ${line#"${line%%[!$'\t']*}"} == "$delim" ]]; then
      PENDING_DELIMS=${PENDING_DELIMS#"$delim"}
      PENDING_DELIMS=${PENDING_DELIMS# }
    fi
    continue
  fi

  OP_SCAN+="$line"$'\n'
  rest=$line
  while [[ $rest =~ $HEREDOC_RE ]]; do
    match=${BASH_REMATCH[0]}
    delim=${BASH_REMATCH[2]}
    if [[ ! $line =~ $HEREDOC_RUNNER_RE ]]; then
      PENDING_DELIMS+="${PENDING_DELIMS:+ }$delim"
    fi
    rest=${rest#*"$match"}
  done
done <<<"${SCAN//$'\\\n'/ }"

# Agent scratch space: Claude Code's per-user sandbox temp, and this process's
# TMPDIR unless that is a shared temp root.
TEMP_ROOTS=("/tmp/claude-$UID" "/private/tmp/claude-$UID")
HOOK_TMPDIR=${TMPDIR:-}
HOOK_TMPDIR=${HOOK_TMPDIR%/}
case $HOOK_TMPDIR in
  ''|/tmp|/private/tmp|/var/tmp|/private/var/tmp) ;;
  /var/*) TEMP_ROOTS+=("$HOOK_TMPDIR" "/private$HOOK_TMPDIR") ;;
  /*) TEMP_ROOTS+=("$HOOK_TMPDIR") ;;
esac

# Paths are checked only within a command that contains a file operation, split
# at ;, &, | and newlines. Command and process substitution, backquotes and
# xargs can carry a path into another command, so they keep the call whole.
check_file_command() {
  local has_operation=false token root

  for token in "$@"; do
    case $token in
      rm|mv|rsync|shred|trash|*/bin/rm|*/bin/mv|*/bin/rsync|*/bin/shred|*/bin/trash)
        has_operation=true ;;
    esac
  done
  [[ $has_operation == true ]] || return 0

  for token in "$@"; do
    case $token in
      */bin/rm|*/bin/mv|*/bin/rsync|*/bin/shred|*/bin/trash) continue ;;
    esac

    if [[ $token == ../* || $token == */../* || $token == */.. ]]; then
      deny 'destructive file operation escapes the working directory'
    fi

    if [[ $token == /* ]]; then
      if [[ $CWD == / || $token == "$CWD" || $token == "$CWD/"* ]]; then
        continue
      fi
      for root in "${TEMP_ROOTS[@]}"; do
        if [[ $token == "$root" || $token == "$root/"* ]]; then
          continue 2
        fi
      done
      deny "destructive file operation targets a path outside $CWD"
    fi
  done
}

if [[ $OP_SCAN =~ $FILE_OPERATION_RE ]]; then
  PATH_SCAN=${OP_SCAN//\$\{HOME\}/$HOME}
  PATH_SCAN=${PATH_SCAN//\$HOME/$HOME}
  PATH_SCAN=${PATH_SCAN//>&/>}
  PATH_SCAN=${PATH_SCAN//<&/<}
  PATH_SCAN=${PATH_SCAN//&>/>}

  XARGS_RE='(^|[;&|()[:space:]])(/[^;&|()[:space:]]*/)?xargs([;&|()[:space:]]|$)'
  SUBSTITUTION_RE='\$\(([^(]|$)|[<>]\('
  if [[ $PATH_SCAN == *\`* || $PATH_SCAN =~ $SUBSTITUTION_RE || $PATH_SCAN =~ $XARGS_RE ]]; then
    PATH_SCAN=${PATH_SCAN//$'\n'/ }
    SPLIT_COMMANDS=false
  else
    SPLIT_COMMANDS=true
    PATH_SCAN=${PATH_SCAN//$'\n'/ ; }
    PATH_SCAN=${PATH_SCAN//;/ ; }
    PATH_SCAN=${PATH_SCAN//&/ & }
    PATH_SCAN=${PATH_SCAN//|/ | }
  fi

  read -r -a TOKENS <<<"$PATH_SCAN"
  COMMAND_TOKENS=()

  for token in "${TOKENS[@]}"; do
    while [[ $token == [\;\&\|\(\)]* ]]; do
      token=${token:1}
    done

    while [[ -n $token ]]; do
      last=${token: -1}
      case $last in
        ';'|'&'|'|'|'('|')') token=${token%?} ;;
        *) break ;;
      esac
    done

    if [[ -z $token ]]; then
      [[ $SPLIT_COMMANDS == true ]] || continue
      check_file_command ${COMMAND_TOKENS[@]+"${COMMAND_TOKENS[@]}"}
      COMMAND_TOKENS=()
      continue
    fi

    case $token in
      \~) token=$HOME ;;
      \~/*) token=$HOME/${token#\~/} ;;
    esac

    COMMAND_TOKENS+=("$token")
  done

  check_file_command ${COMMAND_TOKENS[@]+"${COMMAND_TOKENS[@]}"}
fi

# Claude Code holds a Bash call that combines cd with a heredoc until its 120s
# timeout (56 of 57 such calls in a week of Later logs; 0 of 339 heredocs without
# cd). Codex runs this guard too and does not stall, so only a Claude Code
# transcript path enables the rule.
TRANSCRIPT=$(jq -r '.transcript_path // empty | select(type == "string")' \
  <<<"$INPUT" 2>/dev/null || true)
CD_RE=$'(^|[;&|(\n])[[:space:]]*cd([[:space:]]|$)'

if [[ $TRANSCRIPT == */.claude/projects/* && $CMD == *'<<'* && $SCAN =~ $CD_RE ]]; then
  deny 'Claude Code stalls a command that combines cd with a heredoc (<<) for 120s; run the heredoc in its own call with absolute paths and no cd, or write the script with the Write tool and run it by path'
fi

exit 0
