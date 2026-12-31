#!/usr/bin/env bash
# Tests for check_eng_mode_entry in scripts/lint/entry.sh against a made-up skills folder, so a change to the
# real skills cannot break it. Each case plants 1 fault and expects the lint to name it, and the clean tree
# must print nothing.
# Usage: system/tests/eng-mode-entry/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
SKILLS="skills"
EM="$SKILLS/eng-mode"

fail() { printf '[FAIL] %s\n' "$*"; }
repo_files() { find "$SKILLS" -type f | sort | grep -E "$1" || true; }
# shellcheck source=scripts/lint/entry.sh
source "$ROOT/scripts/lint/entry.sh"

fresh() {
  rm -rf "${WORK:?}/$SKILLS"
  mkdir -p "$EM/playbooks" "$EM/judgment" "$SKILLS/other"
  printf '[w](worker.md) [fix](playbooks/fix.md) [goals](judgment/goals.md)\n' > "$EM/SKILL.md"
  printf 'rules\n' > "$EM/worker.md"
  printf 'steps\n' > "$EM/playbooks/fix.md"
  printf 'goals\n' > "$EM/judgment/goals.md"
  printf 'adapted from pstack:tdd\n' > "$EM/NOTICE.md"
  printf 'use eng-mode\n' > "$SKILLS/other/SKILL.md"
}
lines() { local i; for ((i = 0; i < $1; i++)); do printf 'line\n'; done; }

pass=0
bad=0
# check <name> <phrase>: 1 failure that holds the phrase, or no output at all when the phrase is empty.
check() {
  local got n
  got="$(check_eng_mode_entry)"
  n="$(grep -c '^\[FAIL\]' <<< "$got" || true)"
  if { [[ -z "$2" && -z "$got" ]] || [[ -n "$2" && "$n" -eq 1 && "$got" == *"$2"* ]]; }; then
    pass=$((pass + 1)); echo "PASS $1"
  else
    bad=$((bad + 1)); echo "FAIL $1: wanted '${2:-nothing}', got: $got"
  fi
}

fresh
check "a linked set within its sizes is clean, and NOTICE.md may name its sources" ""
printf 'orphan\n' > "$EM/playbooks/orphan.md"
check "a playbook no one can reach is named" "playbooks/orphan.md is not linked"
fresh; lines 151 > "$EM/playbooks/fix.md"
check "a playbook over its size is named" "playbooks/fix.md has 151 lines, over 150"
fresh; lines 91 > "$EM/judgment/goals.md"
check "a judgment file over its size is named" "judgment/goals.md has 91 lines, over 90"
fresh; lines 101 > "$EM/worker.md"
check "a worker file over its size is named" "worker.md has 101 lines, over 100"
fresh; printf '[fix](playbooks/fix.md) [goals](judgment/goals.md)\n' > "$EM/SKILL.md"
check "an entry that never points at the worker file is named" "does not link worker.md"
fresh; rm "$EM/judgment/goals.md"
check "an emptied folder is named instead of passing on nothing" "judgment/ holds no .md file"
fresh; rm "$EM/worker.md"
check "a missing worker file is named" "needs SKILL.md and worker.md"
fresh; printf 'then run mattpocock-skills:grilling\n' > "$SKILLS/other/SKILL.md"
check "another skill that names a replaced plugin's skill is named with its line" "$SKILLS/other/SKILL.md:1:mattpocock-skills:grilling"
fresh; printf 'run /poteto-mode first\n' > "$SKILLS/other/SKILL.md"
check "a replaced plugin's mode is named without its prefix too" "SKILL.md:1:poteto-mode"
fresh; printf 'as @poteto put it\n' > "$SKILLS/other/SKILL.md"
check "a credit to a person is no finding" ""
fresh; mkdir -p "$EM/evals"; printf '{"prompt":"use pstack:arena"}\n' > "$EM/evals/trigger.jsonl"
check "an eval prompt is read too" "trigger.jsonl:1:pstack:arena"
fresh; mkdir -p "$EM/playbooks/extra"; printf 'x\n' > "$EM/playbooks/extra/deep.md"
check "a playbook in a subfolder must be linked too" "playbooks/extra/deep.md is not linked"

printf 'eng-mode-entry: %d passed, %d failed\n' "$pass" "$bad"
[[ "$bad" -eq 0 ]]
