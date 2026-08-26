# Repository instructions

## Architecture diagrams

- The source of truth for the repository overview is
  `_docs/architecture/system-overview.md`.
- Keep that diagram at one level: tracked configuration and provisioning inputs,
  the tools that consume them, and the local or remote targets they affect.
- Derive relationships from tracked files. Label manual, unfinished, or
  unverified paths instead of presenting them as working automation.
- Use Mermaid `flowchart TD`, stable path-based node IDs, short edge labels, and
  `%% source[node-id]: path` comments for evidence.
- Update the overview when a change alters a package boundary, provisioning
  path, managed target, or validation path. Do not churn it for edits that leave
  those relationships unchanged.
- Validate changes with
  `bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md`.
  If `mmdc` is unavailable, restore the tracked global Bun packages with
  `bash _scripts/bun-global-install.sh` when package installation is authorized;
  otherwise report the missing renderer clearly.
- Keep diagram refresh manual. Add hooks or CI regeneration only when explicitly
  requested and after checking the current Codex and Mermaid schemas.

## Agent skills

### Issue tracker

Engineering issues and specs are tracked in GitHub Issues for
`sethkvam/dotfiles`. See `docs/agents/issue-tracker.md`.

### Triage labels

Use the five default triage labels: `needs-triage`, `needs-info`,
`ready-for-agent`, `ready-for-human`, and `wontfix`. See
`docs/agents/triage-labels.md`.

### Domain docs

Use the single-context layout: `CONTEXT.md` at the repository root and
repository-wide ADRs under `docs/adr/`. See `docs/agents/domain.md`.
