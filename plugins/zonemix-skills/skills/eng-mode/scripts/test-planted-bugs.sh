#!/usr/bin/env bash
# test-planted-bugs.sh: contract test for planted-bugs.sh against a scratch repository whose check
# adds 2 numbers with a shell script and knows 1 right answer. Scratch setup and case helpers come
# from lib/test-cases.sh.
# Usage: test-planted-bugs.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # single-quoted text here is the source of scratch scripts
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
P="$SCRIPTS/planted-bugs.sh"
REPO="$T/repo"
new_repo "$REPO"
printf '%s\n' '#!/bin/sh' 'echo $(($1 + $2))' > "$REPO/add.sh"
printf '%s\n' '#!/bin/sh' 'echo unused' > "$REPO/other.sh"
printf '%s\n' '#!/bin/sh' '[ "$(sh add.sh 2 3)" = 5 ] || { echo "add is wrong"; exit 1; }' > "$REPO/check.sh"
commit_all "$REPO" "add and its check" > /dev/null

# plant <folder> <name> <file> <new last line>: writes the diff that changes that file's last line.
plant() {
  mkdir -p "$T/$1"
  sed '$d' "$REPO/$3" > "$T/bug"
  printf '%s\n' "$4" >> "$T/bug"
  diff -u --label "a/$3" --label "b/$3" "$REPO/$3" "$T/bug" > "$T/$1/$2" || true
  printf 'add is wrong\n' > "$T/$1/$2.expect"
}
run() { "$P" "$REPO" "$T/$1" -- sh check.sh; }
scratches() { find "$TMPDIR" -maxdepth 1 -name 'planted-bugs.*' | wc -l | tr -d ' '; }

plant caught minus.patch add.sh 'echo $(($1 - $2))'
plant caught times.diff add.sh 'echo $(($1 * $2))'
expect ok "bugs the check catches are killed" "2 of 2 planted bugs killed" run caught
same "nothing is left behind after a pass" "0" scratches
same "the repository is untouched" "" git -C "$REPO" status --porcelain
same "and keeps 1 worktree" "1" worktrees "$REPO"

plant mixed minus.patch add.sh 'echo $(($1 - $2))'
plant mixed unseen.patch other.sh 'echo broken'
expect refused "a bug the check misses fails the gate, by name" "FAILED unseen.patch: survived" run mixed
has "the count says how many died" "1 of 2 planted bugs killed"
has "the caught bug is still reported" "Killed minus.patch"

mkdir "$T/none"
printf 'notes\n' > "$T/none/README.md"
expect refused "a folder with no patch proves nothing and fails" "holds no .patch or .diff file" run none
expect refused "a missing folder is refused" "is not a folder" run absent

mkdir "$T/stale"
printf '%s\n' '--- a/add.sh' '+++ b/add.sh' '@@ -1,2 +1,2 @@' ' #!/bin/sh' '-echo gone' '+echo $(($1 - $2))' > "$T/stale/old.patch"
expect refused "a patch that no longer applies fails the gate" "FAILED old.patch: no longer applies" run stale

mkdir "$T/mode"
printf '%s\n' 'diff --git a/add.sh b/add.sh' '--- a/add.sh' '+++ b/add.sh' '@@ -1,2 +1,2 @@' ' #!/bin/sh' \
  '-echo $(($1 + $2))' '+echo $(($1 + $2))' > "$T/mode/same.patch"
expect refused "a patch that changes nothing fails the gate" "FAILED same.patch" run mode

expect refused "a command that can't start on the clean copy is refused" "does not pass on the clean copy" \
  "$P" "$REPO" "$T/caught" -- ./no-such-check
plant missing gone.patch check.sh 'exec /no/such/tool'
expect refused "a check that can't start with the bug in it is no kill" "FAILED gone.patch: gave no answer" run missing
plant killed die.patch check.sh 'kill -KILL $$'
expect refused "a check killed by a signal is no kill" "FAILED die.patch: gave no answer (killed" run killed
expect refused "a check that gets no heavy slot is refused" "unrun" env EM_SLOTS=0 "$P" "$REPO" "$T/caught" -- sh check.sh
plant hang loop.patch add.sh 'exec sleep 60'
expect refused "a timeout does not prove the check detected the bug" "FAILED loop.patch: gave no answer" \
  "$P" --max 2 "$REPO" "$T/hang" -- sh check.sh
plant broken unrelated.patch check.sh 'echo "no space left"; exit 1'
expect refused "unrelated failures do not count" "FAILED unrelated.patch: expected failure not found" run broken
plant unknown wrong.patch add.sh 'echo 6'
rm "$T/unknown/wrong.patch.expect"
expect refused "a missing diagnostic cannot prove detection" "put 1 failure diagnostic" run unknown

# A check that leaves git config and a hook behind in its copy, and is red when it finds any.
SEES="$T/sees"
printf '%s\n' '#!/bin/sh' '[ -z "$(git config core.autocrlf)$(git tag)" ] || { echo "found what another check left"; exit 1; }' \
  'git config core.autocrlf true && git tag left && sh check.sh' > "$SEES"
chmod +x "$SEES"
expect refused "git config and refs a check writes reach no later copy" "FAILED unseen.patch: survived" "$P" "$REPO" "$T/mixed" -- "$SEES"
has "so the bug the check does catch is still killed by the check" "Killed minus.patch"
same "and the repository's own config and tags are untouched" "" bash -c 'git -C "$1" config core.autocrlf; git -C "$1" tag' _ "$REPO"

printf '%s\n' 'echo "add is wrong"' 'exit 1' >> "$REPO/check.sh"
expect ok "uncommitted work is not in the copy" "2 of 2 planted bugs killed" run caught
BEFORE="$(git -C "$REPO" rev-parse HEAD)"
commit_all "$REPO" "break the check" > /dev/null
expect refused "a red clean copy fails before any bug is planted" "does not pass on the clean copy" run caught
lacks "and reports no kill" "Killed"
expect ok "--commit checks the commit it names" "2 of 2 planted bugs killed" "$P" --commit "$BEFORE" "$REPO" "$T/caught" -- sh check.sh
git -C "$REPO" worktree add -q --detach "$T/linked" "$BEFORE"
expect ok "it runs from a linked worktree" "2 of 2 planted bugs killed" "$P" "$T/linked" "$T/caught" -- sh check.sh
expect refused "a missing check command is refused" "usage: planted-bugs.sh" "$P" "$REPO" "$T/caught" --
expect refused "a limit of 0 is refused" "--max must be a whole number" "$P" --max 0 "$REPO" "$T/caught" -- sh check.sh

finish 28
