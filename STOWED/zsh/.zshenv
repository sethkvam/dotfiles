export ZDOTDIR="$HOME"

[[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"

# Agent shells are non-interactive and often pass unquoted globs such as
# grep --include=*.py; pass an unmatched glob through as text, as bash does.
[[ -o interactive ]] || setopt nonomatch

# Added by the vork installer
export PATH="$HOME/.local/bin:$PATH"
