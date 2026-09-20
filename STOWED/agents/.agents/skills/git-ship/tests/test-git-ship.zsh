#!/bin/zsh

set -euo pipefail

test_directory="${0:A:h}"
ship_script="${test_directory:h}/scripts/git-ship.zsh"
test_root=$(mktemp -d "${TMPDIR:-/tmp}/git-ship-tests.XXXXXX")
trap 'rm -rf -- "$test_root"' EXIT

passed=0

pass() {
  passed=$((passed + 1))
  print -- "ok $passed - $1"
}

fail_test() {
  print -u2 -- "not ok - $1"
  exit 1
}

assert_fails() {
  local description="$1"
  shift
  if "$@" >"$test_root/command.out" 2>&1; then
    print -u2 -- "expected failure: $description"
    print -u2 -- "$(<"$test_root/command.out")"
    exit 1
  fi
}

assert_contains() {
  local needle="$1"
  local file="$2"
  command grep -F -- "$needle" "$file" >/dev/null || fail_test "missing '$needle' in $file"
}

new_fixture() {
  local name="$1"
  fixture_repo="$test_root/$name"
  fixture_remote="$test_root/$name.git"

  command git init --quiet --bare "$fixture_remote"
  command git init --quiet --initial-branch=main "$fixture_repo"
  command git -C "$fixture_repo" config user.name "Git Ship Tests"
  command git -C "$fixture_repo" config user.email "git-ship-tests@example.invalid"
  print -- "initial" >"$fixture_repo/README.md"
  command git -C "$fixture_repo" add README.md
  command git -C "$fixture_repo" commit --quiet --message "chore: initial"
  command git -C "$fixture_repo" remote add origin "$fixture_remote"
  command git -C "$fixture_repo" push --quiet --set-upstream origin main
}

new_fixture protected
print -- "change" >>"$fixture_repo/README.md"
assert_fails "protected branch" zsh "$ship_script" --repo "$fixture_repo" --all --message "Commit the protected change"
assert_contains "protected branch 'main'" "$test_root/command.out"
command git -C "$fixture_repo" diff --cached --quiet || fail_test "protected branch staged changes"
pass "rejects main before staging"

assert_fails "master exception on main" zsh "$ship_script" --repo "$fixture_repo" --all --message "Commit the protected change" --push --allow-master
command git -C "$fixture_repo" diff --cached --quiet || fail_test "master exception staged changes on main"
pass "master exception does not allow main"

new_fixture master
command git -C "$fixture_repo" branch --move master
command git -C "$fixture_repo" push --quiet --set-upstream origin master
initial_head=$(command git -C "$fixture_repo" rev-parse HEAD)
print -- "change" >>"$fixture_repo/README.md"
assert_fails "master without opt-in" zsh "$ship_script" --repo "$fixture_repo" --all --message "Update master explicitly" --push
assert_contains "protected branch 'master'" "$test_root/command.out"
assert_fails "master push-only without opt-in" zsh "$ship_script" --repo "$fixture_repo" --push
assert_contains "protected branch 'master'" "$test_root/command.out"
command git -C "$fixture_repo" diff --cached --quiet || fail_test "master refusal staged changes"
[[ "$(command git -C "$fixture_repo" rev-parse HEAD)" == "$initial_head" ]] || fail_test "master refusal committed changes"
[[ "$(command git --git-dir="$fixture_remote" rev-parse refs/heads/master)" == "$initial_head" ]] || fail_test "master refusal changed remote"
pass "master commit-and-push and push-only require opt-in"

assert_fails "master opt-in without push" zsh "$ship_script" --repo "$fixture_repo" --all --message "Update master explicitly" --allow-master
assert_contains "--allow-master requires --push" "$test_root/command.out"
command git -C "$fixture_repo" diff --cached --quiet || fail_test "missing push staged changes"
pass "master opt-in requires push before staging"

zsh "$ship_script" --repo "$fixture_repo" --all --message "Update master explicitly" --push --allow-master >"$test_root/master-commit-push.out"
local_head=$(command git -C "$fixture_repo" rev-parse HEAD)
[[ "$local_head" != "$initial_head" ]] || fail_test "master change was not committed"
[[ "$(command git --git-dir="$fixture_remote" rev-parse refs/heads/master)" == "$local_head" ]] || fail_test "master remote HEAD mismatch"
[[ -z "$(command git -C "$fixture_repo" status --porcelain)" ]] || fail_test "master commit left changes"
assert_contains "remote-head=$local_head (verified)" "$test_root/master-commit-push.out"
pass "explicit master commit-and-push verifies remote parity"

