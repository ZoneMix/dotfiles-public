#!/usr/bin/env bash
# Tests for push-guard: each line of cases.jsonl is a Bash command, the repo it runs in, and whether the
# hook must deny it, allow it, or allow it and log it to the warn log ("warn"). Most cases read
# approvals.fixture; an "approvals" key replaces it ("missing" for none). Shell aliases and functions come
# from shell-defs.snapshot, git aliases from a test gitconfig, gh aliases from a fake gh first on PATH that
# answers only gh alias list. gh-alias.sh checks the guard against the real gh's alias list.
# Usage: system/tests/push-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
GUARD="$ROOT/system/local-bin/push-guard"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

printf '%s\n' '[alias]' '  p = push' '  pf = push --force' '  shp = !git push' '  st = status' > "$WORK/gitconfig"
mkdir -p "$WORK/bin"
# shellcheck disable=SC2016 # the fake gh's own text, which its shell expands when it runs
printf '%s\n' '#!/bin/sh' '[ "$*" = "alias list" ] && { echo "pm: pr merge"; exit 0; }' \
  'echo "push-guard test: the fake gh was called with $*, which no case expects" >&2' 'exit 99' > "$WORK/bin/gh"
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1 XDG_CACHE_HOME="$WORK/cache"
export PUSH_GUARD_SHELL_DEFS="$HERE/shell-defs.snapshot" PUSH_GUARD_LOG="$WORK/warn.log" PUSH_GUARD_ENFORCED="$WORK/enforced"
touch "$PUSH_GUARD_LOG"

repo() {
  local name="$1" branch="$2" url="$3"
  git init -q -b "$branch" "$WORK/$name"
  git -C "$WORK/$name" remote add origin "$url"
}
repo team feature-x https://git.example.test/team/widget.git
repo team-main main https://git.example.test/team/widget.git
repo relay feat-a https://ghe.example.test/team/relay.git
repo solo-ghe main https://ghe.example.test/example-org/dotfiles.git
repo solo-gh main git@github.com:example-org/notes.git
repo unlisted feature https://github.com/someone/thing.git
mkdir "$WORK/plain"
printf '%s\n' 'mutation { mergePullRequest(input: {pullRequestId: "x"}) { clientMutationId } }' > "$WORK/team/merge.graphql"
printf '%s\n' 'query { viewer { login } }' > "$WORK/team/viewer.graphql"
printf '%s\n' 'mutation { createCommitOnBranch(input: {}) { commit { oid } } }' > "$WORK/team/push.graphql"

PASS=0
FAILS=0
check() {
  if [ "$2" = "$3" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$1" "$2" "$3"
    FAILS=$((FAILS + 1))
  fi
}

while IFS= read -r line; do
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  approvals=$(jq -r '.approvals // empty' <<< "$line")
  file="$HERE/approvals.fixture"
  case "$approvals" in
    "") ;;
    missing) file="$WORK/missing.local" ;;
    *) file="$WORK/inline.local" && printf '%s\n' "$approvals" > "$file" ;;
  esac
  before=$(wc -l < "$PUSH_GUARD_LOG")
  rm -f "$PUSH_GUARD_ENFORCED"
  got=$(jq -c --arg w "$WORK" '{tool_name: "Bash", cwd: ($w + "/" + .cwd), session_id: "test-session",
      tool_input: {command: (.command | gsub("@WORK@"; $w))}}' <<< "$line" |
    PUSH_APPROVALS_FILE="$file" "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  [ "$got" != allow ] || [ "$(wc -l < "$PUSH_GUARD_LOG")" -eq "$before" ] || got=warn
  check "$why" "$expect" "$got"
done < "$HERE/cases.jsonl"
rm -f "$PUSH_GUARD_ENFORCED"

entry=$(jq -c --arg w "$WORK" '{tool_name: "Bash", cwd: ($w + "/solo-ghe"), session_id: "s-42",
  tool_input: {command: "gpf! origin topic"}}' <<< '{}' | PUSH_APPROVALS_FILE="$WORK/missing.local" "$GUARD"; tail -n 1 "$PUSH_GUARD_LOG")
check "the warn log names repo, verb and session" "ghe.example.test/example-org/dotfiles force-push s-42" \
  "$(jq -r '"\(.repo) \(.verb) \(.session)"' <<< "$entry")"
jq -c --arg w "$WORK" '{tool_name: "Bash", cwd: ($w + "/team"), session_id: "s-43",
  tool_input: {command: "git push https://user:tok3n@git.example.test/team/widget.git main"}}' <<< '{}' |
  PUSH_APPROVALS_FILE="$WORK/missing.local" "$GUARD" > /dev/null
