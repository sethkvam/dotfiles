#stow --simulate --verbose --target="$HOME" zsh git tmux ssh npm mise

# stow tmux emacs zsh git ssh npm mise codex

# cd ~/.dotfiles/STOWED #FROM INSIDE OF /STOWED
cd $STOW_DIR

stow --target="$HOME" --verbose stow
stow --target="$HOME" --verbose tmux
stow --target="$HOME" --verbose emacs
stow --target="$HOME" --verbose zsh
stow --target="$HOME" --verbose git
stow --target="$HOME" --verbose ssh
stow --target="$HOME" --verbose npm
stow --target="$HOME" --verbose mise
stow --target="$HOME" --verbose codex

reloadzsh
bupd
