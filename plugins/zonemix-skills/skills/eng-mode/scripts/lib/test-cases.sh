#!/usr/bin/env bash
# test-cases.sh: the case helpers and scratch setup that the eng-mode script tests share.
# Usage: . "<eng-mode>/scripts/lib/test-cases.sh" at the top of a test, then end it with
# finish <expected case count>. It makes the scratch folder T, which it removes on exit after
# stopping every PID listed in BG, and points XDG_STATE_HOME into it, so the real heavy slots are
# never touched. TMPDIR points at its systmp folder, so its other folders are no temp folder to the
# scripts, whose ledgers and briefs refuse one. It clears an inherited EM_SLOTS_HELD, so a suite run inside a heavy slot still
# queues for its own slots and gives the result it gives outside one.
# shellcheck disable=SC2034 # the paths and BRIEF are for the sourcing test
set -euo pipefail
SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$SCRIPTS/wip-gate.sh"
TRIAGE="$SCRIPTS/branch-triage.sh"
ENROLL="$SCRIPTS/enroll.sh"
HEAVY="$SCRIPTS/heavy-slot.sh"
case "$(cd "${TMPDIR:-/tmp}" 2> /dev/null && pwd -P)/" in
  /tmp/* | /private/tmp/*) printf '%s: set TMPDIR to a folder outside /tmp, which a reboot empties and the scripts under test refuse\n' "$0" >&2 && exit 1 ;;
esac
T="$(mktemp -d "${TMPDIR:-/tmp}/eng-mode-test.XXXXXX")"
T="$(cd "$T" && pwd -P)"
export XDG_STATE_HOME="$T/state" EM_SLOTS=2 EM_LOCK_WAIT=30
unset EM_SLOTS_HELD
BG=""
pass=0
failed=0
mkdir -p "$T/tmp" "$T/systmp"
export TMPDIR="$T/systmp"
BRIEF="$T/brief.md"
printf 'Build the thing.\n' > "$BRIEF"

cleanup() {
  local p
  for p in $BG; do kill -TERM "$p" 2> /dev/null || true; done
  wait 2> /dev/null || true
  chmod -R u+w "$T" 2> /dev/null || true
  rm -rf "$T"
}
trap cleanup EXIT

ok_case() {
  printf 'PASS %s\n' "$1"
  pass=$((pass + 1))
}

bad_case() {
  printf 'FAIL %s: %s\n' "$1" "$2"
  failed=$((failed + 1))
}

# expect_code <exit code> <name> <phrase> CMD...: the exit status, and a phrase the output holds.
expect_code() {
  local want="$1" name="$2" phrase="$3" got=0
  shift 3
  (cd / && "$@") > "$T/out" 2>&1 || got=$?
  if [[ "$got" == "$want" ]] && { [[ -z "$phrase" ]] || grep -qF -- "$phrase" "$T/out"; }; then
    ok_case "$name"
  else
    bad_case "$name" "wanted exit $want with '$phrase', got $got: $(cat "$T/out")"
  fi
}

# expect <ok|refused> <name> <phrase> CMD...: as expect_code, with refused meaning exit 1.
expect() {
  local want=0
  [[ "$1" == ok ]] || want=1
  shift
  expect_code "$want" "$@"
}

# has|lacks <name> <phrase>: the last command's output holds, or does not hold, the phrase.
has() {
  if grep -qF -- "$2" "$T/out"; then ok_case "$1"; else bad_case "$1" "no '$2' in: $(cat "$T/out")"; fi
}

lacks() {
  if grep -qF -- "$2" "$T/out"; then bad_case "$1" "'$2' found in: $(cat "$T/out")"; else ok_case "$1"; fi
}

same() {
  local name="$1" want="$2" got=""
  shift 2
  if got="$(cd / && "$@" 2> "$T/err")" && [[ "$got" == "$want" ]]; then
    ok_case "$name"
  else
    bad_case "$name" "wanted '$want', got '$got' $(cat "$T/err")"
  fi
}

truth() {
  local name="$1"
  shift
  if "$@"; then ok_case "$name"; else bad_case "$name" "condition failed: $*"; fi
}

matches() {
  if [[ "$3" =~ $2 ]]; then ok_case "$1"; else bad_case "$1" "'$3' does not match $2"; fi
}

gitc() {
  git -c user.email=t@example.invalid -c user.name=t -c commit.gpgsign=false "$@"
}

# commit_all <worktree> <message>: commits everything and prints the commit, or prints "none"
# when the worktree is missing, so a gate that failed to make one fails the later cases instead.
commit_all() {
  if gitc -C "$1" add -A 2> /dev/null && gitc -C "$1" commit -q -m "$2" 2> /dev/null; then
    git -C "$1" rev-parse HEAD
  else
    printf 'none\n'
  fi
}

# new_repo <path>: a clone on main with one commit.
new_repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  printf 'base\n' > "$1/base.txt"
  commit_all "$1" base > /dev/null
}

wait_for() {
  local i
  for i in $(seq 1 600); do
    if [[ -e "$1" ]]; then return 0; fi
    sleep 0.1
  done
  printf 'gave up waiting for %s after %s tries\n' "$1" "$i" >&2
  return 1
}

count_lines() { jq -s --arg e "$2" --arg a "${3:-}" '[.[] | select(.event == $e and ($a == "" or .agent == $a))] | length' "$1" 2> /dev/null || printf '0\n'; }
detached() { git -C "$1" worktree list --porcelain | grep -c '^detached' || true; }
worktrees() { git -C "$1" worktree list | wc -l | tr -d ' '; }
# slots_held: how many runs heavy-slot's status counts as holding or waiting, or nothing when
# status fails, so a check against 0 fails then too.
slots_held() {
  local out line
  out="$("$HEAVY" status 2> /dev/null)" || return 0
  line="${out%%$'\n'*}"
  [[ "$line" =~ ([0-9]+)\ holding,\ ([0-9]+)\ waiting$ ]] && printf '%s\n' "$((BASH_REMATCH[1] + BASH_REMATCH[2]))"
}
branch_exists() { git -C "$1" rev-parse --verify --quiet "refs/heads/$2" > /dev/null; }
no_branch() { ! branch_exists "$@"; }

# launch <agent> <claims> <done-check> [options]: a builder launch in $REPO; later options win.
launch() {
  local a="$1" c="$2" d="$3"
  shift 3
  "$GATE" launch --repo "$REPO" --agent "$a" --role builder --ticket "T-$a" --branch "feat/$a" \
    --brief "$BRIEF" --claims "$c" --done-check "$d" "$@"
}

report() {
  "$GATE" report --repo "$REPO" "$@"
}

finish() {
  printf '%s of %s passed, %s failed\n' "$pass" "$1" "$failed"
  [[ "$failed" -eq 0 && "$pass" -eq "$1" ]]
}
