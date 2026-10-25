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

Machines set up before [ADR 0003](../docs/adr/0003-host-owned-codex-base-config.md)
link `~/.codex/config.toml` to `STOWED/agents/.codex/config.toml`, which is no
longer tracked. On such a machine, run the helper below from a checkout that
still contains that file, before pulling the change that removed it.

```bash
mise exec -- python3 -B _scripts/local-config.py --simulate
mise exec -- python3 -B _scripts/local-config.py
bash _scripts/stowfile.sh --simulate
bash _scripts/stowfile.sh
mise exec -- bash _scripts/bun-global-install.sh
```

`local-config.py` seeds missing Codex and Claude Code settings, Git identity
overrides, and `.zshrc.local`. Existing regular files remain unchanged. Only
links to this checkout's known legacy sources are detached, with their complete
original contents backed up under `~/.local/state/dotfiles/backups/<timestamp>/`.
Codex's complete current config, including application writes and uncommitted
edits, becomes a regular local file.

A broken legacy link is an error: restore its contents from a local backup, or
from the file's last committed version, before rerunning setup. Never replace a broken
Codex config link with the seed and assume the previous settings were recovered.

Stow links authored hooks, the existing hooks backup, named profiles, rules,
and tool source. Its ignore rules exclude the local base config, any leftover
legacy copy, and skill roots managed by the runner's skill helper.

The Stow runner includes the theme and uses `--no-folding`, so runtime directories
stay real. After Stow succeeds, `link-agent-skills.py` exposes each complete skill
folder with a relative directory symlink. This covers the shared `.agents/skills`
library, additional `.codex/skills`, and `.config/opencode/skills`. The skill roots
themselves stay real so separately installed skills can coexist. Codex 0.160.0
discovers directory links but skips file-level `SKILL.md` symlinks; the helper
preserves the tracked sources and skill visibility settings.

The helper preflights every destination before the runner changes configuration.
It converts existing directories only when every entry is a matching link to
this package or a matching directory. Local files and unrelated links stop the
operation. Original layouts and an operation manifest remain under the private
`~/.local/state/dotfiles/skill-links/<run>/` directory. Link creation failures
restore completed changes; a recovery error names the backup directory. Existing
complete directory links are retained. `--simulate` creates no files or directories;
`-D` removes only this checkout's skill exposures and preserves other installed skills.

To repair just an existing skill installation without restowing other configuration:

```bash
python3 -B _scripts/link-agent-skills.py --simulate
python3 -B _scripts/link-agent-skills.py
```

To restore a migrated directory, identify its relative path in the backup's
`manifest.json`. Confirm the current destination is still the helper's skill link,
unlink that destination, and move the saved directory to its original location.
The backup retains the original relative link text; those links resolve correctly
after restoration. Keep backups local and retain them until discovery is verified.
Use the Stow runner for future installs and restows; raw `stow agents` now leaves
skill roots to the helper.

The runner does not reload your shell or launch background services. Bun's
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

`STOWED/agents/.agents/AGENTS.md` holds the shared global instructions, exposed
through `~/.agents/AGENTS.md`. Each tool also has its own tracked entry file:

- `STOWED/agents/.codex/AGENTS.md`, exposed through `~/.codex/AGENTS.md`, asks
  Codex to read the shared file before work, then adds Codex-specific rules.
- `STOWED/agents/.claude/CLAUDE.md`, exposed through `~/.claude/CLAUDE.md`,
  imports the shared file with `@~/.agents/AGENTS.md`, then adds Claude-specific
  rules.

Edit the shared file for rules that apply to both tools and each entry file for
tool-specific rules. Codex's `@path` text does not expand as a Claude import;
its shared-file read is an instruction the agent follows. After installation,
`codex debug prompt-input "instruction smoke"` should include the shared-file
read instruction and Codex progress addendum. That checks discovery; a fresh
agent session must also read the shared file to apply its rules.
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
| Git, Stow, and the skill helper | Shell/Git defaults, authored Codex hooks and existing hooks backup, named profiles, rules, skills, and tool source | Live files are linked into the repository. Skills use complete directory links. Review their changes with Git. |
| Local seed templates | `_templates/codex/config.toml`, `_templates/claude/settings.json`, `_templates/zshrc.local`, Git local example | Seed missing local settings only. Changing a seed affects future installations; existing settings are changed deliberately on the host. |
| Portable reference templates | Other `_templates/codex/*` files | Optional references; setup keeps the authored Stow hooks. |
| Host and applications | `~/.codex/config.toml`, `~/.claude/settings.json`, Git identity overrides, `.zshrc.local`, credentials, databases, downloaded plugins, and runtime state | Remain local and untracked. |

