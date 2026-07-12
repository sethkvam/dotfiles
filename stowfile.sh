#stow --simulate --verbose --target="$HOME" zsh git tmux ssh npm mise

# cd ~/.dotfiles/STOWED # FROM INSIDE OF /STOWED
stow --target="$HOME" --verbose git
stow --target="$HOME" --verbose zsh
stow --target="$HOME" --verbose tmux
stow --target="$HOME" --verbose ssh
stow --target="$HOME" --verbose npm
stow --target="$HOME" --verbose mise
stow --target="$HOME" --verbose emacs
#stow --target="$HOME" --verbose stow # stopped using rn
stow --target="$HOME" --verbose codex

reloadzsh
