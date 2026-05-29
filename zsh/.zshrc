######################## START OMZ CONFIG ########################
# If you come from bash you might have to change your $PATH.
export PATH=$HOME/bin:$HOME/.local/bin:/usr/local/bin:$PATH
# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"
# Set name of the theme to load --- if set to "random", it will
# load a random theme each time Oh My Zsh is loaded, in which case,
# to know which specific one was loaded, run: echo $RANDOM_THEME
# See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="robbyrussell"

# Set list of themes to pick from when loading at random
# Setting this variable when ZSH_THEME=random will cause zsh to load
# a theme from this variable instead of looking in $ZSH/themes/
# If set to an empty array, this variable will have no effect.
# ZSH_THEME_RANDOM_CANDIDATES=( "robbyrussell" "agnoster" )

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion.
# Case-sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Uncomment one of the following lines to change the auto-update behavior
# zstyle ':omz:update' mode disabled  # disable automatic updates
# zstyle ':omz:update' mode auto      # update automatically without asking
# zstyle ':omz:update' mode reminder  # just remind me to update when it's time

# Uncomment the following line to change how often to auto-update (in days).
# zstyle ':omz:update' frequency 13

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
plugins=(git mise)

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

alias shellupd='brew update && brew upgrade && omz update'

#alias python=/usr/bin/python3
#alias python2=/usr/bin/python2
alias emacs='emacs --no-window-system'

# Added by LM Studio CLI (lms)
export PATH="$PATH:/Users/kvams/.lmstudio/bin"
# End of LM Studio CLI section

# CODEX
#export CODEX_HOME="~/__projects/codex"

# sfw: Socket Security (package/dependency safety)
alias pnpm='sfw pnpm'
alias npm='sfw npm'
alias npx='sfw npx'
alias yarn='sfw yarn'
# Python
alias pip='sfw uv pip'
alias uv='sfw uv'
# Rust
alias cargo='sfw cargo'

# reapply changes:
alias reloadzsh='omz reload && exec zsh'

# Local machine-specific config; not committed
[[ -f "$HOME/.zshrc.local" ]] && source "$HOME/.zshrc.local"


# mise
if command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
fi



. "$HOME/.local/bin/env"

###########
#COPYING FROM BASH - NEEDS TESTING
###########

----------
alias cdwin='cd ../../mnt/c/Users/you/Dev'
alias cdweb='cd ../../mnt/c/xampp/htdocs/preview.example'

export DOCKER_HOST=tcp://127.0.0.1:2375
#export DISPLAY=:0

export PATH=~/bin:$PATH

# export PS1="\[\e[33m\]\u\[\e[m\]\[\e[37;40m\]@\[\e[m\]\[\e[36m\]\w\[\e[m\] "
export PS1="\[\033[0;32m\]\u@\h:\e[0;93m\w \e[0;93m$ \e[m" 
# \e[m

alias piggydev='tmux new-session \; split-window -h \; split-window -v \; resize-
pane -x 132 -y 43 \; send-keys "cd ~/coursework/piggy/" C-m'

alias tmux-vert3="tmux new-session \; split-window -v \;"

# check window size after each command; if necessary,
# update the values of LINES and COLUMNS
shopt -s checkwinsize

# enable bash completion in interactive shells
if [ -f /etc/bash_completion ] && ! shopt -oq posix; then
	. /etc/bash_completion
fi

# enable color support of ls and add handy aliases
if [ -x /usr/vin/dircolors ]; then
	test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
	alias ls = 'ls --color=auto'
	alias grep = 'grep --color=auto'
	alias fgrep = 'fgrep --color=auto'
	alias egrep = 'egrep --color=auto'
fi

alias firefox-dev='~/.local/share/umake/web/firefox-dev/firefox'
alias ll='ls -alF'
alias la='ls -A'
#alias ls='ls -ls'
alias emacs='emacs -nw'
alias loadbash='. ~/.bashrc'
alias enteruni='ssh -p 922 user@linux.example.edu'
alias enterpcx='ssh -p 922 user@proj.example.edu'

# trying to add l='ls -la -Rt' to list sorted by date
# none of these were working at all tho 8-2-17

# MAN PAGE COLORS via russellparker.me
export MANROFFOPT='-c'
export LESS_TERMCAP_mb=$(tput bold; tput setaf 2)
export LESS_TERMCAP_md=$(tput bold; tput setaf 6)
export LESS_TERMCAP_me=$(tput sgr0)
export LESS_TERMCAP_so=$(tput bold; tput setaf 3; tput setab 4)
export LESS_TERMCAP_se=$(tput rmso; tput sgr0)
export LESS_TERMCAP_us=$(tput smul; tput bold; tput setaf 7)
export LESS_TERMCAP_ue=$(tput rmul; tput sgr0)
export LESS_TERMCAP_mr=$(tput rev)
export LESS_TERMCAP_mh=$(tput dim)
