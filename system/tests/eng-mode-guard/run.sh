#!/usr/bin/env bash
# Tests for eng-mode-guard against throwaway clones, two of them enrolled in eng-mode. HOME and every
# ENG_MODE_* path point into a temporary folder, so no real file under the owner's home is read or written.
# Usage: system/tests/eng-mode-guard/run.sh
# shellcheck disable=SC2016,SC2034 # check() evals each quoted test, so its variables expand then
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/eng-mode-guard"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'chmod -R u+rwx "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT
export HOME="$WORK/home" GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
export ENG_MODE_GUARD_LOG="$WORK/warn.log" ENG_MODE_GUARD_MODE="$WORK/mode.local" ENG_MODE_HEAVY_LIST="$WORK/heavy.local"
mkdir -p "$HOME"
: > "$GIT_CONFIG_GLOBAL"
SCRIPTS="$HOME/.agents/skills/eng-mode/scripts"
REAL_GIT="$(command -v git)"
PY="$(python3 -c 'import sys; print(sys.executable)')"
PASS=0
FAILS=0

check() {
  if eval "$2"; then PASS=$((PASS + 1)); else printf '  [FAIL] %s\n' "$1"; FAILS=$((FAILS + 1)); fi
}

# HOOK_PATH, when set, is the PATH the guard alone runs with.
hook() {
  jq -nc --arg cwd "$1" --arg cmd "$2" \
    '{tool_name: "Bash", session_id: "s-test", cwd: $cwd, tool_input: {command: $cmd}}' |
    PATH="${HOOK_PATH:-$PATH}" "$GUARD"
}

# deny, warn (allowed with a note for the agent), allow, or crash when the guard exits non-zero.
verdict() {
  local out
  out="$(hook "$@")" || { echo crash; return; }
  if [ -z "$out" ]; then echo allow; return; fi
  jq -r '.hookSpecificOutput | if .permissionDecision == "deny" then "deny"
    elif .permissionDecision then "decided" elif .additionalContext then "warn" else "allow" end' <<< "$out"
}

reason() {
  hook "$@" | jq -r '.hookSpecificOutput | .permissionDecisionReason // .additionalContext // ""'
}

mkrepo() {
  git init -q -b "$2" "$1"
  git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
}

enrol() {
  jq -n --arg t "$2" --arg l "$WORK/ledger.jsonl" '{v: 1, target: $t, ledger: $l}' \
    > "$(git -C "$1" rev-parse --absolute-git-dir)/eng-mode.json"
}

fake_git() {
  mkdir -p "$1"
  printf '#!/bin/sh\n%s\n' "$2" > "$1/git"
  chmod +x "$1/git"
}

PLAIN="$WORK/plain" E="$WORK/enrolled" F="$WORK/other"
mkrepo "$PLAIN" main
mkrepo "$E" main
mkrepo "$F" dev
enrol "$E" main
enrol "$F" main
git -C "$E" worktree add -q "$WORK/enrolled-wt" -b side
git -C "$F" branch main
git -C "$F" worktree add -q "$WORK/other-wt" main
mkdir "$E/sub"
mkrepo "$WORK/slash" release/1.0
enrol "$WORK/slash" release/1.0
mkrepo "$WORK/detached" main
enrol "$WORK/detached" main
git -C "$WORK/detached" checkout -q --detach
for bad in array:'[1,2]' notarget:'{"v":1}' emptytarget:'{"v":1,"target":""}'; do
  mkrepo "$WORK/${bad%%:*}" main
  printf '%s\n' "${bad#*:}" > "$WORK/${bad%%:*}/.git/eng-mode.json"
done
printf 'mode enforce\n' > "$ENG_MODE_GUARD_MODE"

