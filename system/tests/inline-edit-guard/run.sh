#!/usr/bin/env bash
# Tests for inline-edit-guard: each line of cases.jsonl is a Bash command, or raw hook input in "stdin",
# and whether the hook must deny or allow it. The hook must exit 0, since a non-zero exit blocks the call.
# A denial must name the editor tools to use instead. Usage: system/tests/inline-edit-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/inline-edit-guard"
PASS=0
FAILS=0

while IFS= read -r line; do
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  input=$(jq -j 'if has("stdin") then .stdin else {tool_name: "Bash", tool_input: {command: .command}} | tojson end' <<< "$line")
  out=$(printf '%s' "$input" | "$GUARD" 2> /dev/null) && rc=0 || rc=$?
  [ -n "$out" ] || out='{}'
  got=$(jq -r '.hookSpecificOutput.permissionDecision // "allow"' <<< "$out")
  reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason // ""' <<< "$out")
  if [ "$rc" -ne 0 ]; then
    got="exit $rc"
  elif [ "$got" = deny ] && [[ "$reason" != *"Edit tool"*"Write tool"*"script file"* ]]; then
    got="deny without naming the Edit tool, the Write tool and a script file"
  fi
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
done < "$HERE/cases.jsonl"

printf 'inline-edit-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
