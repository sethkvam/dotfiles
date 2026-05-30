#!/usr/bin/env bash
rm Brewfile
brew bundle dump --file=./Brewfile --force --describe
