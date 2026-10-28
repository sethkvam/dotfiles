# Dotfiles documentation

Start with the [macOS setup guide](setup.md) for new and existing machines.

## Operational guides

- [Repository validation](validation.md)
- [Architecture overview](architecture/system-overview.md)
- [Local AI credit tracker](ai-credit-tracker.md)
- [Codex limit watcher](codex-limit-watch.md)
- [Context stack viewer](../_scripts/context-stack/README.md) — what a fresh
  Codex or Claude Code thread starts with, from each agent's own recorded first
  request, with file-level diffs between the two. `make context-stack`.
- [Codex plugins and computer access](codex-plugins.md)
- [Codex hardening operations](agent-dev-hardening-operating-guide.md)
- [Codex worktree environments](codex-worktree-environments.md)
- [Windows, WSL, Mac, and phone over Tailscale](desktop-wsl-tailscale.md) — shared
  storage, verified four-environment visibility, SSHFS/T3 recovery, and known limits.
- [Interactive Hetzner VPS field guide](hetzner-vps.html) — the coding plan and
  hardening checklist in one offline, mobile-friendly page.
- [Hetzner VPS setup walkthrough](hetzner-vps-setup.html) — the hardening
  runbook as gated stages, with commands filled in from your server values.
  `bash _scripts/serve-hetzner-setup.sh` shares it with your tailnet (for
  example, a phone running Termius) until Ctrl-C.

Runtime versions belong to mise. The Brewfile owns Homebrew packages and
persistent npm/uv tools. Bun globals have an exact restore manifest; see
[JavaScript tooling](../STOWED/npm/readme.md). Project dependencies belong in
each project's environment and lockfile.

Historical plans and implementation logs record evidence at the time they were
written; the setup guide is the current installation path.

[iMessage Todo and its Inbox app](zzzz_Archive/imessage-todo/README.md) were
retired on 2026-10-02. Their source, guides, and checks are archived together.

[Issue workbench](zzzz_Archive/issue-workbench/README.md) was archived on
2026-10-03, including its terminal and web tools, guides, fixtures, and checks.

After editing either Hetzner guide, refresh its embedded HTML with
`bun _scripts/render-hetzner-vps.ts`. Use the repository's mise-pinned Bun;
`bun _scripts/render-hetzner-vps.ts --check` checks freshness without writing.
Open `_docs/hetzner-vps.html` directly in a browser. Search, section navigation,
code copying, and personal checklist marks work without a server or CDN.
Checkmarks stay in that browser's local storage and do not modify the runbook.

[X-bookmarks](zzzz_Archive/x-bookmarks/README.md) was archived on 2026-10-03.

[ReadingList / Later](zzzz_Archive/reading-list/README.md) moved to its own
repository on 2026-09-22; its migration handoff was archived on 2026-10-03.

[Repository work tracker](../.scratch/README.md) uses Local Markdown for issues and specs.
