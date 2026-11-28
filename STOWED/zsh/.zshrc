######################## START OMZ CONFIG ########################
# If you come from bash you might have to change your $PATH.
export PATH=$HOME/bin:$HOME/.local/bin:$PATH
# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
#ZSH_THEME="robbyrussell"
ZSH_THEME="seths"

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"
# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchanggeable.
HYPHEN_INSENSITIVE="true"

zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line if pasting URLs and other text is messed up.
# DISABLE_MAGIC_FUNCTIONS="true"

# Uncomment the following line to disable colors in ls.
# DISABLE_LS_COLORS="true"

# Uncomment the following line to disable auto-setting terminal title.
# DISABLE_AUTO_TITLE="true"

# Uncomment the following line to enable command auto-correction.
# ENABLE_CORRECTION="true"

# Uncomment the following line to display red dots whilst waiting for completion.
# You can also set it to another string to have that shown instead of the default red dots.
# e.g. COMPLETION_WAITING_DOTS="%F{yellow}waiting...%f"
# Caution: this setting can cause issues with multiline prompts in zsh < 5.7.1 (see #5765)
COMPLETION_WAITING_DOTS="true"

# Uncomment the following line if you want to disable marking untracked files
# under VCS as dirty. This makes repository status check for large repositories
# much, much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment the following line if you want to change the command execution time
# stamp shown in the history command output.
# You can set one of the optional three formats:
# "mm/dd/yyyy"|"dd.mm.yyyy"|"yyyy-mm-dd"
# or set a custom format using the strftime function format specifications,
# see 'man strftime' for details.
HIST_STAMPS="yyyy-mm-dd"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
# fzf and eza are set up directly below to avoid plugin startup cost.
plugins=(tmux zsh-interactive-cd)

# tmux / Oh My Zsh integration
# tmux autostart via Oh My Zsh tmux plugin
#ZSH_TMUX_AUTOSTART=true
#ZSH_TMUX_AUTOCONNECT=true
#ZSH_TMUX_AUTOSTART_ONCE=true
#ZSH_TMUX_AUTOQUIT=false
ZSH_TMUX_AUTOREFRESH=true
ZSH_TMUX_FIXTERM=true
ZSH_TMUX_FIXTERM_WITH_256COLOR=tmux-256color

# Skip OMZ's completion-directory permission audit (~12 ms at startup).
ZSH_DISABLE_COMPFIX=true

source $ZSH/oh-my-zsh.sh
# User configuration