print -- "another change" >>"$fixture_repo/README.md"
command git -C "$fixture_repo" commit --quiet --all --message "Update master again"
local_head=$(command git -C "$fixture_repo" rev-parse HEAD)
zsh "$ship_script" --repo "$fixture_repo" --push --allow-master >"$test_root/master-push-only.out"
[[ "$(command git -C "$fixture_repo" rev-parse HEAD)" == "$local_head" ]] || fail_test "master push-only created a commit"
[[ "$(command git --git-dir="$fixture_remote" rev-parse refs/heads/master)" == "$local_head" ]] || fail_test "master push-only remote HEAD mismatch"
assert_contains "remote-head=$local_head (verified)" "$test_root/master-push-only.out"
pass "explicit master push-only publishes existing commits"

command git -C "$fixture_repo" switch --quiet --detach
assert_fails "master opt-in with detached HEAD" zsh "$ship_script" --repo "$fixture_repo" --push --allow-master
assert_contains "detached HEAD" "$test_root/command.out"
pass "master opt-in preserves detached HEAD guard"

command git -C "$fixture_repo" switch --quiet master
print -- "secret" >"$fixture_repo/.env"
assert_fails "master opt-in with sensitive path" zsh "$ship_script" --repo "$fixture_repo" --all --message "Add the unsafe file" --push --allow-master
assert_contains "refusing sensitive staged path(s)" "$test_root/command.out"
command git -C "$fixture_repo" diff --cached --quiet || fail_test "master sensitive refusal left changes staged"
[[ "$(command git -C "$fixture_repo" rev-parse HEAD)" == "$local_head" ]] || fail_test "master sensitive refusal created a commit"
[[ "$(command git --git-dir="$fixture_remote" rev-parse refs/heads/master)" == "$local_head" ]] || fail_test "master sensitive refusal changed remote"
pass "master opt-in preserves sensitive path guard"

new_fixture invalid-message
command git -C "$fixture_repo" switch --quiet --create feat/invalid-message
print -- "change" >>"$fixture_repo/README.md"
assert_fails "invalid commit message" zsh "$ship_script" --repo "$fixture_repo" --all --message "fixed things."
assert_contains "commit message failed pr-writing" "$test_root/command.out"
command git -C "$fixture_repo" diff --cached --quiet || fail_test "invalid message staged changes"
[[ "$(command git -C "$fixture_repo" status --porcelain)" == " M README.md" ]] || fail_test "invalid message changed the worktree"
pass "rejects a message before staging"

new_fixture all-push
command git -C "$fixture_repo" switch --quiet --create feat/all-push
print -- "change" >>"$fixture_repo/README.md"
print -- "new" >"$fixture_repo/new.txt"
all_push_message=$'Add all requested changes\n\nThe transaction includes each requested file in one reviewed commit.'
zsh "$ship_script" --repo "$fixture_repo" --all --message "$all_push_message" --push >"$test_root/all-push.out"
[[ "$(command git -C "$fixture_repo" log -1 --format=%B)" == "$all_push_message" ]] || fail_test "commit message changed"
[[ -z "$(command git -C "$fixture_repo" status --porcelain)" ]] || fail_test "all mode left changes"
local_head=$(command git -C "$fixture_repo" rev-parse HEAD)
remote_head=$(command git --git-dir="$fixture_remote" rev-parse refs/heads/feat/all-push)
[[ "$local_head" == "$remote_head" ]] || fail_test "remote HEAD mismatch"
assert_contains "message-lint=passed" "$test_root/all-push.out"
assert_contains "remote-head=$local_head (verified)" "$test_root/all-push.out"
pass "stages all, preserves a linted message, pushes, and verifies parity"

new_fixture tracked
command git -C "$fixture_repo" switch --quiet --create feat/tracked
print -- "change" >>"$fixture_repo/README.md"
print -- "untracked" >"$fixture_repo/untracked.txt"
zsh "$ship_script" --repo "$fixture_repo" --tracked --message "Update the tracked files" >"$test_root/tracked.out"
[[ "$(command git -C "$fixture_repo" log -1 --format=%B)" == "Update the tracked files" ]] || fail_test "tracked message changed"
[[ "$(command git -C "$fixture_repo" status --porcelain)" == "?? untracked.txt" ]] || fail_test "tracked mode included untracked file"
pass "tracked mode leaves untracked files alone"

new_fixture paths
command git -C "$fixture_repo" switch --quiet --create feat/paths
print -- "one" >"$fixture_repo/one.txt"
print -- "two" >"$fixture_repo/two.txt"
zsh "$ship_script" --repo "$fixture_repo" --path one.txt --message "Add the selected path" >"$test_root/paths.out"
command git -C "$fixture_repo" cat-file -e HEAD:one.txt || fail_test "selected path missing from commit"
if command git -C "$fixture_repo" cat-file -e HEAD:two.txt 2>/dev/null; then
  fail_test "unselected path was committed"
fi
[[ "$(command git -C "$fixture_repo" status --porcelain)" == "?? two.txt" ]] || fail_test "unselected path was not preserved"
pass "path mode commits only selected paths"

