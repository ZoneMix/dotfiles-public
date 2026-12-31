#!/usr/bin/env bash
# Tests for stash-guard against throwaway repos: one with a linked worktree, one alone. Each line of
# cases.jsonl is a Bash command, the cwd it runs from, and whether the hook must deny or allow it.
# Usage: system/tests/stash-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/stash-guard"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
PASS=0
FAILS=0

for repo in shared solo; do
  git init -q "$WORK/$repo"
  git -C "$WORK/$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
done
git -C "$WORK/shared" worktree add -q "$WORK/shared-wt" -b side

while IFS= read -r line; do
  line="${line//@SHARED_WT@/$WORK/shared-wt}"
  line="${line//@SHARED@/$WORK/shared}"
  line="${line//@SOLO@/$WORK/solo}"
  expect=$(jq -r '.expect' <<< "$line")
  why=$(jq -r '.why' <<< "$line")
  got=$(jq -c '{tool_name: "Bash", cwd: .cwd, tool_input: {command: .command}}' <<< "$line" | "$GUARD" |
    jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
done < "$HERE/cases.jsonl"

printf 'stash-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
