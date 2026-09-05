# Dotfiles documentation

Start with the [macOS setup guide](setup.md) for new and existing machines.

## Operational guides

- [Repository validation](validation.md)
- [Architecture overview](architecture/system-overview.md)
- [Local AI credit tracker](ai-credit-tracker.md)
- [Codex limit watcher](codex-limit-watch.md)
- [Codex plugins and computer access](codex-plugins.md)
- [Codex hardening operations](agent-dev-hardening-operating-guide.md)
- [Codex worktree environments](codex-worktree-environments.md)
- [iMessage todo ingestion](imessage-todo-ingestion.md)
- [X bookmarks](x-bookmark-todos.md)
- [Todo workflow](todo-workflow.md)

Runtime versions belong to mise. The Brewfile owns Homebrew packages and
persistent npm/uv tools. Bun globals have an exact restore manifest; see
[JavaScript tooling](../STOWED/npm/readme.md). Project dependencies belong in
each project's environment and lockfile.

Historical plans and implementation logs record evidence at the time they were
written; the setup guide is the current installation path.
