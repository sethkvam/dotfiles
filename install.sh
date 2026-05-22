#!/usr/bin/env bash
set -euo pipefail

echo "Installing Homebrew..."
if ! command -v brew >/dev/null 2>&1; then
    echo "Downloading Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

echo "Installing Homebrew packages..."
brew bundle install --file="$DOTFILES_DIR/Brewfile"

echo "Installing oh-my-zsh..."
sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"

echo "Stowing dotfiles..."
DOTFILES_DIR="${DOTFILES_DIR:-$HOME/dotfiles}"
cd "$DOTFILES_DIR"
chmod +x stowfile.sh
./stowfile.sh

echo "Stowing .local file stubs..."
mkdir TODO_LOCAL
touch TODO_LOCAL/.gitconfig.local
touch TODO_LOCAL/.zshrc.local

echo "Done."