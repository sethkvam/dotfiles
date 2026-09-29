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

The `bupd` shell command refreshes Homebrew's catalogue and checks mise-managed
runtimes and Bun-global packages, then collects every yes/no answer before
starting upgrades. It asks about Homebrew, Oh My Zsh, each mise tool, and each
newer Bun-global package. Mise aliases such as `lts` keep their release channel.
Approved Bun installs update the tracked exact pin only after success. Packages
marked `trust` are reported for manual postinstall review.
Release metadata is queried with `npm view` using mise's Node runtime; Bun
performs the approved global installations.

A 20-cell progress bar covers discovery, decisions, Homebrew, Oh My Zsh, mise,
and Bun. It shows the active operation, completed stages, per-step and total
elapsed seconds, with a running update every 15 seconds during long commands.
The percentage describes completed stages, not time remaining. A failure stops
the queue and reports the failed step; shell reload happens after success.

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
