#!/usr/bin/env bash
# Tests for commit-guard: each line of cases.jsonl is a Bash command, the cwd it runs from, and whether the
# hook must deny or allow it. A planted deny file stands in for ~/.agents/identity-deny.local, and @WORK@
# holds message files for -F. shell-defs.snapshot stands in for the session shell's aliases.
# Usage: system/tests/commit-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/commit-guard"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
PASS=0
FAILS=0

printf '%s\n' '# planted identities' 'Denied Person' 'denied-person@example.invalid' > "$WORK/deny"
export GIT_IDENTITY_DENY_FILE="$WORK/deny" COMMIT_GUARD_SHELL_DEFS="$HERE/shell-defs.snapshot"
# The cases run with push-guard's switch on; the warn-mode checks at the end turn it off.
printf '%s\n' 'mode enforce' > "$WORK/approvals"
export PUSH_APPROVALS_FILE="$WORK/approvals" PUSH_GUARD_ENFORCED="$WORK/enforced" PUSH_GUARD_LOG="$WORK/warn.log"
touch "$PUSH_GUARD_LOG"
printf '%s\n' 'docs: point at the log' '' 'See /Users/jdoe/run/out.log.' > "$WORK/leaky.txt"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
printf '%s\n' 'docs: point at the log' '' 'See logs/out.log in the repo.' > "$WORK/clean.txt"

while IFS= read -r line; do
  line="${line//@WORK@/$WORK}"
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  got=$(jq -c '{tool_name: "Bash", cwd: (.cwd // "/tmp"), tool_input: {command: .command}}' <<< "$line" | "$GUARD" |
    jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
done < "$HERE/cases.jsonl"

# warn <command>: the decision with the switch off, and how many lines the warn log gained.
warn() {
  local before after got
  before=$(wc -l < "$PUSH_GUARD_LOG" 2>/dev/null || echo 0)
  got=$(jq -nc --arg c "$1" '{tool_name: "Bash", cwd: "/tmp", session_id: "s-9", tool_input: {command: $c}}' |
    PUSH_APPROVALS_FILE="$WORK/none" "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // "allow"')
  after=$(wc -l < "$PUSH_GUARD_LOG" 2>/dev/null || echo 0)
  printf '%s %s' "${got:-allow}" "$((after - before))"
}
expect_warn() {
  local got
  got=$(warn "$2")
  if [ "$got" = "$3" ]; then PASS=$((PASS + 1)); else
    printf '  [FAIL] %s: expected %s, got %s\n' "$1" "$3" "$got"; FAILS=$((FAILS + 1)); fi
}
rm -f "$PUSH_GUARD_ENFORCED"
expect_warn "warn mode logs git commit --no-verify and allows it" "git commit --no-verify -m 'fix: skip'" "allow 1"
expect_warn "warn mode logs git push --no-verify and allows it" "git push --no-verify origin topic" "allow 1"
expect_warn "warn mode logs the gwip alias and allows it" "gwip" "allow 1"
expect_warn "warn mode still denies a leaky message under --no-verify" "git commit -n -m 'see /Users/jdoe/out.log'" "deny 0"
check_log=$(tail -n 1 "$PUSH_GUARD_LOG" | jq -r '"\(.verb) \(.session)"')
if [ "$check_log" = "no-verify s-9" ]; then PASS=$((PASS + 1)); else
  printf '  [FAIL] the warn log names the verb and session: got %s\n' "$check_log"; FAILS=$((FAILS + 1)); fi
touch "$PUSH_GUARD_ENFORCED"
expect_warn "the sticky marker enforces with no approvals file" "git commit --no-verify -m 'fix: skip'" "deny 0"
printf '%s\n' 'mode warn' > "$WORK/none"
expect_warn "an explicit mode warn line overrides and clears the marker" "git commit --no-verify -m 'fix: skip'" "allow 1"
if [ ! -e "$PUSH_GUARD_ENFORCED" ]; then PASS=$((PASS + 1)); else
  printf '  [FAIL] mode warn deletes the marker\n'; FAILS=$((FAILS + 1)); fi

printf 'commit-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
