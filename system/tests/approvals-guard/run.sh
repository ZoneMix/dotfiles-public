#!/usr/bin/env bash
# Tests for approvals-guard: each line of cases.jsonl is a Bash command or a file write and whether the
# hook must deny or allow it. Usage: system/tests/approvals-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/approvals-guard"
PASS=0
FAILS=0

while IFS= read -r line; do
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  got=$(jq -c '{tool_name: .tool, tool_input: ({command: .command, file_path: .file_path} | with_entries(select(.value != null)))}' <<< "$line" |
    "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
done < "$HERE/cases.jsonl"

printf 'approvals-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
