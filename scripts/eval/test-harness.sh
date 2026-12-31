#!/usr/bin/env bash
# test-harness.sh: planted-failure proof for the eval harness, run against a scratch clone.
# Usage: scripts/eval/test-harness.sh. A stub claude on PATH fails any run, so nothing spends.
# Exits 1 unless every case passes.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/eval-harness-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
C="$WORK/clone"
E="plugins/zonemix-skills/skills/eng-mode/evals"
G=(-c user.email=test@example.invalid -c user.name=test -c commit.gpgsign=false)

mkdir -p "$WORK/bin"
printf '#!/bin/sh\necho called >> "%s/claude-calls"\nexit 97\n' "$WORK" > "$WORK/bin/claude"
chmod +x "$WORK/bin/claude"
export PATH="$WORK/bin:$PATH"

PASS=0
FAILS=0

# Runs a command in the clone and checks its exit status and that its output holds a phrase.
expect() {
  local want="$1" name="$2" phrase="$3" got
  shift 3
  if "$@" > "$WORK/out" 2>&1; then got=ok; else got=refused; fi
  if [[ "$got" == "$want" ]] && grep -qF -- "$phrase" "$WORK/out" && [[ ! -e "$WORK/claude-calls" ]]; then
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s: wanted %s with "%s", got %s:\n' "$name" "$want" "$phrase" "$got"
    sed 's/^/    /' "$WORK/out"
    [[ ! -e "$WORK/claude-calls" ]] || printf '    the stub claude was called\n'
    FAILS=$((FAILS + 1))
  fi
  rm -f "$WORK/claude-calls"
}

reset_clone() {
  rm -rf "$C"
  git clone -q "$ROOT" "$C"
  git -C "$C" checkout -q "$(git -C "$ROOT" rev-parse HEAD)"
  cp "$ROOT"/scripts/eval/*.sh "$C/scripts/eval/"
}

reset_clone
expect ok "clean dry run" "Nothing was spent" "$C/scripts/eval/trigger-eval.sh" eng-mode
expect ok "trigger cases staged outside skills/, which the CLI refuses" "--eval-dir evals/eng-mode/trigger" \
  "$C/scripts/eval/trigger-eval.sh" eng-mode
expect ok "children get the caller's provider, which user settings would override" "eval-test-profile" \
  env AWS_PROFILE=eval-test-profile "$C/scripts/eval/trigger-eval.sh" eng-mode

grep -v '^max_cost_usd:' "$C/$E/plan.md" > "$WORK/plan" && cp "$WORK/plan" "$C/$E/plan.md"
git "${G[@]}" -C "$C" commit -qam "drop max_cost_usd"
expect refused "plan without max_cost_usd" "max_cost_usd" "$C/scripts/eval/trigger-eval.sh" eng-mode

reset_clone
printf '\nAn uncommitted line.\n' >> "$C/plugins/zonemix-skills/skills/eng-mode/SKILL.md"
expect refused "run with an uncommitted plugin change" "uncommitted" "$C/scripts/eval/trigger-eval.sh" eng-mode --run

REF="plugins/zonemix-skills/skills/eng-mode/references/evals.md"

# Commits 5 behavior cases and an ablation patch from file $1 to file $2.
commit_cases() {
  for i in 1 2 3 4 5; do
    mkdir -p "$C/$E/behavior/t$i/graders"
    printf -- '---\nmax_turns: 5\n---\n\nTask %s\n' "$i" > "$C/$E/behavior/t$i/prompt.md"
    printf -- '---\ntype: llm\n---\n\nok\n' > "$C/$E/behavior/t$i/graders/rubric.md"
  done
  diff -u --label "a/$REF" --label "b/$REF" "$1" "$2" > "$C/$E/ablation.patch" || true
  git -C "$C" add -- "$E"
  git "${G[@]}" -C "$C" commit -qm "behavior cases and a patch" -- "$E"
}

reset_clone
cp "$C/$REF" "$WORK/head"
printf 'A line only the working tree has.\n' >> "$C/$REF"
commit_cases "$C/$REF" "$WORK/head"
expect refused "patch that does not apply to HEAD" "does not apply" "$C/scripts/eval/ablate.sh" eng-mode
if grep -q 'Run command' "$WORK/out"; then
  printf '  [FAIL] an arm was prepared before the patch check\n'
  FAILS=$((FAILS + 1))
fi

reset_clone
sed '$d' "$C/$REF" > "$WORK/cut"
commit_cases "$C/$REF" "$WORK/cut"
expect ok "cases staged outside skills/, which the CLI refuses" "--eval-dir evals/eng-mode/behavior" \
  "$C/scripts/eval/ablate.sh" eng-mode

printf 'eval harness: %d passed, %d failed\n' "$PASS" "$FAILS"
[[ "$FAILS" -eq 0 ]]
