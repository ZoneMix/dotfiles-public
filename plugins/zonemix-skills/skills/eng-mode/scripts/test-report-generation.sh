#!/usr/bin/env bash
# Usage: test-report-generation.sh. Exercise the runner and the final ledger write together.
# shellcheck disable=SC2016 # the fixture runner reads these variables
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"

export GIT_ALLOW_PROTOCOL=file GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
REPO="$T/gen/repo"
LEDGER="$T/records/ledger.jsonl"
new_repo "$REPO"
RUNNER="$T/runner.sh"
printf '%s\n' '#!/bin/sh' 'set -eu' 'd=$(dirname "$0")' ': > "$d/dispatched"' ': > "$EM_CHECK_STARTED"' \
  'check() { bash "$d/current" "$d/records/ledger.jsonl"; }' \
  'case $(cat "$d/mode") in' \
  '  steady) check; echo current > "$d/seen" ;;' \
  '  abandon) "$d/gate" status --repo "$d/gen/repo" --agent g1 --status abandoned --reason replaced ;;' \
  '  replay) "$d/gate" status --repo "$d/gen/repo" --agent g2 --status abandoned --reason replaced' \
  '    jq -c "select(.event == \"launch\" and .agent == \"g2\")" "$d/records/ledger.jsonl" > "$d/again"' \
  '    cat "$d/again" >> "$d/records/ledger.jsonl"' \
  '    if check; then echo stale > "$d/seen"; else echo stopped > "$d/seen"; fi ;;' \
  '  unrelated) "$d/gate" status --repo "$d/gen/repo" --agent g3 --status running --reason continuing; check; : > "$d/checked" ;;' \
  '  merged) "$d/gate" landed --repo "$d/gen/repo" --agent g3 ;;' \
  'esac' 'exit 0' > "$RUNNER"
ln -s "$GATE" "$T/gate"
ln -s "$SCRIPTS/report-current.sh" "$T/current"
"$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "$(jq -nc --arg f "$RUNNER" '["/bin/sh", $f]')" > /dev/null

setup() {
  local wt="$T/gen/repo-wt-feat-$1" check='["true"]'
  launch "$1" "$1" "${2:-$check}" > /dev/null
  touch "$wt/$1"
  TIP="$(commit_all "$wt" 'add fixture')"
}

probe_report() {
  local bin="$T/after-$1" NORMAL_PATH="$PATH" FIXTURE="$T"
  local PATH="$bin:$PATH"
  export PATH NORMAL_PATH FIXTURE
  [[ "$(command -v "$1")" == "$bin/$1" ]] || { printf 'missing probe: %s\n' "$bin/$1" >&2; return 2; }
  report --agent "$2" --commit "$TIP"
}

setup g1
printf 'abandon\n' > "$T/mode"
expect refused "a successful runner cannot credit an abandoned launch" "launch changed or closed" report --agent g1 --commit "$TIP"
same "the abandoned launch has no report" 0 count_lines "$LEDGER" report g1
truth "the ledger lock was released" [ ! -e "$LEDGER.lock" ]
setup g2
printf 'replay\n' > "$T/mode"
expect refused "replaying identical launch bytes cannot take an earlier result" "launch changed or closed" report --agent g2 --commit "$TIP"
same "no pass leaks into the new launch" 0 count_lines "$LEDGER" report g2
same "a later stage saw the replay" stopped cat "$T/seen"
printf 'steady\n' > "$T/mode"
expect ok "the replacement can earn its own result" "PASS" report --agent g2 --commit "$TIP"
same "the runner verified the new generation" current cat "$T/seen"

mkdir "$T/after-git"
printf '%s\n' '#!/bin/sh' 'set -eu' 'export PATH="$NORMAL_PATH"' 'git "$@"' \
  'case " $* " in *" worktree add "*)' \
  '  "$FIXTURE/gate" status --repo "$FIXTURE/gen/repo" --agent g2 --status abandoned --reason replaced ;;' \
  'esac' > "$T/after-git/git"
chmod +x "$T/after-git/git"
rm "$T/dispatched"
expect refused "a launch closed during checkout stops before dispatch" "closed before dispatch" probe_report git g2
same "checkout closed the replacement launch" abandoned jq -sr 'last | .status' "$LEDGER"
truth "the runner never started for the closed launch" [ ! -e "$T/dispatched" ]
same "checkout cancellation leaves only the earlier pass" 1 count_lines "$LEDGER" report g2

setup g3
printf 'unrelated\n' > "$T/mode"
# The gate cannot finish consuming the snapshot until this competing writer exits.
mkdir "$T/after-jq"
printf '%s\n' '#!/bin/sh' 'set -eu' 'export PATH="$NORMAL_PATH"' 'jq "$@"' \
  'for arg do' \
  '  [ "$arg" = "$FIXTURE/records/ledger.jsonl" ] && [ -f "$FIXTURE/checked" ] || continue' \
  '  rc=0' \
  '  EM_LOCK_WAIT=0 "$FIXTURE/gate" status --repo "$FIXTURE/gen/repo" --agent g3 --status stopped --reason racing > "$FIXTURE/writer" 2>&1 || rc=$?' \
  '  echo "$rc" > "$FIXTURE/writer-exit"' \
  'done' > "$T/after-jq/jq"
chmod +x "$T/after-jq/jq"
expect ok "a non-closing status leaves the launch current" "PASS" probe_report jq g3
same "the final read excludes a competing status writer" 1 cat "$T/writer-exit"
truth "the ledger lock refused the writer" grep -qF "the lock $LEDGER.lock is still held by process" "$T/writer"
same "exactly the 2 current reports were kept" 2 count_lines "$LEDGER" report

git -C "$REPO" merge -q --ff-only feat/g3
printf 'merged\n' > "$T/mode"
expect refused "landing during the check closes the launch" "closed during the check" report --agent g3 --commit "$TIP"
same "the merge is the last event for the launch" merged jq -sr 'map(select(.agent == "g3")) | last | .status' "$LEDGER"
same "the merged launch keeps only its original report" 1 count_lines "$LEDGER" report g3

"$ENROLL" "$REPO" --ledger "$LEDGER" --force --no-check-runner > /dev/null
setup g4 '["sh", "-c", "test -n \"$EM_SLOTS_HELD\" && test -z \"${EM_REPORT_AGENT+x}${EM_REPORT_GENERATION+x}\""]'
expect ok "a local check inherits neither report variable" "PASS" \
  env EM_REPORT_AGENT=inherited EM_REPORT_GENERATION=inherited EM_MIN_FREE_MEM_PCT=0 EM_MIN_FREE_DISK_GIB=0 \
  "$GATE" report --repo "$REPO" --agent g4 --commit "$TIP" --wait 0
finish 20
