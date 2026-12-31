# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

source $HOME/.config/zsh/zshrc.sh

# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# iTerm2 only — sourcing this under Ghostty/cmux leaks raw OSC 1337 into the prompt.
if [[ "$TERM_PROGRAM" == "iTerm.app" ]]; then
  test -e "${HOME}/.iterm2_shell_integration.zsh" && source "${HOME}/.iterm2_shell_integration.zsh"
fi

HISTSIZE=100000
SAVEHIST=250000
setopt append_history
setopt inc_append_history_time
# Lock the history file with fcntl instead of a lock symlink made and deleted after every command.
setopt hist_fcntl_lock
export PYENV_ROOT="$HOME/.pyenv"
command -v pyenv >/dev/null || export PATH="$PYENV_ROOT/bin:$PATH"
# pyenv: `pyenv init -` plus its automatic `pyenv rehash` cost ~0.7 s per shell.
# Cache the init script (regenerated when pyenv is upgraded) and skip the per-shell rehash.
# After installing a new Python or a pip package with a CLI, run `pyenv rehash` once.
if command -v pyenv >/dev/null; then
  _pyenv_init_cache="${XDG_CACHE_HOME:-$HOME/.cache}/pyenv-init.zsh"
  if [[ ! -s "$_pyenv_init_cache" || "$_pyenv_init_cache" -ot "${commands[pyenv]:A}" ]]; then
    mkdir -p "${_pyenv_init_cache:h}" && pyenv init - --no-rehash zsh >| "$_pyenv_init_cache"
  fi
  source "$_pyenv_init_cache"
  unset _pyenv_init_cache
fi

# Added by Antigravity
export PATH="$HOME/.antigravity/antigravity/bin:$PATH"
export CLAUDE_PLUGIN_ROOT="$HOME/.claude"

export PATH="$HOME/.claude/bin:$PATH"

# opencode
export PATH=$HOME/.opencode/bin:$PATH

# Added by cua-driver-rs installer — see https://github.com/trycua/cua
export PATH="$HOME/.local/bin:$PATH"
export PATH="$HOME/bin:$HOME/.local/bin:$PATH"

# >>> grok installer >>>
export PATH="$HOME/.grok/bin:$PATH"
fpath=(~/.grok/completions/zsh $fpath)
# oh-my-zsh already ran compinit, and a second one with another fpath rebuilds the completion dump.
autoload -Uz _grok && compdef _grok grok
# <<< grok installer <<<

# Shred and delete files
alias shred='gshred -u -z -n 3 -v'

# Inside a Rex terminal, put the newest installed Rex CLI first on PATH, chosen by bundle build
# number. REX_BIN_DIR (the server-matched CLI) wins only when nothing newer is installed. The 1.0
# CLI talks to a 0.1 server fine, so a newer CLI is safe before the server itself relaunches.
if [[ -n "${REX_BIN_DIR:-}" ]]; then
  _rex_best="$REX_BIN_DIR"
  _rex_best_build="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "${REX_BIN_DIR:h}/Info.plist" 2>/dev/null)"
  [[ "$_rex_best_build" == <-> ]] || _rex_best_build=0
  for _rex_contents in "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions"/*/Rex\ Server.app/Contents(N/); do
    _rex_build="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$_rex_contents/Info.plist" 2>/dev/null)"
    [[ "$_rex_build" == <-> ]] || continue
    if (( _rex_build > _rex_best_build )) && [[ -x "$_rex_contents/MacOS/rex" ]]; then
      _rex_best="$_rex_contents/MacOS"
      _rex_best_build="$_rex_build"
    fi
  done
  export PATH="${_rex_best}:${PATH}"
  unset _rex_best _rex_best_build _rex_contents _rex_build
fi
