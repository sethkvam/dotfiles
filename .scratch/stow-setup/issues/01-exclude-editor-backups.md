# 01: Exclude editor backup files from Stow

Category: enhancement
Status: needs-triage
State: closed
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: GH#31

**What to build:** Exclude editor backup files from Stow.

## Imported scope and acceptance criteria

## Why

Editor backup files such as todo.txt~ should not be linked into the home directory.

## Next step

Add the smallest appropriate Stow ignore rule and verify it against a representative backup file.

## Source

- Legacy migration: _docs/todo.txt:6
- Origin: _docs/todo.txt line 6
- Captured: 2026-08-02

## Source

- [Original GitHub issue #31](https://github.com/sethkvam/dotfiles/issues/31).
- Original labels: implement. Original state: open; reason: none.
- Created: 2026-08-02T15:36:49Z. Updated: 2026-10-03T16:39:49Z. Closed: not closed.
- Original metadata and body preserved in the migration source snapshot.

## Comments

2026-10-06: Closed. A package's `.stow-local-ignore` replaces the global list, and the global list replaces Stow's built-in defaults, so `\.DS_Store` alone left `~` backups unignored. Added `.+~` and `\#.*\#` to `STOWED/stow/.stow-global-ignore` and every package's `.stow-local-ignore`. A Stow 2.4.1 dry run skipped `todo.txt~`, `#notes#`, and `.zshrc~` and still linked ordinary files. Takes effect on the host after this change reaches `~/.dotfiles` and the `stow` package is restowed.