Keep chosen model/reasoning defaults, approval and sandbox preferences, feature
and memory settings, and portable MCP servers in the Codex seed. Project trust
entries, hook trust hashes, desktop state, machine paths, app-managed plugin
registrations, and MCP servers that need a host install (such as 1Password) stay
in the installed local config. [ADR 0003](../docs/adr/0003-host-owned-codex-base-config.md)
records the selection rule. Intentional changes to an existing machine are
made in `~/.codex/config.toml`; a seed update does not merge into that file.

The Claude Code seed follows the same rule. It holds sandbox and native
permission defaults, the shared Bash guard registration, and the terminal-title
opt-out. Finish Stowing `agents` and make `jq` available on the hook's `PATH`
before starting Claude Code. The registration uses
`$HOME/.local/share/bash-guard/bash-guard.sh`, the same tracked script used by
Codex. See the [Claude operating procedure](agent-dev-hardening-operating-guide.md#claude-code-on-this-mac-and-future-installations)
for the permission choices, safe checks, and recovery.

Permission allow lists, notification toggles, plugin registrations, and other
settings that Claude Code writes stay in the installed
`~/.claude/settings.json`. That file was never linked, so the helper keeps any
existing entry, including a host symlink, and only creates a missing file.
Changing the seed does not register the guard or update permissions on an
existing Mac; merge those chosen settings deliberately in its local file.

The seed also registers the context stack's `Stop` capture hook
(`_scripts/context-stack/capture_hook.py`). It snapshots each session's first
request under `~/.local/state/context-stack/`.
- Until you merge it, the drift check reports `hooks.Stop` as `missing`. A
  host that already has another `Stop` hook, such as Orca's, shows `differs`
  before and after the merge, because hook lists are compared as a whole.
- The [context stack README](../_scripts/context-stack/README.md#turning-it-on)
  has the backup-and-append `jq` merge, which is safe to rerun.
- Codex's entry is in the Stow-linked `STOWED/agents/.codex/hooks.json`. After
  pulling it, trust the new hook in Codex's `/hooks`.

Claude Code imports the shared `AGENTS.md` from its own linked
`~/.claude/CLAUDE.md`. Its skills are a curated subset: each entry in
`STOWED/agents/.claude/skills/` is a relative link to a shared skill folder, and
the skill helper exposes it under `~/.claude/skills/` beside Claude's own
`synced` directory. Add a skill by adding a link there and restowing.

Claude Code stores user MCP servers in the host-owned `~/.claude.json`. Register
the ones matching the Codex setup per host:

```bash
claude mcp add --scope user --transport http openaiDeveloperDocs https://developers.openai.com/mcp
claude mcp add --scope user 1password -- 1password-mcp  # after installing 1password-mcp
```

Add the community plugin marketplace and the plugins installed from it. Each
command records its marketplace or plugin in `~/.claude/settings.json`; check
the result with `claude plugin list`:

```bash
claude plugin marketplace add anthropics/claude-plugins-community
claude plugin install html-plan@claude-community
```

To see where this machine has drifted from the Codex and Claude Code seeds, run
the read-only check. It compares only each seed's keys, ignoring extra host and
app-written settings, Codex's often-changed `model_reasoning_effort`, and Claude's
[`$schema` editor metadata](https://code.claude.com/docs/en/settings#edit-a-settings-file).
Reports identify the file for each changed or missing setting. Values stay
hidden unless you pass `--show-values`:

```bash
mise exec -- python3 -B _scripts/local-config-drift-check.py
```

Use `--target /path/to/home` to check another home directory. The command checks
both files even when one fails: it exits 0 when both match, 1 on drift, or 2 when
either seed or installed file is missing, unreadable, or invalid. An error takes
precedence over drift in the other file. This compares the home files directly;
project, managed, and session overrides can change the settings the apps use.

Copy a setting into the seed when future machines should share it, or into
`~/.codex/config.toml` or `~/.claude/settings.json` when this machine should follow
the corresponding seed.

Local migration backups can contain private values. Keep them on this machine.
Restore host settings to their regular home files, keeping them separate from
the shared Stow sources.

## Optional projects and services

- [Codex and Claude limit watcher](codex-limit-watch.md): run
  `python3 _scripts/install-codex-limit-watch.py` to copy a durable runtime and
  enable its user LaunchAgent at login. The ordinary Stow pass leaves this
  separately installed service alone; activation remains a per-host action.
- [Blender MCP validation](validation.md#blender-mcp): initialize the submodule
  from the private `sethkvam/blender_mcp` development copy and restore its
  environment separately. GitHub access is required. The Brewfile's `blender-mcp-server`
  uv tool is a different upstream project from the `blender_mcp` submodule.
- [Operational guides](README.md): configure account-dependent tools when needed.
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
