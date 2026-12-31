#!/usr/bin/env bash
# Tests for shell/.zshenv: a login shell gets the PATH folders and locale /etc/zprofile would give it, and
# any other shell keeps the PATH it was handed. Usage: system/tests/zshenv/run.sh
# shellcheck disable=SC2016,SC2034 # check() evals each quoted test, so its variables expand then
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_DIR="$(cd "$HERE/../../../shell" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$SHELL_DIR/.zshenv" "$WORK/.zshenv"
pass=0
fail=0
check() {
  if eval "$2"; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}
# in_shell FLAG PATH COMMAND: runs COMMAND in a zsh whose home holds only this .zshenv.
in_shell() { env -i HOME="$WORK" PATH="$2" /bin/zsh "$1" "$3"; }

login="$(in_shell -lc /opt/given/bin 'print -r -- $PATH')"
missing=""
while IFS= read -r dir; do
  [[ -z "$dir" || ":$login:" == *":${dir/#\~/$WORK}:"* ]] || missing="$missing $dir"
done < <(awk 1 /etc/paths /etc/paths.d/* 2>/dev/null)
check "a login shell has every folder in /etc/paths and /etc/paths.d (missing:$missing)" '[ -z "$missing" ]'
check "a login shell keeps the PATH it was handed" '[[ ":$login:" == *":/opt/given/bin:"* ]]'
check "the home .local/bin stays ahead of the system folders" '[[ "$login" == "$WORK/.local/bin:"* ]]'
check "a login shell with no locale gets a UTF-8 one" '[ "$(in_shell -lc /usr/bin:/bin "print -r -- \$LANG")" = C.UTF-8 ]'
check "a script's zsh keeps the PATH it was handed" '[ "$(in_shell -c /opt/given/bin "print -r -- \$PATH")" = "$WORK/.local/bin:/opt/given/bin" ]'

echo "zshenv: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
