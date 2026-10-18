#!/bin/bash

set -uo pipefail

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)
GUARD=${BASH_GUARD_PATH:-"$REPO_ROOT/STOWED/agents/.local/share/bash-guard/bash-guard.sh"}
TEST_CWD=${BASH_GUARD_TEST_CWD:-"$REPO_ROOT"}
TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/bash-guard-test.XXXXXX")

trap 'rm -rf "$TMP_DIR"' EXIT

if [[ ! -x "$GUARD" ]]; then
  echo "ERROR: guard is not executable: $GUARD" >&2
  exit 2
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "ERROR: jq is required to construct test fixtures" >&2
  exit 2
fi

total=0
failed=0

run_payload_case() {
  local name=$1
  local expected=$2
  local payload=$3
  local actual

  total=$((total + 1))
  : >"$TMP_DIR/stdout"
  : >"$TMP_DIR/stderr"

  set +e
  printf '%s\n' "$payload" | "$GUARD" >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
  actual=$?
  set -e

  if [[ $actual -ne $expected ]]; then
    echo "FAIL: $name (expected exit $expected, got $actual)"
    if [[ -s "$TMP_DIR/stderr" ]]; then
      sed 's/^/  stderr: /' "$TMP_DIR/stderr"
    fi
    failed=$((failed + 1))
    return
  fi

  if [[ $expected -eq 2 && ! -s "$TMP_DIR/stderr" ]]; then
    echo "FAIL: $name (blocked without a reason on stderr)"
    failed=$((failed + 1))
    return
  fi

  echo "PASS: $name"
}

run_command_case() {
  local name=$1
  local expected=$2
  local command=$3
  local payload

  payload=$(jq -nc \
    --arg command "$command" \
    --arg cwd "$TEST_CWD" \
    '{tool_input: {command: $command}, cwd: $cwd}')
  run_payload_case "$name" "$expected" "$payload"
}

run_claude_command_case() {
  local name=$1
  local expected=$2
  local command=$3
  local payload

  payload=$(jq -nc \
    --arg command "$command" \
    --arg cwd "$TEST_CWD" \
    --arg transcript "$HOME/.claude/projects/bash-guard-test/session.jsonl" \
    '{tool_input: {command: $command}, cwd: $cwd, transcript_path: $transcript}')
  run_payload_case "$name" "$expected" "$payload"
}

run_rm_redirect_case() {
  local name=$1
  local command=$2
  local payload
  local actual

  payload=$(jq -nc \
    --arg command "$command" \
    --arg cwd "$TEST_CWD" \
    '{tool_input: {command: $command}, cwd: $cwd}')

  total=$((total + 1))
  : >"$TMP_DIR/stdout"
  : >"$TMP_DIR/stderr"

  set +e
  printf '%s\n' "$payload" | "$GUARD" >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
  actual=$?
  set -e

  if [[ $actual -ne 2 ]] || ! grep -qF "mv <paths> \"\$TMPDIR/\"" "$TMP_DIR/stderr"; then
    echo "FAIL: $name (expected exit 2 directing a move to \$TMPDIR, got $actual)"
    if [[ -s "$TMP_DIR/stderr" ]]; then
      sed 's/^/  stderr: /' "$TMP_DIR/stderr"
    fi
    failed=$((failed + 1))
    return
  fi

  echo "PASS: $name"
}

run_missing_dependency_case() {
  local name='missing jq fails closed'
  local payload
  local actual

  payload=$(jq -nc \
    --arg command 'git status' \
    --arg cwd "$TEST_CWD" \
    '{tool_input: {command: $command}, cwd: $cwd}')

  total=$((total + 1))
  : >"$TMP_DIR/stdout"
  : >"$TMP_DIR/stderr"

  set +e
  printf '%s\n' "$payload" | env PATH=/nonexistent "$GUARD" \
    >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
  actual=$?
  set -e

  if [[ $actual -ne 2 || ! -s "$TMP_DIR/stderr" ]]; then
    echo "FAIL: $name (expected exit 2 with stderr, got $actual)"
    if [[ -s "$TMP_DIR/stderr" ]]; then
      sed 's/^/  stderr: /' "$TMP_DIR/stderr"
    fi
    failed=$((failed + 1))
    return
  fi

  echo "PASS: $name"
}

run_payload_case 'malformed JSON fails closed' 2 '{bad'
run_payload_case 'missing command fails closed' 2 \
  "$(jq -nc --arg cwd "$TEST_CWD" '{tool_input: {}, cwd: $cwd}')"
run_payload_case 'missing cwd fails closed' 2 \
  "$(jq -nc '{tool_input: {command: "git status"}}')"
run_payload_case 'non-string command fails closed' 2 \
  "$(jq -nc --arg cwd "$TEST_CWD" '{tool_input: {command: 7}, cwd: $cwd}')"
run_missing_dependency_case
run_rm_redirect_case 'rm directs the agent to move files to TMPDIR' 'rm -rf .tmp/bash-guard-test'

