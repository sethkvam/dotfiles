---
name: git-ship
description: Deterministically stage, commit, and optionally push Git changes on feature branches or push directly to master when explicitly requested. Preserve an explicit commit message or infer one for routine natural-language publication. Do not use for merges, rebases, force pushes, main, or pull requests.
---

# Git Ship

Use the bundled Zsh script as the transaction engine. Hooks remain independent guardrails. Every commit must pass `$pr-writing` before the script stages changes.

## Translate the request

For every commit, use `$pr-writing` after inspecting the exact requested scope. Pass an explicit commit message verbatim to its gate; if it fails, stop and return the failures instead of silently rewriting the user's text. When a commit is requested without a message, follow [message inference](references/message-inference.md), then revise the inferred draft until `$pr-writing` accepts it. Push-only requests skip this step because they create no commit.

Choose one staging mode:

- `--all`: all tracked and untracked changes (`git add -A`).
- `--tracked`: modifications and deletions to tracked files (`git add -u`).
- `--staged`: commit the already-staged index without staging anything else.
- `--path <path>`: stage only exact user-selected paths; repeat for multiple paths.

Add `--push` only when the user explicitly says push, publish, or ship. A push-only request needs no staging mode or message.

When the user explicitly requests a direct push to `master`, add `--allow-master` with `--push`. This supports push-only and commit-and-push requests. A generic push request while on `master` does not authorize the exception; the request must identify `master` as the destination. An explicit request is sufficient without a second skill-level confirmation. `main` remains excluded.

## Run

Keep the shell working directory in the target repository. Invoke:

```zsh
zsh <skill-directory>/scripts/git-ship.zsh \
  --repo <repository> \
  --all \
  --message 'fix: supplied or inferred message' \
  --push
```

Other forms:

```zsh
zsh <skill-directory>/scripts/git-ship.zsh --repo <repository> --tracked --message 'docs: exact message'
zsh <skill-directory>/scripts/git-ship.zsh --repo <repository> --path README.md --message 'docs: exact message'
zsh <skill-directory>/scripts/git-ship.zsh --repo <repository> --push
zsh <skill-directory>/scripts/git-ship.zsh --repo <repository> --push --allow-master
```

Use `--remote <name>` only when the user identifies a non-`origin` destination. Let Codex surface its normal approval boundary when `--push` needs network access; never bypass or weaken that boundary.

The script resolves the sibling `$pr-writing` linter and gates the exact commit message before staging. It also refuses detached HEAD, `main`, `master` without the explicit push exception, in-progress Git operations, conflicts, a pre-populated index before new staging, sensitive filenames, mismatched upstream remotes, force pushes, and remote parity failures. Do not replace a refusal with equivalent raw Git commands. Report the refusal and the preserved repository state.

On success, report the branch, commit SHA or skipped commit, remote name when pushed, and verified remote parity. Do not create a pull request unless separately requested.
