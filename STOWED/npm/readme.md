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

The `bupd` shell command runs from `~/.dotfiles`, returns your shell to the
directory where you invoked it, and walks through five stages:

1. **Scan.** Under a `bupd` wordmark, Homebrew, mise + Bun pins, and Oh My Zsh
   are checked in parallel, each with a live line. When all three finish, the
   lines fold into one: `✓ homebrew 3s  ✓ mise + bun 2s  ✓ oh my zsh 1s`.
2. **Review.** One borderless table lists every available update with installed
   and available versions, the size of the change (major, minor, patch), and
   notes such as `keeps lts`, `saves pin`, or `cask · may need password`. It
   stays in scrollback. A trusted package whose pin matches none of its registry
   dist-tags is listed as held, with those tags and copyable read-only check
   commands. A trusted pin that a tag still points at is current and stays out
   of the review.
3. **Choose.** One checklist: arrows move, `x` or Tab toggles (Gum 2.0.2
   ignores space), `a` toggles all, Enter continues, Esc or Ctrl+C cancels.
   Everything starts ticked except
   casks, which can close apps and ask for a password.
4. **Confirm.** The ticked items are listed, then one prompt such as
   **Apply 5 updates (3 brew, 2 bun)?** starts them.
5. **Apply.** After you confirm, the screen clears to the wordmark and a line
   naming the run, such as `7 updates · 2 brew, 1 omz, 2 mise, 2 bun`; the
   scan, review, and checklist scroll up into scrollback rather than being
   erased. One live stage then redraws in place: the finished updates as a
   breadcrumb, the current update with its elapsed and usual time, a progress
   bar with the time left, and the latest line the update logged. On a colour
   terminal of at least 70 × 20, that stage floats in a centred panel over a
   full-screen ocean of ASCII sharks hunting fish schools, drawn by Later's
   `scripts/ocean.py` (`BUPD_OCEAN` names another copy; `BUPD_SHARKS=0` keeps
   the inline stage). The ocean leaves before anything else prints, so prompts,
   failures, and the receipt land in scrollback as usual. When the run
   ends, the stage folds into a receipt: the result line with times and counts,
   then a table of every ticked update with its outcome (`updated`, `failed`,
   `cancelled`, or `not run`), its time, and its version change. Warning and
   caveat excerpts follow, trimmed; complete output stays in the log. A note
   repeated by several steps, such as one Homebrew tap warning, appears once
   under the names of every step that raised it.

Gum is declared in `homebrew/Brewfile`; install it with `brew install gum`.

```bash
bupd             # Scan, review, tick, confirm, apply, and summarize
bupd --check     # Scan and print the review table and held-package details; apply nothing
bupd --verbose   # Stream package-manager output while applying
bupd --demo      # Walk the whole flow with sample data and simulated steps; changes nothing
bupd --help
NO_COLOR=1 bupd   # Plain text and prompts
```

Gum draws the checklist and confirmations. Everything else uses direct
truecolor escapes, so the stage can redraw ten times a second. The palette is
the Rosé Pine set shared with Later's deploy output: a lavender wordmark, cyan
for active work, mint for success, gold for notes, and rose for failures.
Redirected output, `TERM=dumb`, and `NO_COLOR` print plain text, and `--check`
works without Gum or an interactive terminal.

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
with the live stage folded away, so application and password prompts work
normally.
`--verbose` streams every step the same way.

Each successful scan and update appends its seconds to `durations.tsv` beside
the logs (`--demo` keeps a separate `demo-durations.tsv`). An update's usual
time is the median of its last five runs. The progress bar weights each ticked
update by that time, falling back to the average for its source and then for
everything recorded. With no history yet, the bar counts steps. A step past its
usual time reads `running long`. Live lines are cut to the terminal width, and
narrow terminals drop the bar, so a line never wraps and breaks the redraw.

If a step fails with steps remaining, bupd shows its last log lines and asks
whether to continue; the default stops. Ctrl+C stops the queue and still prints
the receipt, with the interrupted update marked `cancelled`. The result line
reports applied and failed counts and the apply time. The detail line beneath
it lists scan and total time, plus skipped, not-run, held, and noted counts
when non-zero. Then come updated pins and the log path. Successful pin writes
are kept after a later failure. Logs remain in private run directories under
`${XDG_STATE_HOME:-~/.local/state}/bupd`.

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

No package in the manifest currently carries `trust`. To add or upgrade one,
review the **exact candidate's** package contents first. Set `review_name` and
`review_version` to the package and version you chose. These commands download
and unpack a tarball in a temporary directory with package lifecycle scripts
disabled:

```bash
review_name='<package>'
review_version='<version>'
review_dir=$(mktemp -d "${TMPDIR:-/tmp}/bupd-review.XXXXXX")
npm view "$review_name@$review_version" scripts repository.url optionalDependencies dist --json
npm pack "$review_name@$review_version" --ignore-scripts --json \
  --pack-destination "$review_dir" > "$review_dir/pack.json"
review_tarball=$(jq -r '.[0].filename' "$review_dir/pack.json")
tar -xzf "$review_dir/$review_tarball" -C "$review_dir"
less "$review_dir/package/package.json"
```

Read the lifecycle scripts named in `package.json` and any files they
reference. Check the repository, platform dependency versions, and any
filesystem writes, downloads, or executable launches. When upgrading an
installed package, `diff -u` its installed script against the candidate's;
`diff` exits 1 when files differ.

Once you approve that exact version, reuse the restore script with a one-package
manifest. This applies only the reviewed package and explicitly runs its
postinstall:

```bash
cd ~/.dotfiles
printf '%s@%s trust\n' "$review_name" "$review_version" > "$review_dir/approved.txt"
BUN_GLOBAL_PACKAGES_FILE="$review_dir/approved.txt" bash _scripts/bun-global-install.sh
```

Run the package's own version command, then add or update the matching exact
pin in `STOWED/npm/bun-global-packages.txt`, retaining `trust`, and inspect the
diff:

```bash
${EDITOR:-vi} STOWED/npm/bun-global-packages.txt
git diff -- STOWED/npm/bun-global-packages.txt
```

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
