#!/usr/bin/env bash
# Tests for cd-git-guard: each line of cases.jsonl is a Bash command and whether the hook must deny it,
# let it run with a warning, or allow it silently. Usage: system/tests/cd-git-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/cd-git-guard"
PASS=0
FAILS=0

while IFS= read -r line; do
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  got=$(jq -c '{tool_name: "Bash", tool_input: {command: .command}}' <<< "$line" | "$GUARD" |
    jq -r '.hookSpecificOutput | if .permissionDecision == "deny" then "deny" elif .additionalContext then "warn" else "allow" end' \
      2>/dev/null || true)
  [ -n "$got" ] || got=allow
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
done < "$HERE/cases.jsonl"

printf 'cd-git-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
