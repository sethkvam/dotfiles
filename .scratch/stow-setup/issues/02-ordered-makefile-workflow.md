# 02: Add an ordered Makefile workflow for Stow setup

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: GH#32

**What to build:** Add an ordered Makefile workflow for Stow setup.

## Imported scope and acceptance criteria

## Why

The legacy workflow calls for Stowing zsh, reloading it, and then Stowing the remaining packages in a loop.

## Next step

Design and validate a safe Makefile target sequence without hiding failures or mutating unrelated packages.

## Source

- Legacy migration: _docs/todo.txt:9-12
- Origin: _docs/todo.txt lines 9-12
- Captured: 2026-08-02

## Source

- [Original GitHub issue #32](https://github.com/sethkvam/dotfiles/issues/32).
- Original labels: implement. Original state: open; reason: none.
- Created: 2026-08-02T15:36:50Z. Updated: 2026-10-03T16:39:53Z. Closed: not closed.
- Original metadata and body preserved in the migration source snapshot.

## Comments
