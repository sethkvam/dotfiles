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

The `bupd` shell command changes to `~/.dotfiles` and walks through five
stages:

1. **Scan.** Homebrew, mise + Bun pins, and Oh My Zsh are checked in parallel,
   each with a live line that settles to ✓ or ✗ with its elapsed time.
2. **Review.** One table lists every available update with installed and
   available versions, the size of the change (major, minor, patch), and notes
   such as `keeps lts`, `saves pin`, or `cask · may need password`. It stays in
   scrollback. A trusted package whose pin matches none of its registry
   dist-tags gets its own held box with those tags, followed by copyable
   read-only check commands. A trusted pin that a tag still points at is
   current and stays out of the review.
3. **Choose.** One checklist: arrows move, `x` or Tab toggles (Gum 2.0.2
   ignores space), `a` toggles all, Enter continues, Esc or Ctrl+C cancels.
   Everything starts ticked except
   casks, which can close apps and ask for a password.
4. **Confirm.** The ticked items are listed, then one prompt such as
   **Apply 5 updates (3 brew, 2 bun)?** starts them.
5. **Apply.** Each step gets one live line with its position, spinner, elapsed
   time, and an overall progress bar, then a ✓ or ✗ completion line. Warning
   and caveat excerpts appear beneath it, trimmed; complete output stays in
   the log. A note identical to an earlier step's, such as one Homebrew tap
   warning repeated by every formula, is shown and counted once; later steps
   say `same note as step N`. A summary card closes the run.

Gum is declared in `homebrew/Brewfile`; install it with `brew install gum`.

```bash
bupd             # Scan, review, tick, confirm, apply, and summarize
bupd --check     # Scan and print the review table and held-package details; apply nothing
bupd --verbose   # Stream package-manager output while applying
bupd --demo      # Walk the whole flow with sample data and simulated steps; changes nothing
bupd --help
NO_COLOR=1 bupd   # Plain text and prompts
```

Gum draws the header, review table, boxes, checklist, and confirmations; the
live lines use direct truecolor escapes so they can redraw ten times a second.
The palette uses plum headings, teal active steps, green successes, amber
review notes, and rose failures. Redirected output, `TERM=dumb`, and
`NO_COLOR` use plain text, and `--check` works without Gum or an interactive
terminal.

Scanning refreshes Homebrew's catalogue and fetches Oh My Zsh's current branch
to identify available updates. It also queries mise and `npm view` using mise's
Node runtime. It does not apply upgrades. Package-manager caches and
remote-tracking refs can change, and mise can perform removals scheduled by
earlier upgrades on later invocations. Automatic mise installs and self-updates
are disabled for this command. A failed scan stops before review, shows the
last output, and exits with the manager's status.

Homebrew upgrades run once per ticked package, with its formula/cask type and
`--no-ask`, so there is no second update confirmation. Homebrew may also update
required dependencies and outdated dependents. Casks run in the foreground
with the live line paused so application and password prompts work normally.
`--verbose` streams every step the same way.

The progress bar counts completed steps; terminals narrower than 80 columns
omit it so the live line never wraps. If a step fails with steps remaining,
bupd asks whether to continue; the default stops. The summary card reports
applied and failed counts, skipped, not-run, held, and noted items when
non-zero, scan/apply/total time, and updated pins, with the log path below it.
Successful pin writes are kept after a later failure. Logs remain in private
run directories under `${XDG_STATE_HOME:-~/.local/state}/bupd`.

Mise aliases such as `lts` keep their release channel. Bun performs approved
global installations and updates the tracked exact pin only after success.
Packages marked `trust` require manual postinstall review and are never included
in automatic updates. The zsh wrapper forwards flags, changes to the required
`.dotfiles` working directory with `builtin cd`, and calls a reload function
after successfully applying updates; check, help, demo, empty choices, and
failures leave the current shell.

Verify with `python3 -B _scripts/test-bupd-updates.py`. To also exercise the
actual Gum terminal UI against fake package managers, run
`BUPD_TEST_GUM="$(command -v gum)" python3 -B _scripts/test-bupd-updates.py`.
These fixtures validate update decisions and terminal behavior without installing
real packages.

## Manual postinstall review

A `trust` marker records a reviewed lifecycle exception. `bupd` keeps these
packages out of automatic updates so a new release gets its own review, and
shows them as held only when no registry dist-tag points at the pinned version.
Keeping the pin and doing nothing is a valid choice.

For OpenCode2, first inspect the pinned metadata and the installed script:

```bash
npm view '@opencode-ai/cli@0.0.0-beta-19271' scripts repository.url dist.tarball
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
review_version='0.0.0-beta-19271'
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
