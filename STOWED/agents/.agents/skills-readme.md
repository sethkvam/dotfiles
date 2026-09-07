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

    stow --dir="$HOME/.dotfiles/STOWED" \
    --target="$HOME" \
    --restow agents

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

Avoid -g for this workflow: global installation writes directly into your home directory instead of first putting the source files under Git. The CLI’s default project location for Codex is .agents/skills, while -g uses ~/.codex/skills. Skills CLI documentation

One nuance: Matt Pocock’s setup-matt-pocock-skills is intended to configure each individual project. Install that skill here, but run it later inside whichever project you want configured—not inside the dotfiles package. Matt Pocock skills README
