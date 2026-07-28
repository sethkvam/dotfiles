######################## START OMZ CONFIG ########################
# If you come from bash you might have to change your $PATH.
export PATH=$HOME/bin:$HOME/.local/bin:/usr/local/bin:$PATH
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
HIST_STAMPS="dd.mm.yyyy"

# Would you like to use another custom folder than $ZSH/custom?
# ZSH_CUSTOM=/path/to/new-custom-folder

# Which plugins would you like to load?
# Standard plugins can be found in $ZSH/plugins/
# Custom plugins may be added to $ZSH_CUSTOM/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
# Add wisely, as too many plugins slow down shell startup.
plugins=(git mise tmux eza alias-finder zsh-interactive-cd fzf)

# tmux / Oh My Zsh integration
# tmux autostart via Oh My Zsh tmux plugin
#ZSH_TMUX_AUTOSTART=true
#ZSH_TMUX_AUTOCONNECT=true
#ZSH_TMUX_AUTOSTART_ONCE=true
ZSH_TMUX_AUTOQUIT=false
ZSH_TMUX_AUTOREFRESH=true
ZSH_TMUX_FIXTERM=true
ZSH_TMUX_FIXTERM_WITH_256COLOR=tmux-256color

source $ZSH/oh-my-zsh.sh
# User configuration

export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
# export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
if [[ -n $SSH_CONNECTION ]]; then
    export EDITOR='vim'
    else
    export EDITOR='emacs'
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
source <(fzf --zsh)

alias cat='bat'
alias man='batman'

# reapply changes:
alias bupd='brewomz'
alias shellupd='brew update && brew upgrade && omz update'
alias reloadzsh='omz reload && exec zsh'
alias brewomz='shellupd && reloadzsh'
alias sz= 'source ~/.zshrc'
alias zs='sz'

# open ls after cd
cd() {
  builtin cd "$@" && ls
}

alias gs='git status'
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

# Added by LM Studio CLI (lms)
export PATH="$PATH:/Users/kvams/.lmstudio/bin"
# End of LM Studio CLI section

export DOTNET_ROOT="/opt/homebrew/opt/dotnet/libexec"

[[ -f "$HOME/.zshrc.emacs" ]] && source "$HOME/.zshrc.emacs"
[[ -f "$HOME/.zshrc.tmux" ]] && source "$HOME/.zshrc.tmux"

# Local machine-specific config; (mindful of committing)
[[ -f "$HOME/.zshrc.local" ]] && source "$HOME/.zshrc.local"
[[ -f "$HOME/.local/bin/env" ]] && . "$HOME/.local/bin/env"

#alias firefox-dev='~/.local/share/umake/web/firefox-dev/firefox'
#alias ll='ls -alF'
#alias la='ls -A'
#alias enteruni='ssh -p 922 user@linux.example.edu'
#alias enterpcx='ssh -p 922 user@proj.example.edu'
# trying to add l='ls -la -Rt' to list sorted by date
# none of these were working at all tho 8-2-17

# mise
if command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
fi
### MANAGED BY RANCHER DESKTOP START (DO NOT EDIT)
export PATH="/Users/kvams/.rd/bin:$PATH"
### MANAGED BY RANCHER DESKTOP END (DO NOT EDIT)

# bun completions
[ -s "/Users/kvams/.bun/_bun" ] && source "/Users/kvams/.bun/_bun"

# bun
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"
