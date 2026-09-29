---
status: accepted
---

# Host-owned Codex base config with a chosen-settings seed

`~/.codex/config.toml` is a regular file owned by each Mac, not a Stow link into
this repository. The Codex app rewrites that file constantly: project trust, hook
trust hashes, desktop state, plugin registrations, and versioned absolute paths.
While it was linked, that churn produced most of the file's commits, published
project paths and task titles to Git, and could silently break sync whenever the
app replaced the link with a regular file. The repository now tracks only
`_templates/codex/config.toml`, a seed of deliberately chosen settings that
`_scripts/local-config.py` copies onto a new machine once. Existing links are
detached with a full local backup.

A setting belongs in the seed only if it is a deliberate preference, contains no
host paths or version numbers, and depends on nothing this repository does not
install. That admits the core model, approval, sandbox, feature, and memory
choices and the URL-only OpenAI docs MCP server. It excludes app-managed servers
(computer use, `node_repl`) and the 1Password server, whose binary comes from the
1Password app rather than the Brewfile. Experimental flags are excluded because
they are renamed or removed between releases.

## Considered options

- **Keep the file linked.** Rejected for the churn, privacy, and link-breakage
  reasons above. This decision reverses that earlier arrangement.
- **Merge seed keys into the live file on every setup.** Rejected: it needs a
  format-preserving TOML writer and would overwrite settings changed on purpose,
  such as reasoning effort, which changes during daily use.
- **Adopt chezmoi `modify_` scripts.** Rejected while there is one Mac; revisit
  if machines need different settings.

## Consequences

Seed changes never reach an installed machine automatically. The read-only
`_scripts/local-config-drift-check.py` reports which seed settings differ on this
machine, and a person decides which side to update. `model_reasoning_effort` is
seeded but excluded from that check. Removing the tracked file does not remove
earlier versions from Git history.
