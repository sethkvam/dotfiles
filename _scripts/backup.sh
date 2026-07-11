#!/usr/bin/env bash
set -euo pipefail

cd "$HOME/dotfiles"

rm ./../homebrew/Brewfile
brew bundle dump --file=./../homebrew/Brewfile --force --describe
