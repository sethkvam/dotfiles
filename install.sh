#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

stow zsh
stow git
stow tmux
stow npm

mkdir TODO_LOCAL
touch TODO_LOCAL/.gitconfig.local
touch TODO_LOCAL/.zshrc.local