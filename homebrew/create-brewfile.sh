#!/usr/bin/env bash
rm $BREW_DIR/Brewfile
brew bundle dump --file=$BREW_DIR/Brewfile --force
