# Xcode skills review

Reviewed on 2026-09-06. No evidence of malicious behavior was found in the
reviewed snapshot. This is a bounded static review, not a guarantee of safety,
an authentication of Apple authorship, or a review of future upstream changes.

## Source and scope

- Repository: [mariusfanu/xcode-skills](https://github.com/mariusfanu/xcode-skills).
- Reviewed commit: [`eac75420373906011b1768b4548ec56318fa48e6`](https://github.com/mariusfanu/xcode-skills/tree/eac75420373906011b1768b4548ec56318fa48e6).
- Inspected all 10 skill entry points, the complete Python helper, repository
  manifests, and security-relevant reference passages. Scanned all 88 repository
  files for sensitive-data access, external destinations, hidden instructions,
  command execution, persistence, and unusual Unicode controls.
- Installed scope: 82 files under `plugins/xcode-skills/skills/`: 10 `SKILL.md`
  entry points, 71 Markdown references, and one Python helper.

## Findings and limits

- No credential harvesting, automatic external uploads, remote payload
  execution, persistence mechanisms, or obfuscated instructions were found.
  The tree contains no symlinks, binaries, install hooks, or MCP server code.
- `audit-xcode-security-settings/scripts/filter_build_settings.py` uses only
  Python's standard library. It reads a supplied JSON file and the bundled
  settings reference, applies a regex filter, and prints matching settings.
  It contains no network, subprocess, or file-writing operations. A supplied
  regex and input are not resource-bounded, so this is a local helper rather
  than a hardened service for hostile inputs.
- Five skills claim Apple authority and say their technical guidance supersedes
  prior model training. These are unverified attribution and accuracy claims,
  not authority over user instructions or agent safety rules. The repository
  calls itself an unofficial export; no comparison with an Apple-distributed
  Xcode export was performed. SDK/API accuracy was not comprehensively tested.
- Some workflows assume Xcode-specific tools. In particular, device interaction
  requires `DeviceInteraction*` tools, while the security audit uses Xcode
  project tools. Installing the files does not provide those tools. Live Xcode
  and device workflows were not exercised.
- Bounds-safety adoption can prepare a local compiler-crash reproducer and ask
  the user to submit it to Apple's Feedback Assistant. The documented workflow
  does not upload it automatically; such archives can contain project source.
- Modernization and hardening workflows can change source, build settings, and
  entitlements when invoked. Installation itself only copied the skill files.

## Installation and verification

Used the existing `bunx skills@1.5.22` convention from `STOWED/agents`, with
`--skill '*' --agent codex --copy --yes` and installer telemetry disabled.
The source was the locally reviewed checkout, so installed skill contents
were not fetched again from a moving branch. Bun resolved the CLI's missing
runtime dependencies. No upstream plugin or marketplace registration was added.

Copied files reside in `STOWED/agents/.agents/skills/`. The existing `~/.agents`
symlink exposes them without a Stow change. The ten generated entries in
`STOWED/agents/skills-lock.json` were given their GitHub source, upstream skill
paths, and the reviewed commit as `ref`, preserving installer-generated hashes.
Future upgrades require selecting and reviewing a newer ref. Existing skills
and both pre-existing lockfiles' unrelated entries were preserved.

Verification passed for byte-for-byte source parity across all 82 files,
file permissions, all ten Skills CLI folder hashes, entry-point reference
paths, and discovery through `~/.agents/skills/`. A synthetic fixture verified
the helper's filtering and override markers without modifying its input.
`git diff --check` passed for the tracked changes. The architecture overview
needs no change: package boundaries, provisioning, and managed targets remain
the same.

## Commit preparation

The commit check subsequently found upstream whitespace errors in 14 files
that the earlier tracked-only check did not include. Removed trailing spaces
and excess blank lines at EOF in those files, with no non-whitespace changes.
Refreshed the affected folder hashes in the root lockfile. The installed copies
therefore differ from the reviewed upstream snapshot only by this cleanup;
the pinned source ref remains unchanged. The staged whitespace check covers
all new files before commit.
