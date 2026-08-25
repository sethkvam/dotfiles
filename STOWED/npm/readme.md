# npm tooling

mise manages Bun and Node. `global-packages.txt` lists persistent global npm
tools that the draft installer installs with `npm install -g`. Keep it aligned
with the Brewfile's `npm` declarations.

`npx-packages.txt` records exact versions of intentionally used on-demand npx
tools. npm's npx cache is disposable runtime state and is not committed. Restore
the recorded cache entries from the repository root with:

```bash
bash _scripts/npx-cache-install.sh
```

Use an exact package spec from the manifest when invoking one of these tools.
Running `package@latest` can create an additional cache entry and does not
reproduce the recorded version.