check "[merge] an unenrolled clone passes" '[ "$(verdict "$PLAIN" "git merge feature")" = allow ]'
check "[merge] an enrolled clone on a non-target branch passes" '[ "$(verdict "$WORK/enrolled-wt" "git merge main")" = allow ]'
check "[merge] a merge onto the target branch is flagged" '[ "$(verdict "$E" "git merge side")" = deny ]'
check "[merge] the refusal names merge-reviewed.sh by its installed path" '[[ "$(reason "$E" "git merge side")" == *"$SCRIPTS/merge-reviewed.sh"* ]]'
check "[merge] a subfolder of the checkout counts as the checkout" '[ "$(verdict "$E/sub" "git merge side")" = deny ]'
check "[merge] git merge --abort passes" '[ "$(verdict "$E" "git merge --abort")" = allow ]'
check "[merge] git merge-base is not a merge" '[ "$(verdict "$E" "git merge-base main side")" = allow ]'
check "[target] -C aims the call at an enrolled clone" '[ "$(verdict "$PLAIN" "git -C $E merge side")" = deny ]'
check "[target] -C aims the call away from an enrolled clone" '[ "$(verdict "$E" "git -C $PLAIN merge x")" = allow ]'
check "[target] the last cd aims the call" '[ "$(verdict "$PLAIN" "cd $WORK && cd enrolled && git merge side")" = deny ]'
check "[target] a cd away from the enrolled clone is followed" '[ "$(verdict "$E" "cd $PLAIN; git merge x")" = allow ]'
check "[target] a sh -c script is read one level down" '[ "$(verdict "$PLAIN" "bash -c \"git -C $E merge side\"")" = deny ]'
check "[target] a linked worktree on the target branch is flagged" '[ "$(verdict "$PLAIN" "git -C $WORK/other-wt merge dev")" = deny ]'
check "[target] a clone's own non-target checkout passes" '[ "$(verdict "$F" "git merge main")" = allow ]'
check "[target] a relative -C is read from the cwd" '[ "$(verdict "$WORK" "git -C enrolled merge side")" = deny ]'
check "[target] a target branch with a slash is matched whole" '[ "$(verdict "$WORK/slash" "git merge side")" = deny ]'
check "[target] a detached HEAD is not on the target" '[ "$(verdict "$WORK/detached" "git merge side")" = allow ]'
check "[merge] git merge --quit passes" '[ "$(verdict "$E" "git merge --quit")" = allow ]'
check "[merge] a --ff-only landing names merge-reviewed.sh --check-only first" \
  'r="$(reason "$E" "git merge --ff-only side")"; [[ "${r#*merge-reviewed.sh}" == " --check-only"* ]]'
check "[gitdir] --git-dir and --work-tree aimed at an unenrolled repo pass" \
  '[ "$(verdict "$E" "git --git-dir=$PLAIN/.git --work-tree=$PLAIN merge x")" = allow ] && [ "$(verdict "$E" "git --git-dir $PLAIN/.git merge x")" = allow ]'
check "[gitdir] a GIT_DIR or GIT_WORK_TREE prefix passes" \
  '[ "$(verdict "$E" "GIT_DIR=$PLAIN/.git git merge x")" = allow ] && [ "$(verdict "$E" "env GIT_WORK_TREE=$PLAIN git merge x")" = allow ]'
check "[gitdir] an exported GIT_DIR makes later calls unknown" '[ "$(verdict "$E" "export GIT_DIR=$PLAIN/.git; git merge x")" = allow ]'
check "[wrap] wrappers with flags do not hide the call" \
  'ok=1; for w in "nice -n 5" "time -p" "env -i FOO=x" "sudo -u bob"; do [ "$(verdict "$E" "$w git merge side")" = deny ] || ok=0; done; [ "$ok" = 1 ]'
check "[cd] a cd inside a subshell does not move later calls" \
  '[ "$(verdict "$E" "(cd $PLAIN && git merge x); git merge side")" = deny ] && [ "$(verdict "$PLAIN" "(cd $E); git merge x")" = allow ]'
check "[cd] an absolute cd or -C after cd to a variable makes the checkout known" \
  '[ "$(verdict "$PLAIN" "cd \"\$X\"; cd $E; git merge side")" = deny ] && [ "$(verdict "$PLAIN" "cd \"\$X\" && git -C $E merge side")" = deny ]'
check "[cd] a cd to a variable makes the checkout unknown" '[ "$(verdict "$E" "cd \"\$X\"; git merge side")" = allow ]'

check "[worktree] git worktree add in an enrolled clone is flagged" '[ "$(verdict "$WORK/enrolled-wt" "git worktree add $WORK/x -b y")" = deny ]'
check "[worktree] the refusal names wip-gate.sh" '[[ "$(reason "$E" "git worktree add $WORK/x -b y")" == *"$SCRIPTS/wip-gate.sh"* ]]'
check "[worktree] git worktree list passes" '[ "$(verdict "$E" "git worktree list")" = allow ]'
check "[worktree] git worktree add in an unenrolled clone passes" '[ "$(verdict "$PLAIN" "git worktree add $WORK/x -b y")" = allow ]'
check "[worktree] git worktree add --help and -h pass" '[ "$(verdict "$E" "git worktree add --help")" = allow ] && [ "$(verdict "$E" "git worktree add -h")" = allow ]'
check "[worktree] a detached HEAD in an enrolled clone is still flagged" '[ "$(verdict "$WORK/detached" "git worktree add $WORK/x")" = deny ]'

