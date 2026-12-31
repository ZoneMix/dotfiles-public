# Skip /etc/zprofile and /etc/zshrc: they run `path_helper` and `locale` on every shell (~75-200 ms each
# where each exec is slow). Their useful parts are replicated below and in zshrc.sh.
setopt NO_GLOBAL_RCS

# What /etc/zprofile gives a login shell, without its execs: the system PATH folders and a UTF-8 locale.
if [[ -o login ]]; then
  () {
    local file dir
    local -aU dirs
    for file in /etc/paths /etc/paths.d/*(N); do
      while IFS= read -r dir || [[ -n "$dir" ]]; do
        [[ -n "$dir" ]] && dirs+=("${dir/#\~/$HOME}")
      done < "$file"
    done
    dirs+=($path)
    path=($dirs)
  }
  export LANG="${LANG:-C.UTF-8}"
fi

[[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"

[[ -d "$HOME/.foundry/bin" ]] && export PATH="$HOME/.foundry/bin:$PATH"

export PATH="$HOME/.local/bin:$PATH"

# Source local secrets (gitignored)
[[ -f "$HOME/.zshenv.local" ]] && . "$HOME/.zshenv.local"

# Node uses the macOS trust store (honors deny trust)
export NODE_USE_SYSTEM_CA=1
