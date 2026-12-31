#!/usr/bin/env bash
# Tests for git-plumbing-guard. Each line of cases.jsonl is a Bash command and whether the hook must
# deny or allow it. A deny must name the worktree path in its reason.
# Usage: system/tests/git-plumbing-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/git-plumbing-guard"
PASS=0
FAILS=0

while IFS= read -r line; do
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  names=$(jq -r '.names // ""' <<< "$line")
  out=$(jq -c '{tool_name: "Bash", cwd: "/tmp", tool_input: {command: .command}}' <<< "$line" | "$GUARD" 2>/dev/null || true)
  got=$(jq -r '.hookSpecificOutput.permissionDecision // "allow"' <<< "${out:-{\}}" 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason // ""' <<< "${out:-{\}}" 2>/dev/null || true)
  if [ "$got" != "$expect" ]; then
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  elif [ "$got" = deny ] && [[ "$reason" != *"worktree add"* ]]; then
    printf '  [FAIL] %s: the reason names no supported path: %s\n' "$why" "$reason"
    FAILS=$((FAILS + 1))
  elif [ "$got" = deny ] && [[ "$reason" != *"$names"* ]]; then
    printf '  [FAIL] %s: the reason does not name %s: %s\n' "$why" "$names" "$reason"
    FAILS=$((FAILS + 1))
  else
    PASS=$((PASS + 1))
  fi
done < "$HERE/cases.jsonl"

printf 'git-plumbing-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
