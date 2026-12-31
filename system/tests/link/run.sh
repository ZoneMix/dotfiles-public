#!/usr/bin/env bash
# Tests for scripts/link.sh against a throwaway home: which live files it keeps, backs up and links.
# Usage: system/tests/link/run.sh
# shellcheck disable=SC2016 # check() evals each quoted test, so its variables expand then
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LINK="$(cd "$HERE/../../../scripts" && pwd)/link.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home" DOTFILES="$WORK/src"
mkdir -p "$HOME/.config/rex" "$DOTFILES/rex/.config/rex" "$DOTFILES/tmux"
pass=0
fail=0
check() {
  if eval "$2"; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}

echo "-- repo" > "$DOTFILES/rex/.config/rex/keys.lua"
echo "-- sample" > "$DOTFILES/rex/.config/rex/other.lua"
echo "-- repo" > "$DOTFILES/rex/.config/rex/init.lua"
echo "# repo" > "$DOTFILES/tmux/.tmux.conf"
echo "-- only-this-machine" > "$HOME/.config/rex/keys.lua"
echo "-- repo" > "$HOME/.config/rex/init.lua"
echo "# live" > "$HOME/.tmux.conf"
bash "$LINK" > "$WORK/out" 2>&1

check "a live rex file that differs is kept" '[ ! -L "$HOME/.config/rex/keys.lua" ] && grep -q only-this-machine "$HOME/.config/rex/keys.lua"'
check "the kept file is named" 'grep -q "KEPT $HOME/.config/rex/keys.lua" "$WORK/out"'
check "the rest of that package is still linked" '[ "$HOME/.config/rex/other.lua" -ef "$DOTFILES/rex/.config/rex/other.lua" ]'
check "a live rex config that matches is linked" '[ -L "$HOME/.config/rex/init.lua" ] && [ "$HOME/.config/rex/init.lua" -ef "$DOTFILES/rex/.config/rex/init.lua" ]'
check "another package still backs up a live file and links its own" \
  '[ "$HOME/.tmux.conf" -ef "$DOTFILES/tmux/.tmux.conf" ] && grep -rq "# live" "$HOME/.dotfiles-backup"'
check "keeping a file is not a stow failure" 'grep -q "Symlinks created" "$WORK/out"'

mv "$HOME/.config/rex/keys.lua" "$HOME/.config/rex/keys.lua.aside"
bash "$LINK" > "$WORK/out" 2>&1
check "once the live file is moved aside the repo's is linked" '[ "$HOME/.config/rex/keys.lua" -ef "$DOTFILES/rex/.config/rex/keys.lua" ]'

echo "link: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
