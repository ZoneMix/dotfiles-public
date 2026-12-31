#!/usr/bin/env bash
# Tests that push-guard still reads the real gh's alias list: with a test gh config that holds pm: pr merge
# beside a shell alias, the guard expands gh pm 5 to gh pr merge 5 and denies it, as case 71 of run.sh does
# with a fake gh. It runs the real gh alias list, so it skips when gh is not installed.
# Usage: system/tests/push-guard/gh-alias.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
GUARD="$ROOT/system/local-bin/push-guard"
if ! command -v gh > /dev/null; then
  echo "SKIP push-guard gh alias case: gh is not installed"
  exit 0
fi
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/gh"
printf '%s\n' 'aliases:' '  pm: pr merge' "  hi: '!echo hi'" > "$WORK/gh/config.yml"
: > "$WORK/gitconfig"
export GH_CONFIG_DIR="$WORK/gh" GH_NO_UPDATE_NOTIFIER=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
export XDG_CACHE_HOME="$WORK/cache" PUSH_GUARD_SHELL_DEFS="$HERE/shell-defs.snapshot" PUSH_GUARD_LOG="$WORK/warn.log"
export PUSH_GUARD_ENFORCED="$WORK/enforced"
touch "$PUSH_GUARD_LOG"
git init -q -b feature-x "$WORK/team"
git -C "$WORK/team" remote add origin https://git.example.test/team/widget.git

got=$(jq -nc --arg w "$WORK" '{tool_name: "Bash", cwd: ($w + "/team"), session_id: "test-session",
    tool_input: {command: "gh pm 5"}}' |
  PUSH_APPROVALS_FILE="$HERE/approvals.fixture" "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // "allow"')
if [ "$got" = deny ]; then
  echo "PASS the guard expands the real gh alias pm to pr merge and denies gh pm 5"
  echo "push-guard gh alias: 1 passed, 0 failed"
else
  echo "FAIL the guard did not deny gh pm 5 with the real gh alias list: got ${got:-allow}"
  echo "push-guard gh alias: 0 passed, 1 failed"
  exit 1
fi
