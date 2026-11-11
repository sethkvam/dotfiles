Run it from the existing Stow package, not the dotfiles repo root:
    cd ~/.dotfiles/STOWED/agents

    bunx skills@1.5.22 add mattpocock/skills \
    --agent codex \
    --copy
    
Choose the skills you want. --copy ensures their actual contents—rather than links to an external cache—land under:
    STOWED/agents/.agents/skills/

Then track and activate them:
    git -C ~/.dotfiles add STOWED/agents/.agents STOWED/agents/skills-lock.json
    git -C ~/.dotfiles diff --cached

    bash ~/.dotfiles/_scripts/stowfile.sh --simulate
    bash ~/.dotfiles/_scripts/stowfile.sh

Use the runner, not a raw `stow --restow agents`: the package's ignore file keeps
Stow out of the skill roots, and the runner's `link-agent-skills.py` step is what
exposes each skill folder.

Commit both the skill directories and `STOWED/agents/skills-lock.json`. The files are the reproducible source of truth; the root lock file is the updater inventory but isn’t sufficient by itself for a fresh-machine restore. Do not keep a second `.agents/.skill-lock.json`.

For future updates:
    cd ~/.dotfiles/STOWED/agents
    bunx skills@1.5.22 update -p
    git -C ~/.dotfiles diff

Some tracked skills contain local routing and completion-rule adaptations. Review
the [instruction audit](../../../_docs/research/instruction-skill-audit-2026-09-06.md)
and preserve applicable local changes when updating upstream copies. Lock entries
record upstream provenance; do not replace them with invented upstream hashes for
local edits.

The 2026-09-25 Matt Pocock refresh used upstream commit
`c55ee46073ed923f86ce59a5eb3b6d895095d1b7`. It preserved local review scoping in
`code-review`, blocked-runtime investigation in `diagnosing-bugs`, bounded
delegation in `research`, and Codex invocation guidance in
`writing-for-agents/SKILL-MECHANICS.md`. Compare future updates against the
upstream hashes in the lockfile before merging these adaptations.

Emil Kowalski's `prototype` is installed as `emil-prototype` (directory and
frontmatter name) so it can coexist with Matt Pocock's `prototype`. Preserve
that alias when updating. Its lock entry keeps the upstream `skills/prototype`
path and upstream content hash; the name change is a local adaptation.
`write-swift` also omits an upstream extra blank line at EOF.

Avoid -g for this workflow: global installation writes directly into your home directory instead of first putting the source files under Git. The CLI’s default project location for Codex is .agents/skills, while -g uses ~/.codex/skills. Skills CLI documentation

One nuance: Matt Pocock’s setup-matt-pocock-skills is intended to configure each individual project. Install that skill here, but run it later inside whichever project you want configured—not inside the dotfiles package. Matt Pocock skills README

The 2026-09-25 selected third-party refresh records commit-pinned upstream
hashes in the root lockfile, including the Plannotator core skills stored under
`.codex/skills`. Plannotator skills and the CLI are matched to release `v0.27.20`;
its restore script verifies the release checksum and GitHub attestation.
`audit-xcode-security-settings` retains its discovery metadata, and Xcode skill
Markdown retains local trailing-whitespace normalization. Newly installed
Markdown references also omit upstream trailing whitespace and extra EOF lines.
`app-resizability` replaces upstream
`uikit-app-modernization`. `wayfinder-maps` now points to upstream
`skills/wayfinder-maps/SKILL.md`; its two files only gain final newlines.

The additional 2026-09-25 requested batch installs 32 new skill folders in
`.agents/skills` and refreshes `show-me` provenance while preserving its existing
body and implicit invocation policy. The three Plannotator extras match CLI
release `v0.27.20`. New skill copies retain automatic discovery in line with
`writing-for-agents/SKILL-MECHANICS.md`; Claude-only
`disable-model-invocation: true` flags are omitted locally.

`constitution-first` and `lossless-migration` bundle `EXAMPLES.md`,
`METHODOLOGY.md`, and `RESPONSE.md` from each package's upstream `shared/`
directory, replacing upstream symlinks (including author-specific absolute paths).
Their root-lock hashes follow Skills CLI behavior, which excludes symlinks; the
recorded repository commit also identifies those bundled shared files.
`traces` uses `${SKILL_DIR}/scripts/install.sh` instead of a hard-coded Claude
skill installation path. Markdown trailing whitespace is normalized.

Installation copies these workflows and helpers; it does not provision their
services, credentials, repository rules, or hooks. `plannotator-visual-explainer`
uses the separately approved and installed `nicobailon/visual-explainer`
skill for its general visual path.
The Cloudflare reference pack retains three upstream dangling links to sibling
WebSockets, Access, and WARP guides; its main entrypoint and bundled product
references remain available.
