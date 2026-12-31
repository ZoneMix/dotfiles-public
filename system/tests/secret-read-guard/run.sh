#!/usr/bin/env bash
# Tests for secret-read-guard: each line of cases.jsonl is a Bash command or a Read path, the cwd it runs
# from, and whether the hook must deny or allow it. @WORK@ is a folder of planted empty files for globs to
# match. Usage: system/tests/secret-read-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/secret-read-guard"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
PASS=0
FAILS=0

mkdir -p "$WORK/web" "$WORK/docs"
touch "$WORK/.env.local" "$WORK/.env.example" "$WORK/web/poc-params.env" "$WORK/docs/a.md" "$WORK/docs/b.md"

while IFS= read -r line; do
  line="${line//@WORK@/$WORK}"
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  got=$(jq -c '{tool_name: .tool, cwd: (.cwd // "/tmp"),
                tool_input: ({command: .command, file_path: .file_path} | with_entries(select(.value != null)))}' <<< "$line" |
    "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
done < "$HERE/cases.jsonl"

printf 'secret-read-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
