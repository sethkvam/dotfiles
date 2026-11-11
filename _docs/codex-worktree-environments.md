# Codex worktree environments

Codex local environments prepare new Codex-managed worktrees and expose common
project actions in the desktop app. The configuration is tracked at
`.codex/environments/environment.toml`, so every checkout of this repository
uses the same definition.

## Dotfiles environment

When starting a worktree chat for this repository, select the **Dotfiles**
environment. Its setup script performs read-only prerequisite checks:

- `git`, `bash`, Python 3.11+, `jq`, `shellcheck`, and `stow` are available;
- the tracked Bash guard and its test harness exist and are executable.

Missing requirements stop setup with a list of the affected tools or files.
Setup does not install packages, use the network, run Stow, or change files in
the home directory.

The environment provides two actions in the Codex app:

- **Status** shows the current branch/status and all repository worktrees.
- **Validate** runs `python3 -B _scripts/check.py`: tracked AI-credit source
  checks, submodule metadata checks, Bash syntax checks, selected ShellCheck
  entry points, the Bash guard suite, the tracker's `go vet` and `go test`,
  every `_scripts/test-*.py` suite, and the context stack fixtures. It also
  needs Go, which the setup script does not check.
  Required skipped tests make validation fail; the web tests need permission
  to bind a temporary loopback port. See [validation](validation.md) for the
  separate Blender and host checks.

Environment setup runs only when Codex creates a new worktree. Adding or
changing the environment does not initialize an already-existing worktree.

## Reusable repository pattern

Keep each repository's environment small and specific to what a fresh checkout
needs:

1. Put the shared definition in `.codex/environments/environment.toml` at the
   project root opened in Codex.
2. Make setup repeatable. Install locked dependencies or generate disposable
   build artifacts only when the project actually requires them.
3. Fail with a useful message when a required tool or input is unavailable.
4. Add actions only for commands used regularly, such as status, tests, builds,
   or a development server.
5. Keep host-level configuration, global package installation, publication,
   deployment, and destructive cleanup out of automatic setup.

Setup commands run in each new worktree directory. Actions run in the Codex
integrated terminal for the selected checkout.

## Ignored local files

A managed worktree starts from tracked Git content. If a project requires an
ignored local file, list only that required path in a root `.worktreeinclude`.
For example:

```text
.env.local
config/development.json
```

Do not list tracked files. Do not copy credentials merely for convenience, and
never add a broad wildcard that could copy unrelated secrets. This dotfiles
repository does not need `.worktreeinclude`: its ignored `.env` is not required
by the environment or validation actions.

## Lifecycle

Use a managed worktree for an isolated chat and a permanent worktree only when
the checkout should remain as a long-lived project. Keep the default worktree
root and automatic retention unless disk usage or a separate-volume policy
creates a concrete reason to change them. Codex snapshots managed-worktree work
before automatic deletion, but important work should still be reviewed and
committed or handed off deliberately.

References:

- [Local environments](https://learn.chatgpt.com/docs/environments/local-environment)
- [Git worktrees](https://learn.chatgpt.com/docs/environments/git-worktrees)
