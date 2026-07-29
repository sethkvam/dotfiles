# `kunchenguid/dotfiles` adoption plan

Analysis date: 2026-07-29

Example inspected at [`kunchenguid/dotfiles@95e33f9`](https://github.com/kunchenguid/dotfiles/tree/95e33f9e196796c6160908c1ea50c91dbac51aef).

## Recommendation

Use the example repository as a pattern library, not as a base to fork or a
reason to migrate this setup wholesale to Nix. Keep the current Stow,
Homebrew, mise, uv, and npm foundation, and borrow the example's cohesion:
clear ownership boundaries, one documented entry point, committed manifests,
and a small curated set of macOS preferences.

The example's Home Manager configuration uses out-of-store symlinks, which
provide the same edit-in-place behavior this repository already gets from
Stow. Adding Nix now would introduce another activation and package-management
model without eliminating much existing complexity.

## Adopt, personalize, or skip

| Example idea | Verdict | Adaptation for this repository |
| --- | --- | --- |
| One clear entry point | Adopt | Provide a safe macOS bootstrap that checks by default and requires an explicit `--apply`. |
| Separate system, package, user, and application layers | Adopt | Keep `macos/`, `homebrew/`, `STOWED/`, and `_scripts/`, and document which layer owns each concern. |
| Committed locks and manifests | Adopt | Keep mise, uv, npm, and agent-skill inventories in Git and review updates deliberately. |
| Small macOS-defaults collection | Personalize | Apply only explicitly selected settings and keep them separate from ordinary Stow activation. |
| One agent policy shared by every tool | Personalize | Share genuinely common principles while retaining tool-specific Codex safety controls. |
| Starship and Rose Pine styling | Optional | Consider Starship and a matching Ghostty theme without replacing the terminal or editor stack. |
| nix-darwin and Home Manager | Defer | Reconsider only if reproducing or rebuilding multiple Macs becomes a recurring need. |
| Homebrew cleanup mode `zap` | Skip | Never remove undeclared packages automatically from an already populated Mac. |
| Remote installer piped into `sh --no-confirm` | Skip | Check prerequisites and fail with reviewed manual installation guidance. |
| `git add .` and permission-bypassing agent aliases | Skip | Preserve scoped Git operations, approvals, and the existing Bash guard. |
| Copying the example's `AGENTS.md` | Skip | Its personal policy and broad unrelated-fix expectations do not match this repository's boundaries. |

Primary example sources:

- [`flake.nix`](https://github.com/kunchenguid/dotfiles/blob/95e33f9e196796c6160908c1ea50c91dbac51aef/flake.nix)
- [`configuration.nix`](https://github.com/kunchenguid/dotfiles/blob/95e33f9e196796c6160908c1ea50c91dbac51aef/configuration.nix)
- [`home.nix`](https://github.com/kunchenguid/dotfiles/blob/95e33f9e196796c6160908c1ea50c91dbac51aef/home.nix)
- [`bootstrap.sh`](https://github.com/kunchenguid/dotfiles/blob/95e33f9e196796c6160908c1ea50c91dbac51aef/bootstrap.sh)
- [`README.md`](https://github.com/kunchenguid/dotfiles/blob/95e33f9e196796c6160908c1ea50c91dbac51aef/README.md)
- [Home Manager out-of-store symlinks](https://nix-community.github.io/home-manager/usage/dotfiles.html)
- [nix-darwin Homebrew options](https://nix-darwin.github.io/nix-darwin/manual/)

## Existing strengths to preserve

- GNU Stow already provides direct, inspectable links from the canonical
  `~/.dotfiles` checkout.
- Machine-specific Git identity is kept in ignored local includes.
- Homebrew, mise, uv, npm, and agent skills already have distinct tracked
  configuration or inventory artifacts.
- The Codex worktree environment performs safe prerequisite checks and exposes
  non-mutating Status and Validate actions.
- The Codex Bash guard, exec policy, and approval model are materially safer
  than the example's full-auto aliases.
- Ignored local configuration, SSH private keys, `.env`, and `.secrets` remain
  outside the tracked source of truth.

## Current gaps to address

- `_scripts/install-UNTESTED.sh` references incorrect script names and paths,
  mutates the host immediately, and is not executable.
- `_scripts/stowfile.sh` relies on an undefined `STOW_DIR`, does not fail fast,
  and finishes by upgrading and reloading the interactive shell.
- `_scripts/uv-install.sh` looks for a manifest at a path that does not exist.
- `_scripts/brewfile-update.sh` deletes the current Brewfile before generating
  its replacement.
- npm packages are declared in both `homebrew/Brewfile` and
  `STOWED/npm/global-packages.txt`.
- `.zshrc` contains host-specific `/Users/kvams` paths, activates mise before
  all PATH modifications are complete, and includes a broad
  `git add . && git commit && git push` alias.
- `.zshenv` sources `~/.cargo/env` without checking whether it exists.
- Several installer and Stow scripts lack shebangs, executable modes, quoting,
  and clean ShellCheck results.
- The repository has no root README that explains setup, daily use,
  validation, update, personalization, and rollback workflows.

## Implementation plan

### Phase 1: establish a safe bootstrap boundary

1. Add a root `README.md` with prerequisites, ownership boundaries, bootstrap,
   daily use, updates, validation, personalization, and rollback.
2. Add `_scripts/bootstrap-macos.sh` and make inspection the default behavior.
3. Require `--apply` before any Stow, package, or macOS mutation.
4. Derive the repository root from the script's own location rather than
   relying on `DOTFILES_DIR`, `STOW_DIR`, or the caller's working directory.
5. Refuse host mutation from a Codex managed worktree. Apply only from the
   canonical `~/.dotfiles` checkout after the change is reviewed and merged.
6. If Homebrew, Stow, mise, uv, npm, or another prerequisite is missing, stop
   with an exact manual installation command or documentation link.
7. Do not install from remote scripts, reload shells, update package indexes,
   upgrade packages, or change macOS defaults during the default check path.

### Phase 2: repair and consolidate the scripts

1. Give every shell script the correct shebang, `set -euo pipefail`, quoted
   paths, executable mode where appropriate, and actionable error messages.
2. Make `_scripts/stowfile.sh` support explicit check/simulate and apply modes.
3. Pre-create only the runtime directories required for Stow leaf links, then
   simulate conflicts before applying.
4. Correct the uv manifest path and install only entries from the tracked
   manifest.
5. Generate Brewfile updates into a temporary file. Review the diff and replace
   the tracked Brewfile only after generation succeeds.
6. Remove automatic `reloadzsh`, Homebrew upgrades, and Oh My Zsh updates from
   Stow activation.

### Phase 3: assign one owner to every tool

- Homebrew owns macOS applications and system-wide command-line utilities.
- mise owns language runtimes.
- uv owns Python CLI tools and project environments.
- npm owns global JavaScript tools from one tracked manifest.
- Stow owns configuration links.
- Agent skills remain tracked as source plus lock metadata.

Keep `STOWED/npm/global-packages.txt` as the npm source of truth and remove the
duplicate npm package declarations from the Brewfile. Add any intentionally
missing npm tools to the manifest during that change rather than silently
dropping them.

### Phase 4: make shell configuration portable and safer

1. Guard optional startup files such as `~/.cargo/env`.
2. Replace `/Users/kvams` with `$HOME` where the location is structurally part
   of the user's home directory.
3. Put truly machine-only integrations in the ignored `.zshrc.local`.
4. Move `mise activate zsh` after every other PATH modification.
5. Replace the broad `gitscp` alias with an explicit status, diff, scoped
   staging, commit, and push workflow.
6. Retain Oh My Zsh initially. Evaluate Starship separately so prompt changes
   are not coupled to bootstrap repair.

### Phase 5: add only selected macOS preferences

Recommended initial candidates:

- faster key repeat;
- visible filename extensions;
- Finder list view;
- tap-to-click;
- the existing Finder hidden-file and path-bar settings;
- the existing screenshot directory.

Keep dark mode, menu-bar hiding, Dock autohide, and hiding desktop icons opt-in.
Document the previous value and inverse command for every applied preference.
Do not run this phase automatically as part of Stow activation.

### Phase 6: optional visual polish

- Pilot a small Starship prompt only if it improves the current theme.
- Translate the example's Rose Pine and Hack Nerd Font choices into a Ghostty
  Stow package instead of adding WezTerm solely for the theme.
- Keep Emacs as the primary local editor and avoid importing the example's
  Neovim configuration unless Neovim becomes an actual requirement.
- Add Herdr only if it solves a demonstrated agent-multiplexing need.

### Phase 7: optional Nix pilot

Only start this phase if full-Mac reproducibility becomes a recurring problem.

1. Use a separate branch and treat Nix as an intentional ownership migration,
   not another manager layered over the same packages and symlinks.
2. Review the Nix installer and generated plan; do not use unattended
   `--no-confirm` installation as the normal path.
3. Express the desired configuration without switching the host.
4. Run evaluation and a real build before the first privileged switch.
5. Keep Homebrew cleanup at `none` or `check` during the pilot; never begin with
   `zap` on a populated machine.
6. Migrate one ownership domain at a time and define rollback before each
   switch.
7. Retire the corresponding Stow, Homebrew, mise, uv, or npm ownership only
   after the replacement is proven.

## Validation and rollout

### In a managed worktree

- Run Bash syntax checks and ShellCheck for all bootstrap and maintenance
  scripts.
- Run `zsh -n` on tracked zsh startup files.
- Validate tracked JSON and TOML with the available parsers.
- Run the Bash guard test suite.
- Run `git diff --check`.
- Confirm host-mutating bootstrap and Stow apply modes refuse to run from the
  managed worktree.
- Do not run Stow against the live home directory from the managed worktree;
  its source path is intentionally different from the canonical checkout.

### From the canonical checkout after merge

1. Confirm `/Users/kvams/.dotfiles` is on the intended commit and inspect its
   status.
2. Run the bootstrap check mode.
3. Run a live-home Stow simulation and stop on any conflict.
4. Run `brew bundle check` without cleanup or upgrade behavior.
5. Apply only the reviewed Stow packages.
6. Start a fresh login shell and confirm there are no startup errors.
7. Run `mise doctor` and verify the expected uv and npm tools.
8. Apply macOS preferences separately, one reviewed group at a time.

## Rollback

- Revert the configuration commit in Git to restore prior live linked content.
- For a newly introduced Stow package, delete only that package's links with an
  exact `stow -D` invocation before removing its tracked source.
- Do not perform broad Homebrew cleanup during rollback. Remove only the exact
  packages introduced by the change when removal is actually required.
- Restore each macOS preference with its documented prior value or inverse
  command.
- Preserve machine-local Codex rules, local Git identity, secrets, SSH keys,
  and other untracked runtime state throughout rollback.

## Decision summary

The near-term project is a bootstrap and ownership cleanup, not a Nix rewrite.
The example is valuable because it demonstrates how small a coherent setup can
look. This repository should reach that clarity while preserving its stronger
safety controls and its already-working Stow-based live configuration model.
