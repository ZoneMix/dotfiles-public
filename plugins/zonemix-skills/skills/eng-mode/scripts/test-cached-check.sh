#!/usr/bin/env bash
# test-cached-check.sh: contract test for cached-check.sh. The check appends a line to a file each
# time it runs, so a case can tell a run from a kept pass. Scratch setup and case helpers come from
# lib/test-cases.sh, which points XDG_STATE_HOME, and so the cache, into the scratch folder.
# Usage: test-cached-check.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # bash -c expands its own words
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
C="$SCRIPTS/cached-check.sh"
mkdir -p "$T/src/deep" "$T/bin"
printf 'one\n' > "$T/src/a.txt"
printf 'two\n' > "$T/src/deep/b.txt"
printf '%s\n' '#!/bin/sh' "echo run >> '$T/runs'" "[ ! -x '$T/during' ] || '$T/during'" "exit \$(cat '$T/status')" > "$T/bin/check"
printf '%s\n' '#!/bin/sh' "cat '$T/version'" > "$T/bin/tool"
chmod +x "$T/bin/check" "$T/bin/tool"
export PATH="$T/bin:$PATH"
printf '0\n' > "$T/status"
printf 'tool 1.0\n' > "$T/version"

# ran <yes|no> <name> CMD...: CMD passes, and the check behind it ran or did not.
ran() {
  local want="$1" name="$2" got=no
  shift 2
  : > "$T/runs"
  if ! "$@" > "$T/out" 2>&1; then
    bad_case "$name" "it failed: $(cat "$T/out")"
    return 0
  fi
  [[ ! -s "$T/runs" ]] || got=yes
  if [[ "$got" == "$want" ]]; then ok_case "$name"; else bad_case "$name" "wanted ran=$want, got $got: $(cat "$T/out")"; fi
}
# shellcheck disable=SC2119,SC2120 # ran passes it arguments
cc() { "$C" --input "$T/src" --tool tool -- check "$@"; }

ran yes "the first run is real" cc
ran no "an unchanged check is not run again" cc
has "and it says when it passed" "not run again: it passed at 20"
printf 'ONE\n' > "$T/src/a.txt"
ran yes "changed bytes in an input run it" cc
printf 'one\n' > "$T/src/a.txt"
ran no "the old bytes find the old pass" cc
printf 'new\n' > "$T/src/deep/c.txt"
ran yes "a new file in an input folder runs it" cc
rm "$T/src/deep/c.txt"
mv "$T/src/deep/b.txt" "$T/src/deep/B2.txt"
ran yes "a renamed input runs it" cc
mv "$T/src/deep/B2.txt" "$T/src/deep/b.txt"
chmod u+x "$T/src/a.txt"
ran yes "a changed execute bit runs it" cc
chmod u-x "$T/src/a.txt"
ran no "and back again finds the old pass" cc
ran yes "another argument runs it" cc --fast
printf 'tool 2.0\n' > "$T/version"
ran yes "another tool version runs it" cc
printf 'tool 1.0\n' > "$T/version"
printf '# changed\n' >> "$T/bin/check"
ran yes "an edited check program runs it" cc
ran no "and its pass is kept" cc
mkdir -p "$T/other"
ran yes "another folder runs it" bash -c 'cd "$1" && shift && "$@"' _ "$T/other" "$C" --input "$T/src" --tool tool -- check

printf '3\n' > "$T/status"
printf 'red\n' > "$T/src/a.txt"
expect_code 3 "a failure keeps its status" "" cc
: > "$T/runs"
expect_code 3 "a failure is never kept" "" cc
truth "the failed check ran the second time too" test -s "$T/runs"
printf '0\n' > "$T/status"

ran yes "a missing input runs it" "$C" --input "$T/none" -- check
ran yes "and keeps nothing" "$C" --input "$T/none" -- check
has "and it says why" "the input $T/none is missing, empty or can't be read"
mkdir "$T/empty"
"$C" --input "$T/empty" -- check > /dev/null 2>&1
ran yes "an empty folder is no input, so nothing is kept" "$C" --input "$T/empty" -- check
printf 'secret\n' > "$T/src/locked.txt"
chmod 000 "$T/src/locked.txt"
# shellcheck disable=SC2119 # no argument is meant
cc > /dev/null 2>&1
ran yes "an unreadable file runs it every time" cc
rm -f "$T/src/locked.txt"
ln -s "$T/other" "$T/src/link"
# shellcheck disable=SC2119 # no argument is meant
cc > /dev/null 2>&1
ran yes "a link to a folder can't be read in full, so it runs every time" cc
rm "$T/src/link"
"$C" --input "$T/src" --tool no-such-tool -- check > /dev/null 2>&1
ran yes "a tool with no version runs it every time" "$C" --input "$T/src" --tool no-such-tool -- check
"$C" --input "$T/src" --tool 'cat /dev/null' -- check > /dev/null 2>&1
ran yes "a tool that prints nothing runs it every time" "$C" --input "$T/src" --tool 'cat /dev/null' -- check
"$C" --input "$T/src" --tool "cat $T/version" -- check > /dev/null 2>&1
ran no "a tool given as a command is read" "$C" --input "$T/src" --tool "cat $T/version" -- check

