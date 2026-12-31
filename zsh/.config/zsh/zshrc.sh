# zshrc

# ZSH Plugins
plugins=(
  aws
  zsh-autosuggestions
  zsh-syntax-highlighting
  brew
  aliases
  thefuck
)

# Environment Variables
export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$HOME/.local/bin:$HOME/go/bin:$PATH"
export ZSH="$HOME/.config/zsh"

export EDITOR=nvim
export ZSH_THEME="powerlevel10k/powerlevel10k"
export ONYX_PATH="$HOME/.onyx"
# Set KEYID (your GPG key id) in ~/.profile.local for encrypt_file.
export LS_COLORS="di=1;35:ln=35:so=32:pi=33:ex=31:bd=34;46:cd=34;43:su=30;41:sg=30;46:tw=30;42:ow=30;43"
export TZ=UTC

# Normalize fpath before oh-my-zsh runs compinit. Homebrew's shellenv exports FPATH, so child shells
# (tmux, Claude Code) inherited the parent's finished fpath. oh-my-zsh then saw an fpath
# that differed from the one stored in ~/.zcompdump and rebuilt the dump (~1 s) on most new shells.
# Drop the entries oh-my-zsh and grok add themselves, dedupe, and keep FPATH out of the environment.
typeset -gU fpath
fpath=("${HOMEBREW_PREFIX:-/opt/homebrew}/share/zsh/site-functions" ${${fpath:#$ZSH/*}:#$HOME/.grok/*})
typeset +x FPATH

# From /etc/zshrc, which ~/.zshenv skips (NO_GLOBAL_RCS); its `locale` check cost an exec per shell.
setopt COMBINING_CHARS
disable log
HISTFILE=${ZDOTDIR:-$HOME}/.zsh_history

# Startup and per-prompt speed (each exec costs time):
# - fpath dirs pass compaudit, so skip the audit on every shell.
# - p10k draws the git status itself; turn off oh-my-zsh's async git prompt worker.
# - p10k otherwise runs `who -m` to detect SSH; preset "not SSH" for local shells.
ZSH_DISABLE_COMPFIX=true
# autosuggestions: bind widgets once instead of re-wrapping ~980 widgets at every prompt.
ZSH_AUTOSUGGEST_MANUAL_REBIND=1
zstyle ':omz:alpha:lib:git' async-prompt no
[[ -z "$SSH_CONNECTION$SSH_CLIENT$SSH_TTY" && -n "$TTY" ]] && typeset -gx P9K_SSH=0 _P9K_SSH_TTY=$TTY

# ZSH Source Files
source $ZSH/oh-my-zsh.sh
[[ -f "$HOME/.profile.local" ]] && source "$HOME/.profile.local"
for _f in "$HOME/.config/zsh/custom"/*.zsh; do
  [[ -f "$_f" ]] && source "$_f"
done
unset _f

# oh-my-zsh git plugin, loaded here instead of via plugins=(): it runs `git version` on every shell only to
# gate a few aliases. Answer that call from the Homebrew Cellar path (.../git/<version>/bin/git).
_git_ver=${${commands[git]:A}:h:h:t}
if [[ $_git_ver == <->.<->* ]]; then
  function git { if [[ $1 == version ]]; then print -r -- "git version $_git_ver"; else command git "$@"; fi }
fi
source $ZSH/plugins/git/git.plugin.zsh
(( $+functions[git] )) && unfunction git
unset _git_ver

# OSC 7 cwd reporting forks twice per prompt (omz_urlencode). tmux tracks pane cwd itself and Ghostty's
# shell integration already reports it, so drop the hook.
add-zsh-hook -d precmd omz_termsupport_cwd

# Aliases
alias vim="nvim"
alias c="clear"
alias vi="nvim"
alias ga="git add ."
alias gc="git commit"
alias gp="git push -u origin main"
alias vimrc="vim $HOME/.config/nvim/init.lua"
alias zshrc="vim $HOME/.config/zsh/zshrc.sh"
alias now="date +'%l:%M%p'"
alias yabairc="vi $HOME/.config/yabai/yabairc"
alias skhdrc="vi $HOME/.config/skhd/skhdrc"
alias spacebarrc="vi $HOME/.config/spacebar/spacebarrc"
alias cloud="cd \"$HOME/Library/Mobile Documents/com~apple~CloudDocs\""
alias sl="ls"

# tmux no longer autostarts — cmux is the local multiplexer. tmux is kept for
# remote hosts: `cmux mosh-tmux` attaches to named sessions there.
# These replace the oh-my-zsh tmux plugin's aliases, which also wrapped `tmux`
# itself and forced TERM=screen-256color over the tmux-256color in .tmux.conf.
alias ta="tmux attach -t"
alias tad="tmux attach -d -t"
alias ts="tmux new-session -s"
alias tl="tmux list-sessions"
alias tksv="tmux kill-server"
alias tkss="tmux kill-session -t"

colors() {
  for i in {0..255}; do print -Pn "%K{$i} %k%F{$i}${(l:3::0:)i}%f " ${${(M)$((i%6)):#3}:+$'\n'}; done
}
