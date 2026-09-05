#!/usr/bin/env bash
set -u

if ! command -v ai-credits >/dev/null 2>&1; then
  printf 'AI ? | color=gray\n'
  printf '%s\n' '---'
  printf 'ai-credits is not on PATH\n'
  exit 0
fi

if ! ai-credits status --swiftbar 2>/dev/null; then
  printf 'AI ! | color=red\n'
  printf '%s\n' '---'
  printf 'Collector failed; run ai-credits doctor\n'
fi
