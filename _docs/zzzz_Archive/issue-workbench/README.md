# Archived issue workbench

Archived on 2026-10-03. Repository issue-tracking defaults were retired on
2026-10-02; the remaining optional tools and references are now archived too.

This archive contains both launchers, the terminal reviewer and fixture, the
web reviewer and static assets, both Python test suites, and all six workbench
guides and proposals. It is outside active Stow provisioning and the
repository's `_scripts/check.py` validation command.

The original directory layout is preserved. Historical source paths and test
commands are relative to this directory:

```bash
cd _docs/zzzz_Archive/issue-workbench
python3 -B _scripts/test-issue-workbench-tui.py
python3 -B _scripts/test-issue-workbench-web.py
```

The archived launchers resolve their bundled source without a Stow install.
GitHub operations still require an actual repository checkout as `--repo-root`;
the archive directory itself is not a worktree. The model profiles and lead
skill referenced by the historical guides remain in the active repository.

- [Architecture decision](docs/agents/issue-workbench.md)
- [GitHub-native proposal](docs/agents/issue-workbench-github-native.md)
- [Terminal operation](docs/agents/issue-workbench-tui.md)
- [Terminal design](docs/agents/issue-workbench-tui-design.md)
- [Web operation](docs/agents/issue-workbench-web-sqlite.md)
- [Web design](docs/agents/issue-workbench-web-sqlite-design.md)
- [References moved from active guidance](_docs/retired-references.md)

Implementation and validation claims in these guides are historical. This
source archive contains no private caches, SQLite state, handoff packets,
credentials, or installed home-directory links.
