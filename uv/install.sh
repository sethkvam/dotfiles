#!/usr/bin/env bash
set -euo pipefail

if command -v uv >/dev/null 2>&1 && [[ -f "$DOTFILES_DIR/uv/tools.txt" ]]; then
  while read -r tool; do
    [[ -z "$tool" || "$tool" =~ ^# ]] && continue
    uv tool install "$tool"
  done < "$DOTFILES_DIR/uv/tools.txt"
fi