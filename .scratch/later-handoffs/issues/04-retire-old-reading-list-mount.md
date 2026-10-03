# 04: Retire the old ReadingList 1Password mount and remove its directory

Category: enhancement
Status: ready-for-human
State: open
Owner: sethkvam/dotfiles
Blocked by: Owner access to 1Password environment configuration.

## Scope

Retire the old environment mount at
`~/.dotfiles/apps/ReadingList/analytics/.env` through 1Password, then remove the
remaining empty ReadingList directory tree. The standalone Later mount is
`~/__projects/later/analytics/.env` and must remain configured.

Both paths were mode-0600 named pipes during the 2026-10-03 audit. Filesystem
metadata alone does not establish whether 1Password still manages the old path.
See the [cleanup audit](../../../_docs/zzzz_Archive/reading-list/README.md).

## Acceptance criteria

- [ ] Inspect the 1Password environment's mount configuration without exposing
      its secret values.
- [ ] Confirm the standalone Later mount remains configured, then disable or
      remove the obsolete Dotfiles mount through 1Password.
- [ ] Verify the old mount is retired and cannot be recreated by its provider.
      If a stale FIFO remains, remove it only after that confirmation.
- [ ] Remove the now-empty `apps/ReadingList/analytics` and `apps/ReadingList`
      directories, checking for newly created files first.
- [ ] Preserve the archive and document completion here. Keep the ignore rule
      protecting the old location until provider cleanup is established.

## Comments

2026-10-03: Captured at the owner's request. All 40 duplicate/generated regular
files and their unused directory trees were moved to macOS Trash after a fresh
comparison with Later. Only the old named pipe and its parent folders remain;
the pipe's inode and mode are unchanged.
