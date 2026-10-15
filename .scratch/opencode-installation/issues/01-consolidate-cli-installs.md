# 01: Consolidate OpenCode CLI installs and verify the v2 migration

Category: bug
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Created: 2026-10-03
Source: OpenCode installation analysis and reassessment in the originating Codex conversation.
Blocked by: None recorded; refresh host state and assess migration requirements during triage.

## Problem and intended outcome

Four OpenCode installations overlap on this Mac. In the fresh shell checked in
the conversation, `opencode` resolves to a broken Bun v1 launcher ahead of a
working Homebrew v2 CLI. A separate Bun beta remains installed and is explicitly
restored by the repository's global-package manifest.

The proposed outcome is one working, Homebrew-managed CLI, reached by the normal
`opencode` command, with the Desktop app retained independently. Repository
restore instructions should reproduce that choice. Preserve configuration,
credentials, sessions, and application data while validating required v2 behavior.

This ticket captures a recommendation for future implementation. The user asked
to rerun the analysis, then to create this detailed to-do issue. The conversation
did not authorize or perform package removal, migration, or configuration edits.
Creating this ticket does not mark the cleanup complete or certify v2 readiness.

## Verified installation snapshot

Evidence below was collected during the October 3, 2026 reassessment. Refresh it
before implementation; package versions and shell configuration can change.

| Installation | Version | Command or app | Evidence and result |
| --- | --- | --- | --- |
| Bun global `opencode-ai` | `1.18.32` | `~/.bun/bin/opencode` | Package metadata confirms version. Symlink targets `~/.bun/install/global/node_modules/opencode-ai/bin/opencode.exe`, which is an ASCII error placeholder rather than a native executable. |
| Bun global `@opencode-ai/cli` | `0.0.0-beta-18684` | `~/.bun/bin/opencode2` | Package metadata and native binary agree. `--version` printed `opencode2 v0.0.0-beta-18684`, exit 0. |
| Homebrew core `opencode` | `2.0.20` | `/opt/homebrew/bin/opencode` | Symlink targets `/opt/homebrew/Cellar/opencode/2.0.20/bin/opencode`. Receipt identifies `homebrew/core`, stable spec. `--version` printed `opencode v2.0.20`, exit 0. |
| Homebrew cask `opencode-desktop` | `1.18.34` | `/Applications/OpenCode.app` | Caskroom version and app `CFBundleShortVersionString` / `CFBundleVersion` agree. Desktop functionality and updater behavior were not tested. |

### Command resolution and launcher failure

- A fresh `zsh -lic` reported no active `opencode` alias. Its PATH placed
  `~/.bun/bin/opencode` before `/opt/homebrew/bin/opencode`.
- [STOWED/zsh/.zshrc](../../../STOWED/zsh/.zshrc), line 171 at the time of
  analysis, contains `#alias opencode='opencode2'`. The home `.zshrc` showed the
  same commented definition. An already-running terminal can retain an older
  in-memory alias; the fresh-shell result does not describe every open terminal.
- The Bun v1 placeholder says `Error: opencode-ai's postinstall script was not
  run.` Direct process execution failed with `Exec format error`; a shell may
  instead interpret the placeholder and display its explanatory error.
- [STOWED/npm/.npmrc](../../../STOWED/npm/.npmrc) sets `ignore-scripts=true`.
  This is consistent with the placeholder's explanation. Do not globally relax
  that policy merely to repair an installation slated for removal.
