# Later moved to its own repository

Source and continued development: [sethkvam/later](https://github.com/sethkvam/later).
Local checkout: `~/__projects/later`.

The migration preserves all 24 relevant commits through dotfiles
`ed59200e16c80948578870bfbbb6cd206796c687`. The app is at the new repository
root; ADRs 0003–0010 remain under `docs/adr`, and design records are under
`docs/design`. The reading glossary lives in Later's `CONTEXT.md`.
See [migration details and commit mapping](https://github.com/sethkvam/later/blob/master/docs/MIGRATION.md).

Build with `bash ~/__projects/later/scripts/build.sh mac`.
The explicit install command is `bash ~/__projects/later/scripts/update-mac.sh`.
Installed app and library locations, identifiers, and credentials are unchanged.

Ignored analytics data and request receipts have local copies in the new
checkout. The original ignored files remain here, including the live 1Password
mount at `apps/ReadingList/analytics/.env`. Reconfigure that mount in 1Password
to `~/__projects/later/analytics/.env` before using the new `op run` path.
The migration does not read or copy the secret mount.

Dotfiles history and existing issues, pull requests, and unmerged worktrees
remain in dotfiles. Continue app development in the new Later checkout.
