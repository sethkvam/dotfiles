# Set up this repository on macOS

This is the canonical setup guide for an Apple Silicon or Intel Mac. Run the
steps in order and stop when a command fails. Package installation needs network
access; Homebrew may request macOS authorization. Review the personal software
selection in the Brewfile before installing.

The helpers resolve this checkout from their own location. They do not require
`DOTFILES_DIR`, `STOW_DIR`, or `BREW_DIR` in a shell startup file.

## 1. Install prerequisites and clone

On a new Mac, run `xcode-select --install` and finish the Command Line Tools
dialog before continuing. Install Homebrew using the instructions at
[brew.sh](https://brew.sh/), then expose the appropriate prefix:

```bash
if [ -x /opt/homebrew/bin/brew ]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [ -x /usr/local/bin/brew ]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi
brew --version
git clone https://github.com/sethkvam/dotfiles.git "$HOME/.dotfiles"
cd "$HOME/.dotfiles"
brew install stow mise
```

For an existing checkout, use its directory and skip the clone. Do not clone
over an existing directory. The retired `install-UNTESTED.sh` only points here.

## 2. Restore language runtimes

Install just the runtime/package-manager settings first. They are needed before
the Brewfile's npm and uv entries can be restored:

```bash
stow --simulate --no-folding --dir="$PWD/STOWED" --target="$HOME" mise npm uv
stow --no-folding --dir="$PWD/STOWED" --target="$HOME" mise npm uv
mise trust "$PWD/STOWED/mise/.config/mise/config.toml"
mise install
mise exec -- python3 --version
mise exec -- node --version
mise exec -- bun --version
```

If Stow reports a conflict, inspect that specific destination, save its contents
outside this checkout, and move it aside only after deciding which settings to
keep. Repeat the preview until it succeeds. Do not use `--adopt` for generated
or private files. The same conflict handling applies to step 4.

`mise install` restores the versions declared in the tracked config. The uv
policy uses installed Python and disables implicit Python downloads, so run
Python-tool installation under `mise exec`.
[mise install documentation](https://mise.jdx.dev/cli/install.html)

## 3. Install packages and Oh My Zsh

```bash
mise exec -- bash _scripts/brewfile-install.sh
if [ ! -e "$HOME/.oh-my-zsh" ]; then
  git clone https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
fi
test -f "$HOME/.oh-my-zsh/oh-my-zsh.sh"
```

The Brewfile helper uses `--no-upgrade`: it installs missing entries without
upgrading existing packages. It never runs cleanup. This flag does not lock
Homebrew package versions.
[Homebrew Bundle documentation](https://docs.brew.sh/Brew-Bundle-and-Brewfile)

The manual Oh My Zsh clone leaves your existing `.zshrc` alone; Stow installs this
repository's shell config and `seths` theme next.
[Oh My Zsh manual installation](https://github.com/ohmyzsh/ohmyzsh#manual-installation)

## 4. Separate local settings and install links

Run these on both new and existing machines:

For an existing installation, quit ChatGPT/Codex Desktop and other Codex clients
before the migration command so they cannot write settings during the copy.

This branch prepares the migration. The legacy Codex config source remains
tracked until the operator completes the cutover. Existing live
links remain active until the helper runs; ignore rules do not remove Git
tracking. Retire those sources only after verifying the local files and backups.

```bash
mise exec -- python3 -B _scripts/local-config.py --simulate
mise exec -- python3 -B _scripts/local-config.py
bash _scripts/stowfile.sh --simulate
bash _scripts/stowfile.sh
mise exec -- bash _scripts/bun-global-install.sh
```

`local-config.py` seeds missing Codex settings, Git identity overrides, and
`.zshrc.local`. Existing regular files remain unchanged. Only links to this
checkout's known legacy sources are detached, with their complete original
contents backed up under `~/.local/state/dotfiles/backups/<timestamp>/`.
Codex's complete current config, including application writes and uncommitted
edits, becomes a regular local file.

Migrate while the legacy source files still exist, before removing them or
pulling a change that removes them. A broken legacy link is an error: restore
its contents from a local backup before rerunning setup. Never replace a broken
Codex config link with the seed and assume the previous settings were recovered.

Stow links authored hooks, the existing hooks backup, named profiles, rules,
skills, tool source, and the watcher LaunchAgent. Its ignore rules exclude the
local base config, including the legacy copy left during migration.

The Stow runner includes the theme and uses `--no-folding`, so runtime directories
stay real. It does not reload your shell or launch background services. Bun's
manifest restores exact global CLI versions and explicitly reviewed postinstall
scripts; see [JavaScript tooling](../STOWED/npm/readme.md).

## 5. Finish host settings and verify

Set your author identity in `~/.gitconfig.personal` (included by the seeded
`~/.gitconfig.local`). Add work-specific include rules to `.gitconfig.local` when
needed. Keep tool paths, tokens, and installer additions in `~/.zshrc.local`.
Review `~/.ssh/config` for your SSH and 1Password agent choices before use.

Open a new login terminal after installation, then run from the checkout root:

```bash
command -v mise python3 node bun stow sfw
python3 -B _scripts/check.py
brew bundle check --no-upgrade --file=homebrew/Brewfile
git config --show-origin --get user.name
git config --show-origin --get user.email
```

A successful repository check covers fixture tests and source integrity. A
clean-machine package install, shell login, app sign-in, hook trust, privacy
permissions, and notifications still need acceptance on that Mac. The helpers
are tested on disposable targets; a complete fresh macOS install has not been
run as part of this change.

Sign in to Codex and configure plugins/MCP servers on each host. Review the linked
Bash hook when Codex asks to trust it. The model profiles remain shared files;
the [profile guide](../docs/agents/model-profiles.md) explains selection.

### Shared instructions and Orca skills

`STOWED/agents/.agents/AGENTS.md` is the canonical global instruction file.
`STOWED/agents/.codex/AGENTS.md` is a relative symlink to it, so Codex loads the
same content through `~/.codex/AGENTS.md` without a second copy or a prompt-time
include. After installation, `codex debug prompt-input "instruction smoke"`
should include the shared todo-capture, GitHub diagnostics, and progress rules.
Start a fresh Codex session or Desktop task to load the updated instructions and
skill catalog.

The local `orca-orchestration` and `orca-computer-use` skills apply to selected
Orca workflows. Their adapter names differ from the upstream runtime guide names
(`orca skills get orchestration` and `orca skills get computer-use`). They are
maintained here and excluded from the upstream skill updater lock. When migrating
an existing installation, preserve any local edits before replacing old
`orchestration` and `computer-use` skill copies with the renamed Stow sources.

## Configuration ownership

This table describes ownership after the local migration runs on a host.

| Owner | Files | Update behavior |
| --- | --- | --- |
| Git and Stow | Shell/Git defaults, authored Codex hooks and existing hooks backup, named profiles, rules, skills, tool source, and watcher LaunchAgent | Live files are linked into the repository. Review their changes with Git. |
| Local seed templates | `_templates/codex/config.toml`, `_templates/zshrc.local`, Git local example | Seed missing local settings only. Changing a seed affects future installations; existing settings are changed deliberately on the host. |
| Portable reference templates | Other `_templates/codex/*` files | Optional references; setup keeps the authored Stow hooks. |
| Host and applications | `~/.codex/config.toml`, Git identity overrides, `.zshrc.local`, credentials, databases, downloaded plugins, and runtime state | Remain local and untracked. |

Keep chosen model/reasoning defaults, approval and sandbox preferences, feature
and memory settings, and portable MCP servers in the Codex seed. Project trust
entries, hook trust hashes, desktop state, machine paths, app-managed plugin
registrations, and MCP servers that need a host install (such as 1Password) stay
in the installed local config. [ADR 0003](../docs/adr/0003-host-owned-codex-base-config.md)
records the selection rule. Intentional changes to an existing machine are
made in `~/.codex/config.toml`; a seed update does not merge into that file.

To see where this machine has drifted from the seed, run the read-only check.
It compares only the seed's keys, ignores app-written sections and the
often-changed `model_reasoning_effort`, and exits 1 on drift. Values stay hidden unless you pass `--show-values`:

```bash
mise exec -- python3 -B _scripts/local-config-drift-check.py
```

Copy a setting into the seed when future machines should share it, or into
`~/.codex/config.toml` when this machine should follow the seed.

Local migration backups can contain private values. Keep them on this machine.
Restore host settings to their regular home files, keeping them separate from
the shared Stow sources.

## Optional projects and services

- [Codex limit watcher](codex-limit-watch.md): Stow links the tracked LaunchAgent,
  which finds the watcher under `$HOME` on any machine. Setup and Stow leave
  service activation to the operator.
- [Blender MCP validation](validation.md#blender-mcp): initialize the submodule
  from the private `sethkvam/blender_mcp` development copy and restore its
  environment separately. GitHub access is required. The Brewfile's `blender-mcp-server`
  uv tool is a different upstream project from the `blender_mcp` submodule.
- [Operational guides](README.md): configure Messages, issue trackers, and other
  account-dependent tools when needed.
- Rust: the Brewfile installs `rustup`; choose a toolchain with `rustup` when a
  project needs it. macOS defaults, keyboard imports, and VPS scripts stay manual.

## Maintain the Brewfile

```bash
bash _scripts/brewfile-update.sh
git diff -- homebrew/Brewfile
```

The exporter writes a temporary file beside the original, checks for nonempty
output, asks Homebrew to parse it, and renames it into place only after success.
Failed exports and handled interruptions leave the original intact. A successful
snapshot may still add machine-specific packages or change declarations; review
the diff before committing. Both Brewfile helpers accept one optional explicit
Brewfile path and work from any current directory.
