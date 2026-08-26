# JavaScript tooling

mise manages Bun and Node. `global-packages.txt` lists persistent global npm
tools that the draft installer installs with `npm install -g`. Keep it aligned
with the Brewfile's `npm` declarations.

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

`npx-packages.txt` records exact versions of intentionally used on-demand npx
tools. npm's npx cache is disposable runtime state and is not committed. Restore
the recorded cache entries from the repository root with:

```bash
bash _scripts/npx-cache-install.sh
```

Use an exact package spec from the manifest when invoking one of these tools.
Running `package@latest` can create an additional cache entry and does not
reproduce the recorded version.
