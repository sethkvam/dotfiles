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
  deny 'rm is disabled for agent commands; use /usr/bin/trash -- <paths> instead'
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

if [[ $SCAN =~ $FILE_OPERATION_RE ]]; then
  PATH_SCAN=${SCAN//$'\n'/ }
  PATH_SCAN=${PATH_SCAN//\$\{HOME\}/$HOME}
  PATH_SCAN=${PATH_SCAN//\$HOME/$HOME}
  read -r -a TOKENS <<<"$PATH_SCAN"
  FILE_COMMAND_SEEN=false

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

    case $token in
      \~) token=$HOME ;;
      \~/*) token=$HOME/${token#\~/} ;;
    esac

    if [[ $FILE_COMMAND_SEEN == false ]]; then
      case $token in
        rm|mv|rsync|shred|trash|*/bin/rm|*/bin/mv|*/bin/rsync|*/bin/shred|*/bin/trash)
          FILE_COMMAND_SEEN=true
          continue
          ;;
      esac
    fi

    if [[ $token == ../* || $token == */../* || $token == */.. ]]; then
      deny 'destructive file operation escapes the working directory'
    fi

    if [[ $token == /* ]]; then
      if [[ $CWD == / || $token == "$CWD" || $token == "$CWD/"* ]]; then
        continue
      fi
      deny "destructive file operation targets a path outside $CWD"
    fi
  done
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
