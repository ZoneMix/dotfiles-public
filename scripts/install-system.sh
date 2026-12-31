#!/usr/bin/env bash
# install-system.sh: copy system/local-bin into ~/.local/bin and load the launchd jobs.
# Usage: scripts/install-system.sh
# It records the hash of each copy it installs, and replaces an installed copy only when that copy
# matches the record or a version of the script committed to this repo. Any other copy was edited
# by hand, so it is refused by name and kept, and then no script is replaced. Exits 1 when it refused any.
set -euo pipefail

DOTFILES="${DOTFILES:-$(cd "$(dirname "$0")/.." && pwd)}"
BIN="$HOME/.local/bin"
RECORD="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/install-system.sha256"

sha() { shasum -a 256 "$1" | cut -d" " -f1; }
recorded() { awk -v n="$1" "\$2 == n { print \$1 }" "$RECORD" 2>/dev/null || true; }

# True when the copy at $2 is a version of system/local-bin/$1 that some commit holds, so replacing it loses nothing.
committed() {
  local blob
  blob="$(git hash-object "$2" 2>/dev/null)" || return 1
  git -C "$DOTFILES" log --all --format= --raw --no-abbrev -- "system/local-bin/$1" 2>/dev/null |
    awk "{ print \$4 }" | grep -qx "$blob"
}

# True when the installed copy at $2 may be replaced: it matches the record or a committed version.
replaceable() {
  local rec
  [[ -e "$2" ]] || return 0
  [[ -f "$2" && -r "$2" && ! -L "$2" ]] || return 1
  rec="$(recorded "$1")"
  [[ -n "$rec" && "$(sha "$2")" == "$rec" ]] || committed "$1" "$2"
}

remember() {
  local next
  next="$(mktemp "$RECORD.XXXXXX")"
  { awk -v n="$1" "\$2 != n" "$RECORD" 2>/dev/null || true; printf "%s  %s\n" "$(sha "$2")" "$1"; } > "$next"
  mv -f "$next" "$RECORD"
}

echo "  Installing system scripts..."

mkdir -p "$BIN" "$(dirname "$RECORD")"
for staged_copy in "$BIN"/*.install.[0-9]*; do
  [[ -e "$staged_copy" ]] && ! kill -0 "${staged_copy##*.}" 2>/dev/null && rm -f "$staged_copy"
done
trap 'rm -f "$RECORD".?????? "$BIN"/*.install.$$' EXIT
refused=()
staged=()
for script in "$DOTFILES/system/local-bin"/*; do
  [[ -f "$script" ]] || continue
  name="$(basename "$script")"
  dest="$BIN/$name"
  if [[ -f "$dest" ]] && cmp -s "$script" "$dest"; then
    echo "    $name already up to date."
    remember "$name" "$dest"
  elif replaceable "$name" "$dest"; then
    cp "$script" "$dest.install.$$"
    chmod +x "$dest.install.$$"
    staged+=("$name")
  else
    echo "    REFUSED $name: $dest matches neither the last install nor any committed version, so it was edited by hand." >&2
    echo "      Diff it against system/local-bin/$name, port only what is newer, move $dest aside, then rerun." >&2
    refused+=("$name")
  fi
done
if [[ ${#refused[@]} -gt 0 ]]; then
  echo "  No system script was replaced, since the scripts import each other and a partial install breaks them." >&2
else
  for name in ${staged[@]+"${staged[@]}"}; do mv -f "$BIN/$name.install.$$" "$BIN/$name"; done
  for name in ${staged[@]+"${staged[@]}"}; do
    remember "$name" "$BIN/$name"
    echo "    Updated $name"
  done
fi

# Wires every guard and writing hook in system/claude-hooks.json into Claude Code's settings, only now
# that the scripts the hooks call are in ~/.local/bin.
if [[ -f "$HOME/.claude/settings.json" ]]; then
  bash "$DOTFILES/scripts/configure-claude-hooks.sh" || echo "  [WARN] Claude hooks not wired; rerun scripts/configure-claude-hooks.sh"
fi
# Codex runs a new hook only after the user approves it once, when Codex starts and says hooks need review.
if [[ -f "$HOME/.codex/hooks.json" ]]; then
  CLAUDE_SETTINGS="$HOME/.codex/hooks.json" HOOKS_FRAGMENT="$DOTFILES/system/codex-hooks.json" \
    bash "$DOTFILES/scripts/configure-claude-hooks.sh" || echo "  [WARN] Codex hooks not wired; rerun install-system.sh"
fi

mkdir -p "$HOME/Library/LaunchAgents"
for plist in "$DOTFILES/system/launchd"/*.plist; do
  [[ -f "$plist" ]] || continue
  name="$(basename "$plist")"
  dest="$HOME/Library/LaunchAgents/$name"
  transformed="$(sed "s|__HOME__|${HOME}|g" "$plist")"
  if [[ -f "$dest" ]] && echo "$transformed" | cmp -s "$dest" - 2>/dev/null; then
    echo "    $name already up to date."
  else
    echo "$transformed" > "$dest"
    launchctl bootout "gui/$(id -u)/$name" 2>/dev/null || true
    launchctl load "$dest" 2>/dev/null || true
    echo "    Installed $name"
  fi
done

if [[ ${#refused[@]} -gt 0 ]]; then
  exit 1
fi
echo "  System scripts installed."
