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

```bash
mise exec -- python3 -B _scripts/local-config.py --simulate
mise exec -- python3 -B _scripts/local-config.py
bash _scripts/stowfile.sh --simulate
bash _scripts/stowfile.sh
mise exec -- bash _scripts/bun-global-install.sh
```

`local-config.py` copies missing defaults into regular home-directory files.
Existing regular files are left untouched. Legacy symlinks to this checkout's
Codex settings, Git identity files, `.zshrc.local`, and watcher LaunchAgent are
replaced with regular files containing exactly the same bytes. Before migration,
it saves those contents under `~/.local/state/dotfiles/backups/<timestamp>/`.
If an update removed a known tracked source, it recovers the last committed
contents from this checkout's Git history and backs them up before detaching.
It fails on unrelated or unrecoverable symlinks and folded parent directories before
applying planned changes. Run it from the checkout those old links reference.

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

Sign in to Codex and configure plugins/MCP servers on each host. Review the seeded
Bash hook when Codex asks to trust it. The model profiles remain shared files;
the [profile guide](../docs/agents/model-profiles.md) explains selection.

## Configuration ownership

| Owner | Files | Update behavior |
| --- | --- | --- |
| Git and Stow | Shell/Git defaults, named Codex profiles, rules, skills, local tool source | Edit the repository; linked defaults change with it. |
| Git seed templates | `_templates/codex/*`, `_templates/zshrc.local`, Git local example | Used only for missing files; never merged over existing settings. |
| Host and applications | `~/.codex/config.toml`, `hooks.json`, project trust, plugin state, local paths, `.gitconfig.local/personal/work`, `.zshrc.local` | Regular files outside Git; edit locally or through the owning app. |
| Host-generated service | `~/Library/LaunchAgents/com.kvams.codex-limit-watch.plist` | Rendered for this home directory on explicit installation; activation stays manual. |

Codex supports user config plus separate `<name>.config.toml` profile layers.
The seed is a provisioning input, not an extra Codex include layer. Change
`~/.codex/config.toml` for this machine; review and manually adopt future seed
changes when appropriate.
[Official Codex configuration documentation](https://learn.chatgpt.com/docs/config-file/config-advanced#profiles)

Old machine files inside `STOWED` are ignored by both Git and Stow and may remain
as migration sources. Do not force-add them. Migration backups preserve local
settings, including private values; keep them on this machine. To recover,
copy the needed backup's contents into its regular home-directory destination
and restart the owning app. Do not restore the old symlink.

## Optional projects and services

- [Codex limit watcher](codex-limit-watch.md): create a missing LaunchAgent with
  `python3 -B _scripts/local-config.py --with-limit-watch`, then follow its
  notification and activation checks. This command never loads the service.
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
