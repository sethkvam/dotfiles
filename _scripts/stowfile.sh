# shellcheck shell=bash
# USAGE: -D to delete. -R to refresh. --simulate to test

#stow --simulate --verbose --target="$HOME" zsh git tmux ssh npm mise
# --simulate

# stow tmux emacs zsh git ssh npm mise codex opencode agents

# cd ~/.dotfiles/STOWED #FROM INSIDE OF /STOWED
cd "$STOW_DIR" || exit

stow --target="$HOME" --verbose stow
stow --target="$HOME" --verbose tmux
stow --target="$HOME" --verbose emacs
stow --target="$HOME" --verbose zsh
stow --target="$HOME" --verbose git
stow --target="$HOME" --verbose ssh
stow --target="$HOME" --verbose npm
stow --target="$HOME" --verbose mise
stow --target="$HOME" --verbose uv
stow --target="$HOME" --verbose ai-credits
stow --no-folding --target="$HOME" --verbose codex-limit-watch
stow --target="$HOME" --verbose x-bookmarks
# Pre-create machine-local target directories so a fresh install gets leaf
# links instead of folding runtime directories into the repository.
mkdir -p \
  "$HOME/.codex/rules" \
  "$HOME/.agents/skills" \
  "$HOME/.local/bin" \
  "$HOME/.local/share/bash-guard" \
  "$HOME/.local/share/imessage-todo" \
  "$HOME/.config/opencode" \
  "$HOME/.config/opencode/skills/i-have-adhd"
stow -R --target="$HOME" --verbose agents # codex, opencode, etc.

rehash
reloadzsh
bupd
