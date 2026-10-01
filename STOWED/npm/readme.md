# JavaScript tooling

mise manages Bun and Node. The Brewfile's `npm` declarations own persistent
global npm tools. `global-packages.txt` is a reference list, not another install
input. Follow the [setup guide](../../_docs/setup.md) for the restore order.

`bun-global-packages.txt` records exact persistent packages installed with Bun.
Each line is `name@version` with an optional `trust` marker. Trust is an explicit
allowlist for a reviewed package postinstall; it must not be added merely to make
a failing install pass. Restore the manifest from the repository root with:

```bash
bash _scripts/bun-global-install.sh
```

The tracked `.npmrc` keeps automatic lifecycle scripts disabled. For a package
marked `trust`, the restore script records Bun trust, forces a reinstall, and
then invokes that package's reviewed postinstall explicitly so a previously
blocked script cannot leave a placeholder executable behind. Bun's global
cache, global `package.json`, and global lockfile remain disposable host state
and are not committed.

The `bupd` shell command changes to `~/.dotfiles`, scans release metadata, and
opens a Gum checklist with every update initially unchecked. Select Homebrew,
Oh My Zsh, individual mise tools, and newer Bun-global packages; Enter reviews
the selection, then **Apply selected** starts the approved updates. Esc cancels.
Select **View versions and manual-review details** to inspect Homebrew versions
and trusted package tags, then return to the checklist with selections retained.
Gum is declared in `homebrew/Brewfile`; install it with `brew install gum`.

```bash
bupd             # Scan, choose, confirm, apply, and summarize
bupd --check     # Scan and print details; apply no upgrades and do not reload
bupd --verbose   # Stream package-manager output
bupd --help
```

Scanning refreshes Homebrew's catalogue and fetches Oh My Zsh's current branch
to identify available updates. It also queries mise and `npm view` using mise's
Node runtime. It does not apply the selected upgrades. Package-manager caches
and remote-tracking refs can change, and mise can perform removals scheduled by
earlier upgrades on later invocations. Automatic mise installs and self-updates
are disabled for this command. `--check` works without Gum or an interactive
terminal, and includes the full version and manual-review details.

Homebrew upgrades receive the discovered package names and `--no-ask`, so there
is no second update confirmation. Homebrew may also update required dependencies.
Cask updates may close applications and request an administrator password; they
use the native terminal with the status ticker paused. Formula-only updates and
other quiet steps save output to private logs and redraw one status line each
second. Warnings and caveats remain visible. `--verbose` streams the full output
with the ticker paused.

The 20-cell bar counts completed approved operations, with step and total
elapsed time; it does not estimate time remaining. A Homebrew group counts as
one operation. Each operation produces one completion line. A failure stops the
queue, reports successful, failed, pending, and skipped choices, and preserves
earlier successful pin writes. Logs remain in private run directories under
`${XDG_STATE_HOME:-~/.local/state}/bupd`, and the summary prints their location.

Mise aliases such as `lts` keep their release channel. Bun performs approved
global installations and updates the tracked exact pin only after success.
Packages marked `trust` require manual postinstall review and are never included
in automatic updates. The zsh wrapper forwards flags, keeps the required
`.dotfiles` working directory, and reloads only after successfully applying
updates; check, help, empty selections, and failures leave the current shell.

Verify with `python3 -B _scripts/test-bupd-updates.py`. To also exercise the
actual Gum terminal UI against fake package managers, run
`BUPD_TEST_GUM="$(command -v gum)" python3 -B _scripts/test-bupd-updates.py`.
These fixtures validate update decisions and terminal behavior without installing
real packages.

After restoring, verify the two agent CLIs directly:

```bash
omp --version
opencode2 --version
```

OMP does not declare an install lifecycle script. OpenCode2's reviewed
postinstall selects the matching platform package, copies its native binary,
and verifies that binary with `--version`.

`bunx-packages.txt` records exact versions of intentionally used on-demand Bun
tools. Invoke the exact specs from the manifest; Bun populates its disposable
cache on first use. Examples:

```bash
bunx --package @playwright/cli@0.1.18 playwright-cli
bunx skills@1.5.22
bunx xcodebuildmcp@2.6.2
```

Running `package@latest` can create an additional cache entry and does not
reproduce the recorded version. Mermaid CLI is persistent rather than
on-demand, so it belongs only in `bun-global-packages.txt`.