check "the warn log drops credentials from a remote URL" "git push https://git.example.test/team/widget.git main" \
  "$(tail -n 1 "$PUSH_GUARD_LOG" | jq -r .command)"

# guard_with <approvals file> <cwd under WORK> <command>: the hook's output for one call.
guard_with() {
  jq -nc --arg w "$WORK" --arg d "$2" --arg c "$3" '{tool_name: "Bash", cwd: ($w + "/" + $d), session_id: "s-44",
    tool_input: {command: $c}}' | PUSH_APPROVALS_FILE="$1" "$GUARD"
}
before=$(wc -l < "$PUSH_GUARD_LOG")
guard_with "$WORK/missing.local" team "git push origin main; git push -f origin feature-x" > /dev/null
check "warn mode logs every would-deny in a command, not just the first" 2 "$(( $(wc -l < "$PUSH_GUARD_LOG") - before ))"
check "the relay deny names the script to run" yes \
  "$(guard_with "$HERE/approvals.fixture" relay "git push origin feat-a" | grep -q "Run /tmp/relay/push.sh" && echo yes || echo no)"
rm -f "$PUSH_GUARD_ENFORCED"
guard_with "$HERE/approvals.fixture" team "git status" > /dev/null
check "a call that only reads keeps warn mode unless the file says enforce" no "$([ -e "$PUSH_GUARD_ENFORCED" ] && echo yes || echo no)"
guard_with "$HERE/approvals.fixture" team "git push origin main" > /dev/null
check "a deny under mode enforce leaves the sticky marker" yes "$([ -e "$PUSH_GUARD_ENFORCED" ] && echo yes || echo no)"
check "after enforce was seen, a missing approvals file still denies" deny \
  "$(guard_with "$WORK/missing.local" solo-ghe "git push origin topic" | jq -r .hookSpecificOutput.permissionDecision)"
printf '%s\n' 'mode warn' > "$WORK/warn.local"
got=$(guard_with "$WORK/warn.local" solo-ghe "git push origin topic" | jq -r .hookSpecificOutput.permissionDecision)
check "an explicit mode warn line overrides the sticky marker" allow "${got:-allow}"
check "an explicit mode warn line deletes the sticky marker" no "$([ -e "$PUSH_GUARD_ENFORCED" ] && echo yes || echo no)"
rm -f "$PUSH_GUARD_ENFORCED"
check "an unreadable --input body gets its own reason, not a force-push one" yes \
  "$(guard_with "$HERE/approvals.fixture" team "gh api -X PATCH repos/team/widget/git/refs/heads/feature-x --input gone.json" |
    jq -r .hookSpecificOutput.permissionDecisionReason | grep -q "^Push check failed: gh api reads its body from gone.json" && echo yes || echo no)"
rm -f "$PUSH_GUARD_ENFORCED"

mkdir "$WORK/no-helper"
cp "$GUARD" "$ROOT/system/local-bin/push_guard.jq" "$WORK/no-helper/"
check "without safe_git.sh beside it, an allowed push is denied as unreadable" deny \
  "$(jq -nc --arg w "$WORK" '{tool_name: "Bash", cwd: ($w + "/team"), tool_input: {command: "git push origin feature-x"}}' |
    PUSH_APPROVALS_FILE="$HERE/approvals.fixture" "$WORK/no-helper/push-guard" | jq -r .hookSpecificOutput.permissionDecision)"
rm -f "$PUSH_GUARD_ENFORCED"

seed=$("$GUARD" --seed)
check "--seed turns logged pushes into an approvals line" yes \
  "$(grep -q '^git.example.test/team/widget push-main ' <<< "$seed" && echo yes || echo no)"
check "--seed leaves force-pushes out" yes "$(grep -q '^# not seeded: [0-9]* force-push' <<< "$seed" && echo yes || echo no)"

mkdir "$WORK/nojq"
for tool in cat dirname; do ln -s "$(command -v "$tool")" "$WORK/nojq/$tool"; done
rc=0
printf '%s' '{"tool_name":"Bash","tool_input":{"command":"git push"}}' | PATH="$WORK/nojq" /bin/sh "$GUARD" 2> "$WORK/nojq.err" || rc=$?
check "without jq the guard blocks with exit 2" 2 "$rc"
check "without jq the guard says how to fix it" yes "$(grep -q 'brew install jq' "$WORK/nojq.err" && echo yes || echo no)"

printf 'push-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
