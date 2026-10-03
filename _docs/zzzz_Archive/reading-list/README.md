# ReadingList / Later migration archive

Archived on 2026-10-03. `apps/ReadingList` was the original location of the
Later app in this repository. On 2026-09-22, its source and all 24 relevant
commits were extracted into [sethkvam/later](https://github.com/sethkvam/later).
The standalone checkout is `~/__projects/later`.

The [original migration handoff](_docs/later.md) is preserved byte-for-byte from
dotfiles commit `104d4745fdff0e01aa623816d28f680669f9a48b`. It describes the
layout and setup at migration time. Current development instructions and the
commit mapping belong to Later's
[migration record](https://github.com/sethkvam/later/blob/master/docs/MIGRATION.md).

No app source remains tracked under `apps/ReadingList` in dotfiles. After the
pruning described below, that ignored directory contains only the old 1Password
`.env` named pipe and its parent folders. This archive preserves the historical
handoff, architecture section, and cleanup evidence.

Imported [Later handoff issues](../../../.scratch/later-handoffs/README.md)
retain their recorded state and Later ownership. Archiving this history does
not resolve the work described in those issues.

## Cleanup audit — 2026-10-03

The old directory was checked against `~/__projects/later` before pruning.
The audit compared private data read-only and did not open either `.env` pipe.

- All 221 tracked app files match the extracted revision's Git blobs and modes.
  The eight ADRs (0003–0010) and both design documents also match that revision.
- All 32 old analytics evidence files have byte-identical copies in Later.
- All 730 old analytics links exist in Later's 1,908-row link table. Of the old
  columns, 729 rows match exactly; one has additional cached content and related
  metadata. No previously populated field became empty. Reading decisions and
  latest-occurrence identities for these records match.
- All 710 old tweet observations exist among Later's 929 observations. Their
  only differences are evidence paths rebased to the standalone checkout. All
  eight referenced evidence directories, responses, and summaries exist there.
- Seven remaining regular files are generated Python caches, Xcode user state,
  and `.DS_Store`. They add no app source or design material to migrate.
- Both the old and standalone `analytics/.env` paths are mode-0600 named pipes.
  Their contents were not opened. Retire the old mount through its 1Password
  configuration before removing the old directory; a filesystem inventory does
  not establish whether the provider still manages that path.

The original Dotfiles system overview was outside the extracted paths. Its
[ReadingList architecture section](architecture-at-extraction.md) is now
preserved here with its source commit and original validation limits. Later's
current architecture overview should be maintained in the standalone repository;
the Dotfiles overview keeps only the ownership boundary and archive pointer.

No missing source, design documents, analytics record identities, or request
evidence were found. The two original Later handoff issues remain outside that
directory and retain their recorded state.

## Pruning completed — 2026-10-03

After a fresh data/evidence comparison, 40 obsolete regular files totaling
8,082,795 bytes and their unused directory trees were moved to macOS Trash.
This removed the duplicate analytics database, 32 evidence files, and seven
generated/cache/user-state files from Dotfiles. The standalone Later checkout
was not modified.

Only `apps/ReadingList/analytics/.env` remains, with its original inode and mode
preserved. Its parent folders and the repository ignore rule remain until the
old mount is retired through 1Password.

Follow-up work is recorded as separate issues in the
[Later handoff tracker](../../../.scratch/later-handoffs/README.md): maintaining
Later's architecture overview, retiring the old mount and removing its parent
folders, reconciling the validation handoff, and reconciling the reading-desk
handoff. Issue files hold their canonical state and acceptance criteria.
