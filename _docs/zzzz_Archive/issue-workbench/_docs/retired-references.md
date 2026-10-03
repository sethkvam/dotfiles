# Archived workbench references

Moved from active documentation on 2026-10-03. These excerpts preserve the
historical guidance; they do not describe current provisioning or task defaults.

## Model profiles

Source: `docs/agents/model-profiles.md`.

The issue-workbench TUI always launches `deep` because a dispatch can implement,
publish, and open a draft pull request after its isolation and eligibility
gates. It still uses normal interactive approvals and never gains merge
authority from the profile.

Its validation block also included:

```bash
python3 -B _scripts/test-issue-workbench-tui.py
```

## September 6 opportunity review

Source: `_docs/research/todo-x-opportunities-2026-09-06.md`.

Existing tools include the importer, a local GitHub workbench with fixtures and disposable SQLite state, and a usage-reset watcher. The workbench currently restricts its repository to dotfiles; it is not already a general todo dashboard. [Importer](/Users/kvams/.dotfiles/_docs/zzzz_Archive/imessage-todo/_docs/imessage-todo-ingestion.md), [workbench](../docs/agents/issue-workbench-web-sqlite.md), [watcher](/Users/kvams/.dotfiles/_docs/codex-limit-watch.md).

| 2 | CLI cleanup: #274, #299, #262 | **GO.** Measure one importer/workbench path with representative fixtures; change only supported bottlenecks or unnecessary indirection. | 2–4h | Scenarios remain correct; speedup claims have before/after measurements. |

| [#274](https://github.com/sethkvam/todo/issues/274) | 09-05, 08:51 | [viticci](https://x.com/viticci/status/2096133624181432439) | CLI cleanup and performance | **GO high priority** | Measure one imessage-todo or issue-workbench path with fixtures, identify bottlenecks, change only justified code, and compare. |