- The beta and Homebrew binaries were checked using absolute paths, a temporary
  working directory, and temporary `HOME`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`,
  `XDG_CACHE_HOME`, and `XDG_STATE_HOME`. They did not need access to normal
  OpenCode data to print their versions. This proves executable/version behavior,
  not provider authentication, plugin compatibility, or a successful coding turn.
- Shell initialization emitted sandbox-related cache and completion warnings.
  Those warnings are distinct from the confirmed v1 placeholder failure.

### Repository ownership and other installation checks

- [STOWED/npm/bun-global-packages.txt](../../../STOWED/npm/bun-global-packages.txt)
  contains `@opencode-ai/cli@0.0.0-beta-18684 trust` at line 5 in the snapshot.
  Removing the host package alone leaves a restore path that reinstalls it.
- That manifest does not list `opencode-ai`; the installed v1 copy is additional
  host state. The manifest had no uncommitted changes during the reassessment,
  contrary to the original quoted report.
- [homebrew/Brewfile](../../../homebrew/Brewfile) already declares
  `brew "opencode"` at line 41 in the snapshot.
- [STOWED/npm/readme.md](../../../STOWED/npm/readme.md) includes beta-specific
  inspection, postinstall trust, restore, and `opencode2 --version` examples.
  Review [_scripts/bun-global-install.sh](../../../_scripts/bun-global-install.sh)
  and [_docs/setup.md](../../../_docs/setup.md) for related references when
  implementing. Preserve generic package trust and restore behavior.
- `~/.opencode` did not exist. No matching npm-global OpenCode packages were found
  under the inspected mise Node installations, `/opt/homebrew/lib/node_modules`,
  or `/usr/local/lib/node_modules`. This is a scoped inventory, not proof that no
  custom installation exists elsewhere.
- `~/.local/share/opencode/opencode.db` exists. Its presence does not establish
  which running clients use it or prove cross-version compatibility.

## Corrections to the original analysis

| Original claim or recommendation | Reassessment |
| --- | --- |
| Four installations, with versions 1.18.32, beta-18684, 2.0.20, and Desktop 1.18.34 | Confirmed by installed metadata; beta and Homebrew versions also confirmed by execution. |
| `alias opencode=opencode2` hides both other CLI copies | Stale for a fresh shell: the alias is commented out. Bun v1 now shadows Homebrew directly. |
| CLI versions could not be printed because the sandbox blocked log writes | Temporary home/data directories allowed beta and Homebrew checks to succeed. The v1 launcher has a separate, concrete postinstall failure. |
| Bun v1 could be kept or dropped depending on preference | Recommend removing it for the proposed single-v2 setup: its broken launcher currently intercepts the normal command. If v1 is required, explicitly design and validate that separate setup. |
| The Bun package manifest already has uncommitted changes | No longer true during the reassessment. Refresh Git status before editing. |
| v1 Desktop and v2 CLI sharing a database could cause trouble | A plausible concern was presented without a demonstrated incompatibility. Do not record corruption or unsafe coexistence as established facts. Assess documented migration behavior and required integrations. |
| Nothing is installed through npm or the curl installer | No evidence found in the checked standard locations; qualify the scope of that conclusion. |
| Bun symlinks were created September 24, shortly before later Homebrew installs | Historical observation from the quoted report; timestamps and installation chronology were not reverified. They are not needed to justify cleanup. |
| Desktop auto-updates | Claimed in the quoted report; app version was confirmed, but updater behavior was not tested. |

## Official documentation checked in the reassessment

- [Homebrew core formula](https://formulae.brew.sh/formula/opencode) and
  [formula JSON](https://formulae.brew.sh/api/formula/opencode.json) listed
  `2.0.20` as stable on October 3. Keeping the already-installed core formula is
  a reasonable minimal change; this does not promise it remains the newest
  release when the ticket is implemented.
- [OpenCode download page](https://opencode.ai/download) now gives
  `npm install -g @opencode/cli`, `bun install -g --trust @opencode/cli`, and
  `brew install anomalyco/tap/opencode-v2` for the v2 terminal client. The existing
  `@opencode-ai/cli` is the older beta distribution. These alternatives do not
  require adding another CLI alongside the existing Homebrew core installation.
- [Official v2 migration guide](https://opencode.ai/v2/docs/migrate-v1/) says v1
  and v2 use the same `opencode` command and are no longer installed side by side
  by default. It advises removing package-managed v1 before installing v2.
  Plugins and server clients have changed APIs; terminal settings move to
  `cli.json`. Supported legacy server configuration can remain in its v1 form.
- That guide also says to preserve the v1 setup during validation and avoid
  pointing v1 at configuration converted to v2-only shapes. This matters while
  retaining the v1 Desktop app. Verify providers, agents, permissions, MCP
  servers, and plugins before considering regular v2 use validated.
- [Official changelog](https://opencode.ai/changelog) still listed `1.18.34`
  at the top, while the download page and Homebrew advertised v2. This is a
  documentation/release-channel distinction, not proof that the installed v2
  formula is an unrelated product.
- [V2 troubleshooting](https://opencode.ai/v2/docs/troubleshooting/) describes
  the shared background service. If runtime checks are needed, distinguish a
  binary version check from service health and end-to-end behavior.

## Proposed implementation

1. Refresh the host inventory, shell resolution, package metadata, repository
   status, and current official version-compatible guidance. Confirm whether
   v1-only plugins or integrations are still required. Preserve unrelated work.
2. Keep the existing Homebrew `opencode` formula and Desktop app. Preserve
   OpenCode settings, credentials, session data, and caches during package
   cleanup. Keep a recoverable copy of configuration before any later migration;
   if database migration is actually needed, choose a consistent backup method.
3. Remove the old beta from the tracked Bun manifest and revise its specific
   restore/documentation examples. Retain generic reviewed-postinstall guidance
   for packages that still need it.
4. Remove both Bun-global CLI packages through Bun's package manager. Candidate
   commands for the authorized implementation step are:

   ```sh
   bun remove -g @opencode-ai/cli
   bun remove -g opencode-ai
   ```

   Confirm Bun's current removal options before execution and limit changes to
   these packages. Use the required narrow host-write approval if the active
   environment restricts `~/.bun`. Do not manually delete the OpenCode data
   directory or use an application-wide uninstall command for this cleanup.
5. Leave the alias disabled. Removing the obsolete commented line is optional.
   Use a fresh shell for verification; an existing shell may need `unalias
   opencode` if the old alias is still loaded, plus command-cache refresh.
6. Review required v2 behavior using the existing compatible configuration.
   Port plugins or API integrations only if they are actually present and in
   scope. Keep v1-compatible configuration while Desktop still needs it.
7. Check the existing
   [AI credit estimator issue](../../ai-credit-estimator/issues/01-local-credit-estimator.md)
   if that integration is used on this Mac. Its OpenCode adapter reads the local
   database; do not infer v2 metadata compatibility from CLI startup alone.
   Record any follow-up separately if it expands beyond package cleanup.
8. Review [_docs/architecture/system-overview.md](../../../_docs/architecture/system-overview.md)
   for changed provisioning relationships. Update it only where removing the
   Bun ownership path changes what the diagram represents. If edited, run
   `bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md`.
   The issue capture itself does not change architecture.

## Acceptance criteria

- [ ] Refresh evidence and record installed versions and shell resolution before cleanup.
- [ ] Confirm required v1-only behavior or record that no such dependency was identified.
- [ ] Both Bun CLI packages and their obsolete executable links are removed through the package manager; unrelated Bun packages remain installed.
- [x] The tracked Bun manifest and current setup/restore documentation no longer restore or recommend the removed beta.
- [ ] A fresh interactive login shell has no `opencode` alias and resolves `opencode` to `/opt/homebrew/bin/opencode`.
- [ ] The resolved Homebrew binary prints the expected version; `opencode2` no longer resolves unless an explicitly retained installation is documented.
- [ ] Desktop remains installed; configuration, credentials, and session data are preserved.
- [ ] Required providers, agents, permissions, MCP servers, and plugins are checked for v2 compatibility, with untested behavior explicitly recorded. A version check alone does not satisfy this item.
- [ ] If Desktop is used, verify its required behavior with the retained configuration and record the result separately from CLI validation.
- [ ] Any active local credit-estimator dependency is assessed or linked to a clearly bounded follow-up.
- [ ] The architecture overview is reviewed for affected relationships and validated if changed.
- [ ] Scoped Markdown changes pass whitespace/link checks; no unrelated edits are included.
- [ ] Record final evidence, validation limits, and any follow-up under Comments before closing.

## Scope boundaries and recovery

- This is installation consolidation and a bounded migration check. It does not
  request a package-manager switch, automatic upgrade, new alias, global PATH
  rewrite, new updater, or broad configuration conversion.
- Preserve existing repository trust controls. A broken, redundant install is
  not a reason to turn lifecycle scripts on globally.
- Do not claim database corruption, live provider success, Desktop success, or
  metadata compatibility without supporting evidence.
- If v2 lacks required behavior, stop the migration and record the concrete
  dependency before removing a needed fallback. Any deliberate v1 fallback
  should have an unambiguous command and a reviewed data/configuration boundary.
- Package restoration does not reverse a database or configuration migration.
  Treat those as separate recovery concerns if such changes become necessary.

## Comments

### 2026-10-03 — Conversation capture

The user supplied an earlier four-install analysis and asked whether it was still
current and recommended. The reassessment confirmed the versions, discovered
the disabled alias and broken v1 launcher, successfully checked the beta and
Homebrew binaries in temporary directories, and narrowed the unsupported shared
database warning. The resulting recommendation was to keep Homebrew plus
Desktop, remove both Bun CLIs, reconcile the tracked manifest/docs, and validate
required v2 behavior. The user then requested this detailed local to-do issue.
No installation cleanup was performed as part of that analysis or this capture.

### 2026-10-15 — progress check

`e06d923b` removed `@opencode-ai/cli` from the Bun manifest, and the
OpenCode2-specific review and restore examples in `STOWED/npm/readme.md` are now
generic. On this Mac `~/.bun/bin` holds no OpenCode executable and a fresh
login shell resolves `opencode` only to `/opt/homebrew/bin/opencode`, with no
alias. How the Bun packages were removed was not recorded. The v2 compatibility
checks, Desktop check, credit-estimator assessment, and architecture review
remain open.