printf '%s\n' '#!/bin/sh' "echo x >> '$T/src/a.txt'" > "$T/during"
chmod +x "$T/during"
expect ok "a pass whose input changed while it ran is not kept" "an input changed while it ran" cc
rm "$T/during"
ran yes "so the next run is real" cc

ran no "outside a gate the pass is used" cc
ran yes "inside a gate the check always runs" env EM_GATE_TIP=abc "$C" --input "$T/src" --tool tool -- check
printf 'gate\n' > "$T/src/a.txt"
ran yes "a new input inside a gate runs" env EM_GATE_TIP=abc "$C" --input "$T/src" --tool tool -- check
ran yes "and a gate's pass is not kept for later" cc

ran yes "--cache names another folder" "$C" --input "$T/src" --cache "$T/cache" -- check
pass_count() { find "$1" -type f | wc -l | tr -d " "; }
same "and the pass is kept there" "1" pass_count "$T/cache"
OLD="$(find "$T/cache" -type f)"
cp "$OLD" "$T/previous"
touch -t 2001010000 "$OLD"
printf 'next\n' > "$T/src/a.txt"
"$C" --input "$T/src" --cache "$T/cache" -- check > /dev/null 2>&1
same "the 1 old pass is deleted when another is kept" "1" pass_count "$T/cache"
truth "the expired record is gone" test ! -e "$OLD"
ENTRY="$(find "$T/cache" -type f)"
cp "$ENTRY" "$T/record"
cp "$T/previous" "$ENTRY"
ran yes "a pass for a different key cannot skip the check" "$C" --input "$T/src" --cache "$T/cache" -- check
touch -t 2001010000 "$ENTRY"
ran yes "a misplaced expired pass still runs the check" "$C" --input "$T/src" --cache "$T/cache" -- check
truth "cleanup preserves a misplaced record" cmp -s "$T/previous" "$ENTRY"
printf '%020d\n' 1 > "$ENTRY"
ran yes "a foreign file at the exact key cannot stand in for a pass" "$C" --input "$T/src" --cache "$T/cache" -- check
same "a successful run leaves that file intact" "00000000000000000001" cat "$ENTRY"
rm "$ENTRY"
ln -s "$T/record" "$ENTRY"
ran yes "a symlink to a real pass cannot skip the check" "$C" --input "$T/src" --cache "$T/cache" -- check
truth "the symlink was not replaced" test -L "$ENTRY"
rm "$ENTRY"
cp "$T/record" "$ENTRY"
mkdir "$T/linked"
ln -s "${ENTRY%/*}" "$T/linked/cached-check-v2"
ran yes "a linked cache directory cannot supply a pass" "$C" --input "$T/src" --cache "$T/linked" -- check
touch -t 2001010000 "$ENTRY"
ran yes "a linked cache directory cannot receive a pass" "$C" --input "$T/src" --cache "$T/linked" -- check --other
truth "cleanup never follows the linked directory" test -f "$ENTRY"
same "the linked directory has no new record" "1" pass_count "$T/cache"

MINE="$T/mine"
HEX="$(printf '%064d' 7)"
OTHER="$(printf '%064d' 8)"
mkdir -p "$MINE/notes"
printf 'thesis\n' > "$MINE/notes/thesis.txt"
printf 'keep\n' > "$MINE/old.cfg"
printf '%020d\n' 1 > "$MINE/$HEX"
printf '2020-01-01T00:00:00Z\n' > "$MINE/$OTHER"
printf '2020-01-01T00:00:00Z\n' > "$MINE/notes/$HEX"
touch -t 2001010000 "$MINE/notes/thesis.txt" "$MINE/old.cfg" "$MINE/$HEX" "$MINE/$OTHER" "$MINE/notes/$HEX"
"$C" --input "$T/src" --cache "$MINE" -- check > /dev/null 2>&1
same "cleanup preserves unrelated 21-byte files with hex names" "00000000000000000001" cat "$MINE/$HEX"
same "cleanup leaves unmarked timestamps alone" "2020-01-01T00:00:00Z" cat "$MINE/$OTHER"
same "cleanup leaves other names and nested files alone" "3" \
  bash -c 'ls "$1/notes/thesis.txt" "$1/old.cfg" "$1/notes/$2" | wc -l | tr -d " "' _ "$MINE" "$HEX"
ran no "a young pass there is used" "$C" --input "$T/src" --cache "$MINE" -- check
find "$MINE" -type f -exec touch -t 2001010000 {} +
ran yes "a pass older than 30 days is not used" "$C" --input "$T/src" --cache "$MINE" -- check
ran no "and the run that replaced it is" "$C" --input "$T/src" --cache "$MINE" -- check
expect refused "no --input is refused" "no --input was given" "$C" -- check
expect refused "no command is refused" "usage: cached-check.sh" "$C" --input "$T/src" --

finish 55