# Sets REPLY to a cached copy of `<tool> <args>` output, so startup can source it
# without forking the tool. Homebrew paths are versioned, so an upgrade changes
# the cache name and regenerates the file.
_init_cache() {
  local bin=${commands[$1]} dir=${XDG_CACHE_HOME:-$HOME/.cache}/zsh-init
  [[ -n $bin ]] || return 1
  REPLY=$dir/$1-${${bin:A}//\//_}.zsh
  [[ -s $REPLY && ! $bin -nt $REPLY ]] && return 0
  command mkdir -p "$dir" || return 1
  command rm -f -- "$dir/$1-"*(N)
  "$bin" "${@:2}" >| "$REPLY.$$" && [[ -s $REPLY.$$ ]] && command mv -f -- "$REPLY.$$" "$REPLY"
}

# fzf: load after OMZ so Tab falls back to zsh-interactive-cd.
_init_cache fzf --zsh && source "$REPLY"
if [[ -z ${FZF_DEFAULT_COMMAND:-} ]] && (( $+commands[rg] )); then
  export FZF_DEFAULT_COMMAND='rg --files --hidden --glob "!.git/*"'
fi

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
if [[ -n $SSH_CONNECTION ]]; then
    export EDITOR='vim'
    else
    export EDITOR='emacs -nw'
fi

# Compilation flags
# export ARCHFLAGS="-arch $(uname -m)"

# Set personal aliases, overriding those provided by Oh My Zsh libs,
# plugins, and themes. Aliases can be placed here, though Oh My Zsh
# users are encouraged to define aliases within a top-level file in
# the $ZSH_CUSTOM folder, with .zsh extension. Examples:
# - $ZSH_CUSTOM/aliases.zsh
# - $ZSH_CUSTOM/macos.zsh
# For a full list of active aliases, run `alias`.
#
# Example aliases
# alias zshconfig="mate ~/.zshrc"
# alias ohmyzsh="mate ~/.oh-my-zsh"
######################## END OMZ CONFIG ########################
SAVEHIST=9000
HISTSIZE=9999 # set HISTSIZE > SAVEHIST
# Lines marked "[OMZ]" are already set by Oh My Zsh; uncomment them if moving off it.
# [OMZ] HISTFILE=~/.zsh_history
# [OMZ] setopt EXTENDED_HISTORY         # include timestamp
setopt HIST_BEEP                # beep if attempting to access a history entry which isn’t there
# [OMZ] setopt HIST_EXPIRE_DUPS_FIRST   # trim dupes first if history is full
#setopt HIST_IGNORE_ALL_DUPS     # Delete old event if new is dup
setopt HIST_FIND_NO_DUPS        # do not display previously found command
# [OMZ] setopt HIST_IGNORE_DUPS         # do not save duplicate of prior command
# [OMZ] setopt HIST_IGNORE_SPACE        # do not save if line starts with space
setopt HIST_REDUCE_BLANKS       # strip superfluous blanks
# [OMZ] setopt SHARE_HISTORY       # don’t wait for shell to exit to save history lines

# [OMZ] autoload -U colors && colors

bindkey '^[[A' history-beginning-search-backward
bindkey '^[[B' history-beginning-search-forward

autoload -Uz zmv
alias zcp='zmv -C'
alias zln='zmv -L'

# "If a command is issued that can’t be executed as a normal command,
  # and the command is the name of a directory, perform the cd command
  # to that directory."
  # https://zsh.sourceforge.io/Doc/Release/Options.html#Changing-Directories
  #
  # That is, enter a path to cd to it
# [OMZ] setopt auto_cd auto_pushd

# zsh options
  # "If a completion is performed with the cursor within a word, and a
  # full completion is inserted, the cursor is moved to the end of the
  # word."
  # https://zsh.sourceforge.io/Doc/Release/Options.html#Completion-4
  # [OMZ] setopt always_to_end

# "Turns on interactive comments; comments begin with a #."
  # https://zsh.sourceforge.io/Intro/intro_16.html
  #
  # That is, enable comments in the terminal. Nice when copying and
  # pasting from documentation/tutorials, and disable part of
  # a command pulled up from history.
  # [OMZ] setopt interactivecomments

alias cat='bat'
alias man='batman'

# reapply changes:
unalias reloadzsh 2>/dev/null || true
reloadzsh() {
  omz reload
}
unalias bupd 2>/dev/null || true
bupd() {
  local bupd_result_file bupd_status=0 bupd_result
  bupd_result_file=$(mktemp "${TMPDIR:-/tmp}/bupd-result.XXXXXX") || return
  # The subshell scopes the cd, so failures, Ctrl-C, and the reload all keep the caller's directory.
  (builtin cd "$HOME/.dotfiles" && BUPD_RESULT_FILE="$bupd_result_file" bash "$HOME/.dotfiles/_scripts/bupd-updates.sh" "$@") || bupd_status=$?
  bupd_result=$(<"$bupd_result_file")
  rm -f -- "$bupd_result_file"
  (( bupd_status == 0 )) || return "$bupd_status"
  [[ $bupd_result != updated ]] || reloadzsh
}
alias shellupd='brew update && brew upgrade && omz update'
alias brewomz='shellupd && reloadzsh'
alias sz='source ~/.zshrc'
alias zs='sz'

# list the directory with eza after cd
cd() {
  builtin cd "$@" && eza
}

alias gs='git status'
alias gp='git pull'
alias gc='git status && git add . && git status &&git commit -m "commit current" && git push && git status'
alias gscp='gitscp'
alias gitscp='git status && git add . && git commit -m "commit current" && git push'

# sfw: Socket Security (package/dependency safety)
alias pnpm='sfw pnpm'
alias npm='sfw npm'
alias npx='sfw npx'
alias yarn='sfw yarn'
alias pip='sfw uv pip' 	# Python
alias uv='sfw uv' 		# Python
alias cargo='sfw cargo' # Rust

# Optional host-installed tools. Put installer-specific additions in .zshrc.local.
if [[ -n ${HOMEBREW_PREFIX:-} && -d "$HOMEBREW_PREFIX/opt/dotnet/libexec" ]]; then
  export DOTNET_ROOT="$HOMEBREW_PREFIX/opt/dotnet/libexec"
fi

[[ -f "$HOME/.zshrc.emacs" ]] && source "$HOME/.zshrc.emacs"
[[ -f "$HOME/.zshrc.tmux" ]] && source "$HOME/.zshrc.tmux"

#alias firefox-dev='~/.local/share/umake/web/firefox-dev/firefox'
alias ll='eza -l'
alias ls='ls -G'
alias la='ls -la'
#alias enteruni='ssh -p 922 user@linux.example.edu'
#alias enterpcx='ssh -p 922 user@proj.example.edu'
alias l='ls -lat'   # newest first

# bun completions
[ -s "$HOME/.bun/_bun" ] && source "$HOME/.bun/_bun"

# bun
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

### MANAGED BY RANCHER DESKTOP START (DO NOT EDIT)
export PATH="/Users/kvams/.rd/bin:$PATH"
### MANAGED BY RANCHER DESKTOP END (DO NOT EDIT)
[[ -d /Applications/Godot_mono.app/Contents/MacOS ]] && path+=(/Applications/Godot_mono.app/Contents/MacOS)

# Host-owned settings and installer additions; mise retains runtime PATH priority.
[[ -f "$HOME/.zshrc.local" ]] && source "$HOME/.zshrc.local"

# mise
_init_cache mise activate zsh && source "$REPLY"
unfunction _init_cache

# zsh-syntax-highlighting must load last, per its docs.
if [[ -n ${HOMEBREW_PREFIX:-} && -f "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
  source "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi


# Added by Antigravity CLI installer
export PATH="/Users/kvams/.local/bin:$PATH"
