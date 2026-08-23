---
name: git-ship
description: Deterministically stage, commit, and optionally push Git changes when the user asks to add, commit, push, publish, or ship a feature branch. Preserve an explicit commit message or infer one for routine natural-language publication. Do not use for merges, rebases, force pushes, main or master, or pull requests.
---

# Git Ship

Use the bundled Zsh script as the transaction engine. Hooks remain independent guardrails.

## Translate the request

Use an explicit commit message verbatim. When a commit is requested without one, follow [message inference](references/message-inference.md) before running the transaction script.

Choose one staging mode:

- `--all`: all tracked and untracked changes (`git add -A`).
- `--tracked`: modifications and deletions to tracked files (`git add -u`).
- `--staged`: commit the already-staged index without staging anything else.
- `--path <path>`: stage only exact user-selected paths; repeat for multiple paths.

Add `--push` only when the user explicitly says push, publish, or ship. A push-only request needs no staging mode or message.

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
```

Use `--remote <name>` only when the user identifies a non-`origin` destination. Let Codex surface its normal approval boundary when `--push` needs network access; never bypass or weaken that boundary.

The script refuses detached or protected branches, in-progress Git operations, conflicts, a pre-populated index before new staging, sensitive filenames, mismatched upstream remotes, force pushes, and remote parity failures. Do not replace a refusal with equivalent raw Git commands. Report the refusal and the preserved repository state.

On success, report the branch, commit SHA or skipped commit, remote name when pushed, and verified remote parity. Do not create a pull request unless separately requested.
