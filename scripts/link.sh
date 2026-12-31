#!/usr/bin/env bash

if [[ -z "${DOTFILES:-}" ]]; then
  DOTFILES="$(cd "$(dirname "$0")/.." && pwd)"
  export DOTFILES
fi

# Ensure Homebrew is in PATH (needed when run standalone outside install.sh)
if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

PACKAGES=(shell zsh git tmux kitty wm nvim cmux ghostty agents claude pi rex)
# Packages whose live file often holds settings only this machine has. A live file that differs from
# the repo's is kept and named, never replaced.
KEEP_LIVE_PACKAGES="rex"
BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
HOME_REAL="$(cd "$HOME" && pwd -P)"
STOW_FAILURES=0
BACKED_UP=0

backup_target() {
  local expected="$HOME_REAL"
  [[ "$(dirname "$2")" == "." ]] || expected="$HOME_REAL/$(dirname "$2")"
  if [[ "$(cd "$(dirname "$1")" && pwd -P)" != "$expected" ]]; then
    echo "    WARNING: $1 is reached through a folded directory link, so moving it would move a file that lives elsewhere; remove that link by hand and rerun"
    STOW_FAILURES=$((STOW_FAILURES + 1))
    return 0
  fi
  echo "    Backing up $1"
  mkdir -p "$(dirname "$BACKUP_DIR/$2")"
  mv "$1" "$BACKUP_DIR/$2"
  BACKED_UP=1
}

# Files git ignores inside a package (a private config, an editor backup) are local to this
# checkout. They are never linked and never back up the live file at their target.
# Prints one path per line, relative to the package; prints nothing outside a git checkout.
ignored_in() {
  git -C "$DOTFILES" ls-files --others --ignored --exclude-standard -- "$1" 2>/dev/null |
    sed "s|^$1/||" || true
}

# Quotes a path for stow's --ignore, which matches a Perl regex against the end of each path in
# the package; the (?:^|/) prefix keeps it from matching a longer name that ends the same way.
ignore_arg() {
  printf -- '--ignore=(?:^|/)%s' "$(printf '%s' "$1" | sed 's/[][\\.*^$+?(){}|]/\\&/g')"
}

# True when the live file at $2 must stay: package $1 keeps live files, and it differs from the repo's $3.
keeps_live() {
  case " $KEEP_LIVE_PACKAGES " in *" $1 "*) ! cmp -s "$2" "$3" ;; *) return 1 ;; esac
}

for pkg in "${PACKAGES[@]}"; do
  if [[ ! -d "$DOTFILES/$pkg" ]]; then
    echo "  Skipping $pkg (not found)"
    continue
  fi

  echo "  Stowing $pkg..."

  # Clear what would conflict with stow: files are backed up, and so are absolute links,
  # which stow never makes. A target that already resolves to this package's file is left
  # alone, since moving it through a folded directory link would move the repo's own file;
  # if it is a hand-made absolute link, it is removed so stow can relink it. Process
  # substitution keeps the loop out of a subshell.
  ignored="$(ignored_in "$pkg")"
  ignore_args=()
  while IFS= read -r rel; do
    [[ -n "$rel" ]] && ignore_args+=("$(ignore_arg "$rel")")
  done <<< "$ignored"
  while IFS= read -r file; do
    rel="${file#./}"
    target="$HOME/$rel"
    case $'\n'"$ignored"$'\n' in *$'\n'"$rel"$'\n'*) continue ;; esac
    if [[ "$target" -ef "$DOTFILES/$pkg/$rel" ]]; then
      if [[ -L "$target" && "$(readlink "$target")" == /* ]]; then rm "$target"; fi
    elif [[ -L "$target" && "$(readlink "$target")" == /* ]]; then
      backup_target "$target" "$rel"
    elif [[ -e "$target" && ! -L "$target" ]] && keeps_live "$pkg" "$target" "$DOTFILES/$pkg/$rel"; then
      ignore_args+=("$(ignore_arg "$rel")")
      echo "    KEPT $target: it differs from $pkg/$rel. Move what only this machine needs into a local file, move it aside, then rerun"
    elif [[ -e "$target" && ! -L "$target" ]]; then
      backup_target "$target" "$rel"
    fi
  done < <(cd "$DOTFILES/$pkg" && find . -type f)

  # Stow the package. Continue on failure so remaining packages still get stowed.
  if ! stow --no-folding --dir="$DOTFILES" --target="$HOME" \
      ${ignore_args[@]+"${ignore_args[@]}"} --restow "$pkg" 2>&1; then
    echo "  WARNING: stow failed for $pkg"
    STOW_FAILURES=$((STOW_FAILURES + 1))
  fi
done

# Each harness reads its own AGENTS.md. Point the missing ones at ~/.agents/AGENTS.md,
# which the agents package stows, and give Claude Code its one-line import. Existing
# files are left alone.
for dest in "$HOME/.claude/AGENTS.md" "$HOME/.codex/AGENTS.md" "$HOME/.pi/agent/AGENTS.md"; do
  if [[ ! -e "$dest" && ! -L "$dest" ]]; then
    mkdir -p "$(dirname "$dest")"
    ln -s "$HOME/.agents/AGENTS.md" "$dest"
    echo "  Linked $dest to ~/.agents/AGENTS.md"
  fi
done
if [[ ! -e "$HOME/.claude/CLAUDE.md" ]]; then
  printf '@AGENTS.md\n' > "$HOME/.claude/CLAUDE.md"
  echo "  Wrote ~/.claude/CLAUDE.md"
fi

chmod +x "$HOME/.config/yabai/yabairc" 2>/dev/null || true
chmod +x "$HOME/.config/skhd/skhdrc" 2>/dev/null || true
chmod +x "$HOME/.config/spacebar/spacebarrc" 2>/dev/null || true

if [[ "$BACKED_UP" -eq 1 ]]; then
  echo "  Conflicting files backed up to $BACKUP_DIR"
fi

if [[ "$STOW_FAILURES" -gt 0 ]]; then
  echo "  WARNING: $STOW_FAILURES package(s) failed to stow — run verify.sh for details"
else
  echo "  Symlinks created."
fi
