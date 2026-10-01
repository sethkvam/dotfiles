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
asks **Yes / No** for each Homebrew formula or cask, Oh My Zsh update, mise
runtime, and newer Bun-global package. Each question shows the current and
available versions. Press **y** to select or **n** to skip; Enter and Esc skip
the current item, and Ctrl+C cancels the run. All choices are collected before
the selected updates are listed together and **Apply selected** starts them.
Answering No to every item exits with **No updates applied**. Packages held for
manual postinstall review are listed separately with copyable metadata and
installed-file inspection commands; their registry tags are in the run log and
`--check` output. See the manual review workflow below before applying one.
Gum is declared in `homebrew/Brewfile`; install it with `brew install gum`.

```bash
bupd             # Scan, answer y/n per package, confirm, apply, and summarize
bupd --check     # Scan and print details; apply no upgrades and do not reload
bupd --verbose   # Stream package-manager output
bupd --help
NO_COLOR=1 bupd   # Plain text and prompts
```

Gum styles the banner, headings, y/n prompts, and progress: plum headings,
teal active steps, green successes, amber review notes, and rose failures.
Redirected output, `TERM=dumb`, and `NO_COLOR` use plain text. The scan-only
path also works when Gum is unavailable.

Scanning refreshes Homebrew's catalogue and fetches Oh My Zsh's current branch
to identify available updates. It also queries mise and `npm view` using mise's
Node runtime. It does not apply the selected upgrades. Package-manager caches
and remote-tracking refs can change, and mise can perform removals scheduled by
earlier upgrades on later invocations. Automatic mise installs and self-updates
are disabled for this command. `--check` works without Gum or an interactive
terminal, and includes the full version and manual-review details.

Homebrew upgrades run once per selected package, with its formula/cask type and
`--no-ask`, so there is no second update confirmation. Homebrew may also update
required dependencies and outdated dependents.
Cask updates may close applications and request an administrator password; they
use the native terminal with the status ticker paused. Formula-only updates and
other quiet steps save output to private logs and redraw one status line each
second below the full operation name. Quiet output shows bounded warning and
caveat excerpts, with complete output retained in the log. `--verbose` streams
the full output with the ticker paused.

The 20-cell bar counts completed approved operations and shows the active step
and its elapsed time; narrow terminals use a compact step counter. Each selected
Homebrew package counts as one operation. The summary separates apply time from
total time, which includes scanning and reviewing choices, and omits zero-valued
counters. Each operation produces one completion line. A failure stops the
queue, reports successful, failed, pending, and skipped choices, and preserves
earlier successful pin writes. Logs remain in private run directories under
`${XDG_STATE_HOME:-~/.local/state}/bupd`, and the summary prints their location.

Mise aliases such as `lts` keep their release channel. Bun performs approved
global installations and updates the tracked exact pin only after success.
Packages marked `trust` require manual postinstall review and are never included
in automatic updates. The zsh wrapper forwards flags, changes to the required
`.dotfiles` working directory with `builtin cd`, and calls a reload function
after successfully applying updates; check, help, all-No choices, and failures
leave the current shell.

Verify with `python3 -B _scripts/test-bupd-updates.py`. To also exercise the
actual Gum terminal UI against fake package managers, run
`BUPD_TEST_GUM="$(command -v gum)" python3 -B _scripts/test-bupd-updates.py`.
These fixtures validate update decisions and terminal behavior without installing
real packages.

## Manual postinstall review

A `trust` marker records a reviewed lifecycle exception. `bupd` keeps these
packages out of automatic updates so a new release gets its own review.
Registry tags describe available releases; the held pin can still be current.
Keeping the pin and doing nothing is a valid choice.

For OpenCode2, first inspect the pinned metadata and the installed script:

```bash
npm view '@opencode-ai/cli@0.0.0-beta-18684' scripts repository.url dist.tarball
less "${BUN_INSTALL:-$HOME/.bun}/install/global/node_modules/@opencode-ai/cli/package.json" \
     "${BUN_INSTALL:-$HOME/.bun}/install/global/node_modules/@opencode-ai/cli/postinstall.mjs"
npm view '@opencode-ai/cli' dist-tags --json
```

Before upgrading, review the **exact candidate's** package contents. Replace
`review_version` with the exact version you chose; keeping the existing version
allows a repair of the current install. These commands download and unpack a
tarball in a temporary directory with package lifecycle scripts disabled:

```bash
review_name='@opencode-ai/cli'
review_version='0.0.0-beta-18684'
review_dir=$(mktemp -d "${TMPDIR:-/tmp}/bupd-review.XXXXXX")
npm view "$review_name@$review_version" scripts repository.url optionalDependencies dist --json
npm pack "$review_name@$review_version" --ignore-scripts --json \
  --pack-destination "$review_dir" > "$review_dir/pack.json"
review_tarball=$(jq -r '.[0].filename' "$review_dir/pack.json")
tar -xzf "$review_dir/$review_tarball" -C "$review_dir"
less "$review_dir/package/package.json" "$review_dir/package/postinstall.mjs"
diff -u "${BUN_INSTALL:-$HOME/.bun}/install/global/node_modules/$review_name/postinstall.mjs" \
        "$review_dir/package/postinstall.mjs"
```

Check the repository and lifecycle commands, the platform dependency versions,
and any filesystem writes, downloads, or executable launches. The currently
reviewed OpenCode2 script selects a platform package, copies its native binary,
can fall back to `npm install --ignore-scripts` in a temporary directory, and
executes that binary with `--version`. Follow any additional lifecycle scripts
or referenced files declared by the candidate. `diff` exits 1 when files differ.

Once you approve that exact version, reuse the restore script with a one-package
manifest. This applies only the reviewed package and explicitly runs its
postinstall:

```bash
cd ~/.dotfiles
printf '%s@%s trust\n' "$review_name" "$review_version" > "$review_dir/approved.txt"
BUN_GLOBAL_PACKAGES_FILE="$review_dir/approved.txt" bash _scripts/bun-global-install.sh
opencode2 --version
```

After a successful install and version check, update the matching exact pin in
`STOWED/npm/bun-global-packages.txt`, retaining `trust`, and inspect the diff:

```bash
${EDITOR:-vi} STOWED/npm/bun-global-packages.txt
git diff -- STOWED/npm/bun-global-packages.txt
```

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
