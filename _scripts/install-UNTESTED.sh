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

echo "Stowing dotfiles..."
DOTFILES_DIR="${DOTFILES_DIR:-$HOME/dotfiles}"
chmod +x stowfile.sh
./stowfile.sh
cd "$DOTFILES_DIR"

echo "Installing Homebrew packages..."
chmod+x install-brewfile.sh
./install-brewfile.sh

echo "Installing oh-my-zsh..."
sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"

echo "Stowing .local file stubs..."
mkdir TODO_LOCAL
touch TODO_LOCAL/.gitconfig.local
touch TODO_LOCAL/.zshrc.local

# install global npm packages (sfw)
if command -v npm >/dev/null 2>&1 && [[ -f "$DOTFILES_DIR/STOWED/npm/global-packages.txt" ]]; then
  while read -r package; do
    [[ -z "$package" || "$package" =~ ^# ]] && continue
    npm install -g "$package"
  done < "$DOTFILES_DIR/STOWED/npm/global-packages.txt"
fi

echo "Done."

# Persistent uv tools are declared in homebrew/Brewfile and installed above.
