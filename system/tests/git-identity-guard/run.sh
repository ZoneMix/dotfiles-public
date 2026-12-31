#!/usr/bin/env bash
# Tests for git-identity-guard against throwaway repos and a test-only deny list.
# Usage: system/tests/git-identity-guard/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="$(cd "$HERE/../../local-bin" && pwd)/git-identity-guard"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_IDENTITY_DENY_FILE="$WORK/deny.local"
printf '%s\n' '# test deny list' 'denied@example.test' 'Denied Person' > "$GIT_IDENTITY_DENY_FILE"

git init -q --bare "$WORK/remote.git"

git init -q "$WORK/clean"
git -C "$WORK/clean" config user.name "Work Person"
git -C "$WORK/clean" config user.email work@example.test
git -C "$WORK/clean" remote add origin "$WORK/remote.git"
git -C "$WORK/clean" commit -q --allow-empty -m base
git -C "$WORK/clean" push -q origin HEAD:refs/heads/main 2>/dev/null
git -C "$WORK/clean" fetch -q origin
git -C "$WORK/clean" commit -q --allow-empty -m "clean unpushed"
git -C "$WORK/clean" checkout -q -b tainted
git -C "$WORK/clean" -c user.name="Denied Person" -c user.email=denied@example.test commit -q --allow-empty -m bad
git -C "$WORK/clean" checkout -q -

git init -q "$WORK/fallback"
git -C "$WORK/fallback" config user.name "Denied Person"
git -C "$WORK/fallback" config user.email denied@example.test

PASS=0
FAILS=0

check() {
  local expect="$1" why="$2" cwd="$3" command="$4" got
  got=$(jq -nc --arg c "$command" --arg d "$cwd" '{tool_name: "Bash", cwd: $d, tool_input: {command: $c}}' |
    "$GUARD" | jq -r '.hookSpecificOutput.permissionDecision // "allow"' 2>/dev/null || true)
  [ -n "$got" ] || got=allow
  if [ "$got" = "$expect" ]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: expected %s, got %s\n' "$why" "$expect" "$got"
    FAILS=$((FAILS + 1))
  fi
}

check deny "commit where config falls back to the denied identity" "$WORK/fallback" "git commit -m x"
check allow "commit with an explicit work identity in a fallback repo" "$WORK/fallback" \
  "git -c user.name='Work Person' -c user.email=work@example.test commit -m x"
check deny "commit that sets the denied address explicitly" "$WORK/clean" \
  "git -c user.email=denied@example.test commit -m x"
check allow "commit in a repo with a work identity" "$WORK/clean" "git -c commit.gpgsign=false commit -m x"
check deny "git -C into a fallback repo from elsewhere" "$WORK/clean" "git -C $WORK/fallback commit -m x"
check deny "cd into a fallback repo, then commit" "$WORK" "cd $WORK/fallback && git commit -m x"
check deny "merge in a fallback repo" "$WORK/fallback" "git merge feature"
check allow "push of clean unpushed commits" "$WORK/clean" "git push origin HEAD"
check allow "push with no arguments from a clean branch" "$WORK/clean" "git push"
check deny "push of a branch carrying a denied commit" "$WORK/clean" "git push origin tainted"
check deny "push of a refspec whose source carries a denied commit" "$WORK/clean" "git push origin +tainted:refs/heads/x"
check deny "push --all includes the tainted branch" "$WORK/clean" "git push --all origin"
check allow "identity check piped through grep is not a write" "$WORK/clean" \
  "git log --format='%ae' | grep -ci denied@example.test"
check allow "non-git command" "$WORK/clean" "echo Denied Person"

check allow "a refspec shaped like an option reaches git log only as a rev" "$WORK/clean" \
  "echo git push origin +--output=$WORK/written"
if [ -e "$WORK/written" ]; then
  printf '  [FAIL] %s\n' "a +--output= refspec made git log write a file"
  FAILS=$((FAILS + 1))
else
  PASS=$((PASS + 1))
fi

GIT_IDENTITY_DENY_FILE="$WORK/missing.local" check allow "with no deny list the guard is off for a commit" "$WORK/clean" \
  "git commit -m x"
GIT_IDENTITY_DENY_FILE="$WORK/missing.local" check allow "with no deny list the guard is off for a push" "$WORK/clean" \
  "git push origin HEAD"
GIT_IDENTITY_DENY_FILE="$WORK/missing.local" check allow "a missing deny list leaves non-writing git alone" "$WORK/clean" \
  "git status"
mkdir "$WORK/no-helper"
cp "$GUARD" "$WORK/no-helper/"
GUARD="$WORK/no-helper/git-identity-guard" check deny "without safe_git.sh beside it, an allowed commit fails closed" \
  "$WORK/clean" "git -c commit.gpgsign=false commit -m x"
printf '%s\n' '# only comments' '' > "$WORK/empty.local"
GIT_IDENTITY_DENY_FILE="$WORK/empty.local" check deny "an empty deny list fails closed" "$WORK/clean" \
  "git commit -m x"

printf 'git-identity-guard: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
