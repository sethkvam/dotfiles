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

The `bupd` shell command checks mise-managed runtimes and Bun-global packages
after updating Homebrew and Oh My Zsh. It asks before changing mise tools and
before installing each newer Bun-global package, updating the tracked exact pin
after a successful install. Packages marked `trust` are reported for manual
review because a new release may change its postinstall script.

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