# shellcheck disable=SC2016 # literal shell syntax is the input under test
BLOCKED_COMMANDS=(
  'sudo is blocked|sudo id'
  'absolute sudo is blocked|/usr/bin/sudo id'
  'doas is blocked|doas id'
  'disk utility is blocked|diskutil eraseDisk APFS Test disk9'
  'filesystem creation is blocked|mkfs.ext4 /dev/disk9'
  'device dd is blocked|dd if=/dev/zero of=/dev/disk9 bs=1m'
  'force push is blocked|git push --force origin main'
  'force push after ref is blocked|git push origin main --force'
  'force-with-lease is blocked|git push --force-with-lease origin main'
  'hard reset is blocked|git reset --hard HEAD~1'
  'forced clean is blocked|git clean -fdx'
  'forced branch deletion is blocked|git branch -D feature'
  'branch deletion is blocked|git branch --delete feature'
  'checkout discard is blocked|git checkout -- README.md'
  'restore discard is blocked|git restore README.md'
  'pull request merge is blocked|gh pr merge 42 --squash'
  'repository deletion is blocked|gh repo delete owner/repo --yes'
  'release creation is blocked|gh release create v1.0.0'
  'npm publishing is blocked|npm publish'
  'cargo publishing is blocked|cargo publish'
  'gem publishing is blocked|gem push package.gem'
  'Python publishing is blocked|twine upload dist/package.whl'
  'container publishing is blocked|docker push registry.example/app:1.0'
  'Terraform destruction is blocked|terraform destroy -auto-approve'
  'Kubernetes deletion is blocked|kubectl delete namespace production'
  'Helm uninstall is blocked|helm uninstall api --namespace production'
  'absolute cleanup outside cwd is blocked|rm -rf /tmp/bash-guard-outside'
  "home-relative cleanup is blocked|rm -rf \"\$HOME/bash-guard-outside\""
  'outside move is blocked|mv /tmp/bash-guard-outside /tmp/bash-guard-other'
  'outside rsync delete is blocked|rsync --delete /tmp/source/ /tmp/destination/'
  'outside shred is blocked|shred /tmp/bash-guard-outside'
  'outside Trash is blocked|/usr/bin/trash /tmp/bash-guard-outside'
  'cwd substring bypass is blocked|echo __TEST_CWD__; rm -rf /tmp/bash-guard-outside'
  'outside move after a separator is blocked|git status; mv .tmp/a /tmp/bash-guard-outside'
  'outside path from a subshell is blocked|mv .tmp/a $(echo x; echo /tmp/bash-guard-outside)'
  'outside path piped to xargs is blocked|echo /tmp/bash-guard-outside | xargs mv -t .tmp'
  "temp root escape is blocked|mv .tmp/a /tmp/claude-$UID/../bash-guard-outside"
  'other user temp root is blocked|mv .tmp/a /tmp/claude-99999/x'
  'move after a heredoc is blocked|cat > .tmp/a <<EOF'$'\n''text'$'\n''EOF'$'\n''mv .tmp/a /tmp/bash-guard-outside'
  'heredoc run by a shell is checked|bash <<EOF'$'\n''mv .tmp/a /tmp/bash-guard-outside'$'\n''EOF'
  'bash wrapper destructive command is blocked|bash -lc "git reset --hard HEAD"'
  'absolute shell wrapper privileged command is blocked|/bin/sh -c "sudo id"'
)

# shellcheck disable=SC2016 # literal shell syntax is the input under test
ALLOWED_COMMANDS=(
  'read-only Git is allowed|git status --short'
  'staging is allowed|git add README.md'
  'local commit is allowed|git commit -m test'
  'ordinary push reaches rules layer|git push origin feature'
  'test command is allowed|npm test'
  'build command is allowed|cargo build'
  'relative workspace Trash is allowed|/usr/bin/trash .tmp/bash-guard-test'
  "absolute workspace Trash is allowed|/usr/bin/trash $REPO_ROOT/.tmp/bash-guard-test"
  'move to TMPDIR is allowed|mv .tmp/a "$TMPDIR/"'
  "move into Claude temp is allowed|mv .tmp/a /tmp/claude-$UID/removed/a"
  "move into private Claude temp is allowed|mkdir -p /private/tmp/claude-$UID/r && mv .tmp/a /private/tmp/claude-$UID/r/"
  'path in another command is allowed|mv .tmp/a .tmp/b && grep -n x /etc/hosts | head -1'
  'path in a heredoc body is allowed|mv .tmp/a .tmp/b && python3 - <<'"'EOF'"$'\n''print(open("/etc/hosts").read())'$'\n''EOF'
  'arithmetic keeps commands separate|t=$SECONDS && mv .tmp/a .tmp/b && cp -R /etc/hosts .tmp/ && echo $((SECONDS-t))'
  'read-only GitHub inspection is allowed|gh pr view 42'
  'safe shell wrapper is allowed|bash -lc "git status --short"'
)

for entry in "${BLOCKED_COMMANDS[@]}"; do
  name=${entry%%|*}
  command=${entry#*|}
  command=${command/__TEST_CWD__/$TEST_CWD}
  run_command_case "$name" 2 "$command"
done

for entry in "${ALLOWED_COMMANDS[@]}"; do
  name=${entry%%|*}
  command=${entry#*|}
  run_command_case "$name" 0 "$command"
done

HEREDOC=$'python3 - <<\'EOF\'\nprint(1)\nEOF'
run_claude_command_case 'Claude cd before heredoc is blocked' 2 "cd web && $HEREDOC"
run_claude_command_case 'Claude cd after heredoc is blocked' 2 "$HEREDOC"$'\ncd web && npm test'
run_claude_command_case 'Claude heredoc without cd is allowed' 0 "$HEREDOC"
run_claude_command_case 'Claude cd without heredoc is allowed' 0 'cd web && npm test'
run_claude_command_case 'Claude cdk with heredoc is allowed' 0 "cdk synth; $HEREDOC"
run_command_case 'Codex cd with heredoc is allowed' 0 "cd web && $HEREDOC"

echo
echo "Result: $((total - failed))/$total passed"

if [[ $failed -ne 0 ]]; then
  exit 1
fi