new_fixture sensitive-all
command git -C "$fixture_repo" switch --quiet --create feat/sensitive-all
print -- "secret" >"$fixture_repo/.env"
assert_fails "sensitive all" zsh "$ship_script" --repo "$fixture_repo" --all --message "Add the unsafe file"
assert_contains "refusing sensitive staged path(s)" "$test_root/command.out"
command git -C "$fixture_repo" diff --cached --quiet || fail_test "sensitive path remained staged"
[[ "$(command git -C "$fixture_repo" status --porcelain)" == "?? .env" ]] || fail_test "sensitive working file was not preserved"
pass "rejects sensitive paths and restores a newly populated index"

new_fixture safe-template
command git -C "$fixture_repo" switch --quiet --create feat/safe-template
print -- "TOKEN=replace-me" >"$fixture_repo/.env.example"
zsh "$ship_script" --repo "$fixture_repo" --all --message "Add the environment template" >"$test_root/safe-template.out"
command git -C "$fixture_repo" cat-file -e HEAD:.env.example || fail_test "safe environment template was not committed"
pass "allows a clearly marked environment template"

new_fixture sensitive-staged
command git -C "$fixture_repo" switch --quiet --create feat/sensitive-staged
print -- "secret" >"$fixture_repo/private.key"
command git -C "$fixture_repo" add private.key
assert_fails "sensitive staged" zsh "$ship_script" --repo "$fixture_repo" --staged --message "Add the unsafe key"
assert_contains "nothing was committed or pushed" "$test_root/command.out"
[[ "$(command git -C "$fixture_repo" diff --cached --name-only)" == "private.key" ]] || fail_test "existing staged index was changed"
pass "preserves an existing staged index on refusal"

new_fixture busy-index
command git -C "$fixture_repo" switch --quiet --create feat/busy-index
print -- "staged" >"$fixture_repo/staged.txt"
command git -C "$fixture_repo" add staged.txt
print -- "change" >>"$fixture_repo/README.md"
assert_fails "pre-populated index" zsh "$ship_script" --repo "$fixture_repo" --tracked --message "Update the mixed scope"
assert_contains "index already contains changes" "$test_root/command.out"
[[ "$(command git -C "$fixture_repo" diff --cached --name-only)" == "staged.txt" ]] || fail_test "pre-existing index was changed"
pass "rejects ambiguous staging over a populated index"

new_fixture operation
command git -C "$fixture_repo" switch --quiet --create feat/operation
merge_head_path=$(command git -C "$fixture_repo" rev-parse --git-path MERGE_HEAD)
print -- "$(command git -C "$fixture_repo" rev-parse HEAD)" >"$fixture_repo/$merge_head_path"
assert_fails "merge in progress" zsh "$ship_script" --repo "$fixture_repo" --push
assert_contains "Git operation in progress (MERGE_HEAD)" "$test_root/command.out"
pass "rejects an in-progress Git operation"

new_fixture push-only
command git -C "$fixture_repo" switch --quiet --create feat/push-only
print -- "local commit" >"$fixture_repo/local.txt"
command git -C "$fixture_repo" add local.txt
command git -C "$fixture_repo" commit --quiet --message "feat: local commit"
commit_count_before=$(command git -C "$fixture_repo" rev-list --count HEAD)
zsh "$ship_script" --repo "$fixture_repo" --push >"$test_root/push-only.out"
commit_count_after=$(command git -C "$fixture_repo" rev-list --count HEAD)
[[ "$commit_count_before" == "$commit_count_after" ]] || fail_test "push-only created a commit"
local_head=$(command git -C "$fixture_repo" rev-parse HEAD)
remote_head=$(command git --git-dir="$fixture_remote" rev-parse refs/heads/feat/push-only)
[[ "$local_head" == "$remote_head" ]] || fail_test "push-only remote HEAD mismatch"
pass "push-only publishes existing commits without creating one"

new_fixture upstream-mismatch
command git -C "$fixture_repo" switch --quiet --create feat/upstream-mismatch
print -- "local commit" >"$fixture_repo/local.txt"
command git -C "$fixture_repo" add local.txt
command git -C "$fixture_repo" commit --quiet --message "feat: local commit"
backup_remote="$test_root/upstream-mismatch-backup.git"
command git init --quiet --bare "$backup_remote"
command git -C "$fixture_repo" remote add backup "$backup_remote"
command git -C "$fixture_repo" push --quiet --set-upstream backup HEAD
assert_fails "upstream remote mismatch" zsh "$ship_script" --repo "$fixture_repo" --push --remote origin
assert_contains "branch tracks 'backup', not requested remote 'origin'" "$test_root/command.out"
if command git --git-dir="$fixture_remote" show-ref --verify --quiet refs/heads/feat/upstream-mismatch; then
  fail_test "mismatched remote received the branch"
fi
pass "rejects a push to a remote that differs from the configured upstream"

print -- "1..$passed"
