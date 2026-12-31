#!/usr/bin/env bash
# Tests for scripts/install-system.sh against a throwaway home and source tree.
# Usage: system/tests/install-system/run.sh
# shellcheck disable=SC2016 # check() evals each quoted test, so its variables expand then
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL="$(cd "$HERE/../../../scripts" && pwd)/install-system.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home" DOTFILES="$WORK/src" XDG_STATE_HOME="$WORK/state"
SRC="$DOTFILES/system/local-bin"
BIN="$HOME/.local/bin"
mkdir -p "$SRC" "$HOME"
pass=0
fail=0
check() {
  if eval "$2"; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}
install() { set +e; bash "$INSTALL" >"$WORK/out" 2>"$WORK/err"; echo $?; set -e; }

printf '#!/bin/sh\necho alpha 1\n' > "$SRC/alpha"
printf '#!/bin/sh\necho beta 1\n' > "$SRC/beta"
check "a first install copies every script and exits 0" \
  '[ "$(install)" = 0 ] && cmp -s "$SRC/alpha" "$BIN/alpha" && cmp -s "$SRC/beta" "$BIN/beta" && [ -x "$BIN/alpha" ]'
check "a second install changes nothing" '[ "$(install)" = 0 ] && grep -q "alpha already up to date" "$WORK/out"'

printf '#!/bin/sh\necho alpha 2\n' > "$SRC/alpha"
check "a changed source replaces the copy the installer wrote" '[ "$(install)" = 0 ] && cmp -s "$SRC/alpha" "$BIN/alpha"'

printf '#!/bin/sh\necho beta hand patch\n' > "$BIN/beta"
cp "$BIN/beta" "$WORK/patched"
printf '#!/bin/sh\necho beta 2\n' > "$SRC/beta"
printf '#!/bin/sh\necho alpha 3\n' > "$SRC/alpha"
check "a hand-edited copy is refused by name, kept, and fails the run" \
  '[ "$(install)" = 1 ] && grep -q "REFUSED beta" "$WORK/err" && cmp -s "$BIN/beta" "$WORK/patched"'
check "a refusal replaces no other script, since a partial install breaks scripts that import each other" \
  '! cmp -s "$SRC/alpha" "$BIN/alpha" && [ -z "$(ls "$BIN" | grep "\.install\.")" ]'
check "the refusal holds on the next run" '[ "$(install)" = 1 ] && cmp -s "$BIN/beta" "$WORK/patched"'

mv "$BIN/beta" "$WORK/beta.aside"
check "once the hand-edited copy is moved aside the install goes through" \
  '[ "$(install)" = 0 ] && cmp -s "$SRC/beta" "$BIN/beta" && cmp -s "$SRC/alpha" "$BIN/alpha"'

printf '#!/bin/sh\necho gamma unknown\n' > "$BIN/gamma"
printf '#!/bin/sh\necho gamma 1\n' > "$SRC/gamma"
check "a differing copy the installer never wrote is refused" \
  '[ "$(install)" = 1 ] && grep -q "REFUSED gamma" "$WORK/err" && grep -q "unknown" "$BIN/gamma"'

printf '#!/bin/sh\necho gamma 1\n' > "$BIN/gamma"
check "a copy that already matches the source is adopted and recorded" \
  '[ "$(install)" = 0 ] && printf "#!/bin/sh\necho gamma 2\n" > "$SRC/gamma" && [ "$(install)" = 0 ] && cmp -s "$SRC/gamma" "$BIN/gamma"'
printf "#!/bin/sh\necho delta 1\n" > "$SRC/delta"
git -C "$DOTFILES" init -q && git -C "$DOTFILES" add system/local-bin/delta
git -C "$DOTFILES" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm delta1
cp "$SRC/delta" "$BIN/delta"
printf "#!/bin/sh\necho delta 2\n" > "$SRC/delta"
check "a stale copy that some commit holds is replaced, since git keeps it" \
  '[ "$(install)" = 0 ] && cmp -s "$SRC/delta" "$BIN/delta"'


printf "#!/bin/sh\necho eps 1\n" > "$SRC/eps"
printf "#!/bin/sh\necho eps hand\n" > "$BIN/eps"
chmod 000 "$BIN/eps"
check "an unreadable copy is refused, not overwritten" '[ "$(install)" = 1 ] && grep -q "REFUSED eps" "$WORK/err"'
chmod 600 "$BIN/eps" && rm "$BIN/eps"
mkdir "$BIN/eps"
check "a folder in the way is refused" '[ "$(install)" = 1 ] && grep -q "REFUSED eps" "$WORK/err" && [ -z "$(ls "$BIN/eps")" ]'
rmdir "$BIN/eps"

touch "$BIN/alpha.install.99999"
check "a copy staged by a killed run is cleared on the next run" '[ "$(install)" = 0 ] && [ ! -e "$BIN/alpha.install.99999" ]'

check "the install leaves no temporary files behind" \
  '[ -z "$(find "$BIN" "$XDG_STATE_HOME" -name "*.install.*" -o -name "*.sha256.*")" ]'

echo "install-system: $pass passed, $fail failed"
[ "$fail" = 0 ]
