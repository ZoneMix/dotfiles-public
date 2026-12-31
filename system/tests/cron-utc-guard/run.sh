#!/usr/bin/env bash
# Tests for cron-utc-guard: each line of cases.jsonl is a CronCreate input, the scheduler's zone
# and whether the hook must deny or allow it. Usage: system/tests/cron-utc-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/cron-utc-guard"
PASS=0
FAILS=0

while IFS= read -r line; do
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  zone=$(jq -r '.tz' <<< "$line")
  got=$(jq -c '{tool_name: "CronCreate", tool_input: .input}' <<< "$line" | TZ="$zone" "$GUARD" |
    jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
done < "$HERE/cases.jsonl"

printf 'cron-utc-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