check "[scripts] merge-reviewed.sh passes with merge words in its arguments" \
  '[ "$(verdict "$E" "$SCRIPTS/merge-reviewed.sh $E side $WORK/review.md -- git merge side")" = allow ]'
check "[scripts] wip-gate.sh passes with worktree words in its arguments" \
  '[ "$(verdict "$E" "bash $SCRIPTS/wip-gate.sh launch --repo $E --brief git worktree add")" = allow ]'
check "[scripts] heavy-slot.sh passes with a merge in its command" '[ "$(verdict "$E" "$SCRIPTS/heavy-slot.sh run -- git merge side")" = allow ]'

check "[heavy] a listed command is allowed while the list file is missing" '[ "$(verdict "$E" "npm test")" = allow ]'
printf '%s\n' '# heavy commands on this machine' 'npm test  # the whole suite' '' 'scripts/e2e' > "$ENG_MODE_HEAVY_LIST"
check "[heavy] a listed command is flagged" '[ "$(verdict "$E" "npm test -- --watch=false")" = deny ]'
check "[heavy] a listed path matches when run as ./ or an absolute path" '[ "$(verdict "$E" "./scripts/e2e --quick")" = deny ] && [ "$(verdict "$E" "$E/scripts/e2e")" = deny ]'
check "[heavy] a wrapper such as timeout does not hide it" '[ "$(verdict "$E" "timeout 600 npm test")" = deny ]'
check "[heavy] the refusal names heavy-slot.sh" '[[ "$(reason "$E" "npm test")" == *"$SCRIPTS/heavy-slot.sh run --"* ]]'
check "[heavy] an unlisted command passes" '[ "$(verdict "$E" "npm run lint; npm testing")" = allow ]'
check "[heavy] a listed command in an unenrolled clone passes" '[ "$(verdict "$PLAIN" "npm test")" = allow ]'
check "[heavy] a listed command through heavy-slot.sh passes" '[ "$(verdict "$E" "$SCRIPTS/heavy-slot.sh run --weight 2 -- npm test")" = allow ]'
check "[config] a config with no usable target enrols nothing for any rule" \
  'ok=1; for b in array notarget emptytarget; do for c in "git merge x" "git worktree add $WORK/x" "npm test"; do
     [ "$(verdict "$WORK/$b" "$c")" = allow ] || ok=0; done; done; [ "$ok" = 1 ]'

rm -f "$ENG_MODE_GUARD_MODE"
check "[mode] a missing mode file warns and allows" '[ "$(verdict "$E" "git merge side")" = warn ]'
check "[mode] the warning tells the agent the script to use" '[[ "$(reason "$E" "git merge side")" == *"$SCRIPTS/merge-reviewed.sh"* ]]'
: > "$ENG_MODE_GUARD_MODE"
check "[mode] an empty mode file warns" '[ "$(verdict "$E" "git merge side")" = warn ]'
printf '%s\n' 'mode enforced' '# mode enforce' > "$ENG_MODE_GUARD_MODE"
check "[mode] only an exact mode enforce line enforces" '[ "$(verdict "$E" "git merge side")" = warn ]'
printf '  mode enforce  # on 2026-12-18\n' > "$ENG_MODE_GUARD_MODE"
check "[mode] a mode enforce line denies" '[ "$(verdict "$E" "git merge side")" = deny ]'
chmod 000 "$ENG_MODE_GUARD_MODE"
if [ ! -r "$ENG_MODE_GUARD_MODE" ]; then
  check "[mode] an unreadable mode file warns" '[ "$(verdict "$E" "git merge side")" = warn ]'
fi
chmod 600 "$ENG_MODE_GUARD_MODE"
rm -f "$ENG_MODE_GUARD_MODE" "$ENG_MODE_GUARD_LOG"
check "[mode] a call it does not flag logs nothing" '[ "$(verdict "$PLAIN" "git merge x")" = allow ] && [ ! -e "$ENG_MODE_GUARD_LOG" ]'

