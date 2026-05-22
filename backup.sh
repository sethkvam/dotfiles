#!/usr/bin/env bash
set -euo pipefail

cd "$HOME/dotfiles"

brew bundle dump --file=./Brewfile --force --describe

git status