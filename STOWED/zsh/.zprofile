# Login-shell setup

# Static equivalent of `eval "$(brew shellenv)"`, which forks brew for ~45 ms on
# every login shell. Compare against `brew shellenv` if Homebrew changes its output.
if [[ -x /opt/homebrew/bin/brew ]]; then
  export HOMEBREW_PREFIX=/opt/homebrew HOMEBREW_CELLAR=/opt/homebrew/Cellar HOMEBREW_REPOSITORY=/opt/homebrew
elif [[ -x /usr/local/bin/brew ]]; then
  export HOMEBREW_PREFIX=/usr/local HOMEBREW_CELLAR=/usr/local/Cellar HOMEBREW_REPOSITORY=/usr/local/Homebrew
fi

if [[ -n ${HOMEBREW_PREFIX:-} ]]; then
  fpath[1,0]="$HOMEBREW_PREFIX/share/zsh/site-functions"
  export FPATH
  export PATH="$HOMEBREW_PREFIX/bin:$HOMEBREW_PREFIX/sbin${PATH+:$PATH}"
  [ -z "${MANPATH-}" ] || { export MANPATH="${MANPATH%"${MANPATH##*[!:]}"}"; export MANPATH=":${MANPATH#"${MANPATH%%[!:]*}"}"; }
  export INFOPATH="$HOMEBREW_PREFIX/share/info:${INFOPATH:-}"
fi


# Added by Antigravity CLI installer
export PATH="/Users/kvams/.local/bin:$PATH"