hook "$E" 'git merge side -m "token=SECRET123"; npm test' > /dev/null
check "[log] warn mode logs one JSON line per would-be refusal" '[ "$(jq -s length "$ENG_MODE_GUARD_LOG")" = 2 ]'
check "[log] each line holds the time in UTC, rule, checkout, session and matched words" \
  'jq -se --arg e "$E" ".[0] | (.time | test(\"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$\")) and .rule == \"merge\"
    and .checkout == \$e and .session == \"s-test\" and .words == [\"git\", \"merge\"]" "$ENG_MODE_GUARD_LOG" > /dev/null'
check "[log] the heavy line holds the listed prefix" 'jq -se ".[1].rule == \"heavy\" and .[1].words == [\"npm\", \"test\"]" "$ENG_MODE_GUARD_LOG" > /dev/null'
check "[log] no line holds the full command" '[ -s "$ENG_MODE_GUARD_LOG" ] && ! grep -q SECRET123 "$ENG_MODE_GUARD_LOG"'
check "[mode] the worktree and heavy warnings tell the agent the script to use" \
  '[ "$(verdict "$E" "git worktree add $WORK/x")" = warn ] && [[ "$(reason "$E" "git worktree add $WORK/x")" == *"$SCRIPTS/wip-gate.sh launch"* ]] &&
   [ "$(verdict "$E" "npm test")" = warn ] && [[ "$(reason "$E" "npm test")" == *"$SCRIPTS/heavy-slot.sh run --"* ]]'
rm -f "$ENG_MODE_GUARD_LOG"
many="$(printf 'git merge side; %.0s' $(seq 300))"
note="$(reason "$E" "$many")"
check "[dedupe] 300 repeats of one rule in one checkout give one log line and one note" \
  '[ "$(jq -s length "$ENG_MODE_GUARD_LOG")" = 1 ] && [ "$(grep -o "Raw git merge" <<< "$note" | wc -l | tr -d " ")" = 1 ]'

raw() {
  printf '%s' "$1" | "$GUARD"
}
check "[fault] input that is not JSON allows and exits 0" 'out="$(raw "not json")" && [ -z "$out" ]'
check "[fault] input of the wrong shape allows and exits 0" \
  'out="$(raw "[1]")" && [ -z "$out" ] && out="$(raw "{\"tool_input\": 5, \"cwd\": 3}")" && [ -z "$out" ]'
check "[fault] empty input allows and exits 0" 'out="$(raw "")" && [ -z "$out" ]'
printf 'mode enforce\n' > "$ENG_MODE_GUARD_MODE"
mkdir -p "$WORK/nogit"
ln -s "$PY" "$WORK/nogit/python3"
check "[fault] git missing allows" '[ "$(HOOK_PATH="$WORK/nogit" verdict "$E" "git merge side")" = allow ]'
fake_git "$WORK/slowbin" 'exec sleep 5'
check "[fault] a git call that hangs allows within the hook timeout" \
  'start=$(date +%s); [ "$(HOOK_PATH="$WORK/slowbin:$PATH" verdict "$E" "git merge side")" = allow ] && [ $(($(date +%s) - start)) -lt 5 ]'
check "[fault] git that hangs in three checkouts still allows within the hook timeout" \
  'start=$(date +%s); [ "$(HOOK_PATH="$WORK/slowbin:$PATH" verdict "$E" "git merge side; git -C $F merge x; git -C $WORK/slash merge y")" = allow ] &&
   [ $(($(date +%s) - start)) -lt 5 ]'
chmod 000 "$(git -C "$E" rev-parse --absolute-git-dir)/eng-mode.json"
check "[fault] an unreadable clone config allows" '[ "$(verdict "$E" "git merge side")" = allow ]'
chmod 644 "$(git -C "$E" rev-parse --absolute-git-dir)/eng-mode.json"

fake_git "$WORK/countbin" "echo \"\$*\" >> $WORK/git-calls; exec $REAL_GIT \"\$@\""
HOOK_PATH="$WORK/countbin:$PATH" hook "$E" "ls -la; echo done; make build" > /dev/null
check "[speed] a command with no git, merge, worktree or listed word runs no git" '[ ! -e "$WORK/git-calls" ]'
HOOK_PATH="$WORK/countbin:$PATH" hook "$E" "git merge side; git -C $E merge side; npm test" > /dev/null
calls="$({ wc -l < "$WORK/git-calls"; } 2>/dev/null | tr -d ' ' || echo 0)"
calls="${calls:-0}"
check "[speed] three flagged calls in one checkout cost one or two git calls" '[ "$calls" -ge 1 ] && [ "$calls" -le 2 ]'

printf 'eng-mode-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
