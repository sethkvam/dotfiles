Run it from the existing Stow package, not the dotfiles repo root:
    cd ~/.dotfiles/STOWED/agents

    npx skills@latest add mattpocock/skills \
    --agent codex \
    --copy
    
Choose the skills you want. --copy ensures their actual contents—rather than links to an external cache—land under:
    STOWED/agents/.agents/skills/

Then track and activate them:
    git -C ~/.dotfiles add STOWED/agents/.agents
    git -C ~/.dotfiles diff --cached

    stow --dir="$HOME/.dotfiles/STOWED" \
    --target="$HOME" \
    --restow agents

Commit both the skill directories and .skill-lock.json if generated. The files are the reproducible source of truth; the lock file is useful update/inventory metadata but isn’t sufficient by itself for a fresh-machine restore.

For future updates:
    cd ~/.dotfiles/STOWED/agents
    npx skills@latest update -p
    git -C ~/.dotfiles diff

Avoid -g for this workflow: global installation writes directly into your home directory instead of first putting the source files under Git. The CLI’s default project location for Codex is .agents/skills, while -g uses ~/.codex/skills. Skills CLI documentation

One nuance: Matt Pocock’s setup-matt-pocock-skills is intended to configure each individual project. Install that skill here, but run it later inside whichever project you want configured—not inside the dotfiles package. Matt Pocock skills README