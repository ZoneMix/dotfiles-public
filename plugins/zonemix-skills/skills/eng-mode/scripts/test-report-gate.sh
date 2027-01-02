#!/usr/bin/env bash
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
# shellcheck disable=SC2016
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"

REPO="$T/repo"
ORIGIN="$T/published"
LEDGER="$T/records/ledger.jsonl"
mkdir "$T/bin"
printf "%s\n" "#!/bin/sh" '[ "$1 $2 $3" = "-o lstart= -p" ] && kill -0 "$4" || exit 1' 'echo "fixture $4"' > "$T/bin/ps"
printf "%s\n" "#!/bin/sh" 'shift 3; touch "$EM_CHECK_STARTED" || exit 1' \
  'export WORKER_ID=$$' 'case ${CHANGE:-} in' \
  '  norunner) exit 75 ;; missinggo) rm scripts/go.sh ;;' \
  '  linkgo) mv scripts/go.sh scripts/other.sh; ln -s other.sh scripts/go.sh ;;' 'esac' \
  'if [ "${CHANGE:-}" = bypass ]; then exec make fast; fi' \
  'if [ "${CHANGE:-}" = omit ]; then exec make gate; fi' \
  'if [ "${CHANGE:-}" = close ]; then' '  "$@" || exit 1' \
  '  exec "$TEST_GATE" status --repo "$TEST_REPO" --agent full --status abandoned --reason replaced > /dev/null' \
  'fi' 'exec "$@"' > "$T/runner"
chmod +x "$T/bin/ps" "$T/runner"
export GIT_ALLOW_PROTOCOL=file PATH="$T/bin:$PATH"
new_repo "$ORIGIN"
mkdir "$ORIGIN/scripts" "$ORIGIN/lib"
printf "module example.invalid/lib\n" > "$ORIGIN/lib/go.mod"
printf "%s\n" "GATE_STEPS := lint-branch lint-commits lint-merges test cover-changed" "FAST_STEPS := lint-branch lint-commits staticcheck gosec cover-changed" \
  "gate fast:" "	@bash scripts/check.sh \$@" > "$ORIGIN/Makefile"
printf "%s\n" "#!/bin/bash" "set -eu" 'test "$*" = "test --touched"' \
  'test -f lib/test.go || exit 94' 'dir=$(git rev-parse --absolute-git-dir)' \
  'test ! -e "$dir/profile" || exit 95' 'echo "$WORKER_ID" > "$dir/profile"' \
  'case ${CHANGE:-} in' '  testfail) echo "test: failed before coverage"; exit 1 ;;' \
  '  reserved) echo "test: problem in preparation"; exit 75 ;;' \
  '  testskip) echo "test: skipped, go is not installed"; exit 0 ;;' \
  '  mixed) echo "test: skipped, go is not installed" ;;' \
  '  zero) echo "test: ok, 0 tests ran across 1 modules the change touches with none skipped, with the race detector and shuffled order"; exit 0 ;;' 'esac' \
  'echo "test: ok, 1 tests ran across 1 modules the change touches with none skipped, with the race detector and shuffled order"' > "$ORIGIN/scripts/go.sh"
printf "%s\n" "#!/bin/bash" "set -eu" 'branch=$(git branch --show-current)' \
  'test -z "$(git remote)"' 'head=$(git rev-parse HEAD)' 'log=gate.log' \
  'steps="lint-branch lint-commits lint-merges test cover-changed"; expected=feat/full' \
  'if [ "$1" = fast ]; then log=gate-fast.log; steps="lint-branch lint-commits staticcheck gosec cover-changed"; expected=feat/quick; fi' \
  'if [ "${CHANGE:-}" = veto ] && ! git show-ref --verify -q refs/heads/main; then test -z "$branch"; else test "$branch" = "$expected"; fi' \
  'out=$(git rev-parse --absolute-git-dir)/$log' 'echo "gate: $head with a clean tree" | tee "$out"' \
  'skip=""' 'for step in $steps; do' '  note="$step: ok"' \
  '  case $step in' '    lint-commits) if git show-ref --verify -q refs/heads/main; then note="lint-commits: $(git rev-list --count main..HEAD) commits beyond main pass"; fi ;;' \
  '    lint-merges) note="lint-merges: 0 merges keep both parents'"'"' changes" ;;' '  esac' \
  '  case $step in lint-*) if ! git rev-parse --verify --quiet refs/heads/main >/dev/null; then note="$step: skipped, there is no main branch"; fi ;; esac' \
  '  if [ "$step" = cover-changed ]; then note="cover-changed: ok, the change adds or changes no production Go line"; fi' \
  '  if [ "$step" = cover-changed ] && [ -e lib/test.go ]; then' \
  '    note="cover-changed: ok, every block the change adds or changes ran in a test, in lib"' \
  '    if [ "${CHANGE:-}" = silent ]; then note=""; fi' \
  '    if [ ! -f "${out%/*}/profile" ] && [ "${CHANGE:-}" != bypass ]; then note="cover-changed: skipped lib, whose profile is missing or stale"; fi' \
  '    if [ -f "${out%/*}/profile" ]; then test "$(cat "${out%/*}/profile")" = "$WORKER_ID" || exit 96; fi' \
  '    if [ "${CHANGE:-}" = stale ]; then note="cover-changed: ok, checked lib, skipped other: stale profile"; fi' \
  '    if [ "${CHANGE:-}" = unknown ]; then note="cover-changed: ok, status unknown"; fi' \
  '    if [ "${CHANGE:-}" = invalidlist ]; then note="$note; other: pending"; fi' \
  '    if [ "${CHANGE:-}" = exception ]; then note="$note tools/client, with 7 under an exception"; fi' \
  '    if [ "${CHANGE:-}" = partial ]; then note="cover-changed: ok, checked lib, and skipped other, whose profile is missing or stale"; fi' \
  '  fi' \
  '  case ${CHANGE:-}:$step in' '    none:staticcheck|none:gosec|none:test) note="$step: skipped, the change touches no Go module" ;;' \
  '    tool:staticcheck|tool:test) note="$step: skipped, missing tool" ;;' '    absent:lint-commits) continue ;;' \
  '    empty:lint-branch) note="" ;; unrelated:lint-branch) note="other: ok" ;;' \
  '    missingtool:gosec) note="gosec: not installed" ;;' \
  '    wrong:lint-commits) note="$step: skipped, the change touches no Go module" ;;' \
  '    shallow:lint-commits) echo "$head" > "$(git rev-parse --git-common-dir)/shallow"; note="lint-commits: 1 commits beyond main pass" ;;' \
  '    zero:lint-commits) note="lint-commits: 0 commits beyond main pass" ;;' \
  '    hidden:lint-commits) note="$step: skipped, missing history" ;;' '  esac' \
  '  echo "=== $step (exit 0, 0s)" >> "$out"' \
  '  case ${CHANGE:-}:$step in' \
  '    info:cover-changed) printf "%s\n" "toolchain ready" "cover-changed: reading coverage profiles" >> "$out" ;;' \
  '    staleinfo:cover-changed) echo "other: stale profile" >> "$out" ;;' \
  '    missinginfo:cover-changed) echo "other: missing coverage profile" >> "$out" ;;' \
  '    conflict:cover-changed) echo "cover-changed: ok, the change adds or changes no production Go line" >> "$out" ;;' \
  '  esac' \
  '  if [ "${CHANGE:-}:$step" = branchskip:lint-branch ]; then echo "lint-branch: skipped, HEAD is detached" >> "$out"; fi' \
  '  echo "$note" >> "$out"' \
  '  if [ "${CHANGE:-}:$step" = cross:test ]; then echo "gosec: skipped, missing tool" >> "$out"; echo "$note" >> "$out"; fi' \
  '  if [ "${CHANGE:-}" = hidden ]; then note="$step: ok"; fi' \
  '  case $note in *": skipped,"*) skip="$skip $step"; echo "gate: $step skipped 0s  $note" ;; *) echo "gate: $step passed 0s  $note" ;; esac' \
  'done' 'if [ -n "$skip" ]; then skip=", skipped:$skip"; fi' \
  'echo "gate: passed in 0s at $head with a clean tree$skip (full output in $log in the git directory)" | tee -a "$out"' \
  'case ${CHANGE:-} in' \
  '  detach) git checkout -q --detach ;; rename) git branch -m feat/unrelated ;;' \
  '  moved) git update-ref "refs/heads/$branch" HEAD^ ;;' \
  '  symref) git update-ref refs/heads/alias "$head"; git symbolic-ref "refs/heads/$branch" refs/heads/alias ;;' \
  '  drop) git update-ref -d refs/heads/main ;; missing) rm "$out" ;; extra) echo "gate: test skipped 0s  test: skipped, no input" ;;' \
  'esac' > "$ORIGIN/scripts/check.sh"
printf "%s\n" "#!/bin/bash" "set -eu" 'test "$1" = "$EM_GATE_TIP"' 'short=$(git rev-parse --short=12 "$1")' \
  'echo "gate-passed: $short may merge, as make gate passed on its tree at $short"' \
  'test "${CHANGE:-}" != veto' > "$ORIGIN/scripts/gate-passed.sh"
base=$(commit_all "$ORIGIN" "test: build fixture")
gitc -C "$ORIGIN" -c tag.gpgsign=false tag -a lib/v1.0.0 -m release
git -C "$ORIGIN" clone -q --no-local --no-tags --template= "$ORIGIN" "$REPO"
"$ENROLL" "$REPO" --ledger "$LEDGER" --check-runner "$(jq -nc --arg path "$T/runner" '[$path]')" > /dev/null
store=$(bash -c '. "$1/lib/eng-mode-lib.sh"; . "$1/lib/gate-repo.sh"; em_gate_store "$2"' _ "$SCRIPTS" "$REPO")
mkdir -p "$(dirname "$store")"
jq -n --arg repo "$REPO" --arg source "$ORIGIN" '{repo:$repo,source:$source,modules:["lib"]}' > "$store.release-tags.json"

check() {
  local agent=$1 change=$2 tip
  tip=$(git -C "$REPO" rev-parse "refs/heads/feat/$agent")
  "$SCRIPTS/report-tags.sh" --repo "$REPO" --commit "$tip" || return 1
  CHANGE="$change" report --agent "$agent" --commit "$tip"
}

launch full one '["make","gate"]' > /dev/null
touch "$T/repo-wt-feat-full/one"
full=$(commit_all "$T/repo-wt-feat-full" "test: full")
launch quick two '["make","fast"]' > /dev/null
touch "$T/repo-wt-feat-quick/two"
commit_all "$T/repo-wt-feat-quick" "test: quick" > /dev/null
expect ok "a release policy alone leaves a make check detached without a native veto" PASS check full veto
jq '.report_gate="make-v1"' "$store.release-tags.json" > "$T/opt-in"
cp "$T/opt-in" "$store.release-tags.json"
expect ok "full check uses the clean copy and pinned local target" PASS check full clean
log=$(jq -r 'select(.event == "report") | .check_log' "$LEDGER" | tail -1)
truth "native checker ran on the reported tip" grep -Fq "gate-passed: ${full:0:12} may merge" "$log"
expect ok "the fast tier accepts its exact no-module reason" PASS check quick none
bad_plan() {
  cp -R "$SCRIPTS" "$T/broken"
  printf "%s\n" 'print("{}")' > "$T/broken/lib/report_gate.py"
  GATE="$T/broken/wip-gate.sh" check quick clean
}
expect refused "a missing coverage plan stops before dispatch" "invalid coverage plan" bad_plan
lacks "an invalid plan is not a runner failure" "check_runner"
for change in tool none hidden absent veto drop missing extra omit zero cross; do
  expect refused "a full report cannot pass with $change" "" check full "$change"
done
for change in tool hidden absent drop missing missingtool wrong; do
  expect refused "a fast report cannot pass with $change" "" check quick "$change"
done
for agent in full quick; do
  for change in detach rename moved symref; do
    expect refused "$agent rejects private branch change: $change" "report branch or tip changed" check "$agent" "$change"
  done
  for change in empty unrelated; do
    expect refused "$agent needs branch evidence: $change" "missing branch lint approval" check "$agent" "$change"
  done
  expect refused "$agent rejects a detached skip followed by ok" "required step skipped: lint-branch" check "$agent" branchskip
done
same "the builder target did not move" "$base" git -C "$REPO" rev-parse refs/heads/main
same "the branch never received a release tag" "" git -C "$REPO" tag -l
same "only the ordinary, full and fast controls pass" 3 jq -s '[.[]|select(.event=="report" and .gate=="pass")]|length' "$LEDGER"
same "failed checks remain in the ledger" 32 jq -s '[.[]|select(.event=="report" and .gate=="fail")]|length' "$LEDGER"
git -C "$REPO" update-ref refs/remotes/origin/main "$full"
expect refused "remote tracking main cannot replace the published target" "target" check full clean
same "a rejected copy leaves no new report" 35 count_lines "$LEDGER" report
git -C "$REPO" update-ref refs/remotes/origin/main "$base" "$full"

printf "second\n" >> "$T/repo-wt-feat-full/one"
full=$(commit_all "$T/repo-wt-feat-full" "test: second change")
expect refused "shallow history cannot shrink the count during execution" "" check full shallow
. "$SCRIPTS/lib/eng-mode-lib.sh"
em_ledger_lock "$LEDGER"
logs() { find "$T/records/logs" -name "quick-*.log" | wc -l; }
prior=$(logs)
check quick clean > "$T/race.log" 2>&1 &
pid=$!
BG="$pid"
for _ in $(seq 1 600); do
  [ "$(logs)" -gt "$prior" ] && break
  sleep 0.1
done
truth "the final append is waiting" [ "$(logs)" -gt "$prior" ]
git -C "$REPO" update-ref refs/heads/main "$full" "$base"
em_ledger_unlock "$LEDGER"
rc=0
wait "$pid" || rc=$?
BG=""
truth "target movement during ledger wait prevents success" [ "$rc" = 1 ]
truth "the pinned target check refused the pass" grep -qF "tip or target moved" "$T/race.log"
same "target movement left no report" 36 count_lines "$LEDGER" report
git -C "$REPO" update-ref refs/heads/main "$base" "$full"

em_ledger_lock "$LEDGER"
prior=$(logs)
reports=$(count_lines "$LEDGER" report)
check quick clean > "$T/symbolic.log" 2>&1 &
pid=$!
BG="$pid"
for _ in $(seq 1 600); do
  [ "$(logs)" -gt "$prior" ] && break
  sleep 0.1
done
truth "the branch substitution happens during append" [ "$(logs)" -gt "$prior" ]
quick=$(git -C "$REPO" rev-parse refs/heads/feat/quick)
git -C "$REPO" update-ref refs/heads/same-tip "$quick"
git -C "$REPO" symbolic-ref refs/heads/feat/quick refs/heads/same-tip
em_ledger_unlock "$LEDGER"
rc=0
wait "$pid" || rc=$?
BG=""
truth "the source branch must remain direct at the same commit" [ "$rc" = 1 ]
same "no report on substituted source ref" "$reports" count_lines "$LEDGER" report
git -C "$REPO" update-ref --no-deref refs/heads/feat/quick "$quick"

touch "$T/repo-wt-feat-quick/lib/test.go"
commit_all "$T/repo-wt-feat-quick" "test: module change" > /dev/null
expect refused "a Go change cannot claim a no-module skip" "required step skipped: staticcheck" check quick none
expect ok "fast coverage receives a profile in the same worker" PASS check quick clean
prior=$(count_lines "$LEDGER" report)
expect_code 75 "a worker refusal still records nothing" "could not run" check quick norunner
same "no report for unavailable worker" "$prior" count_lines "$LEDGER" report
expect refused "a test exit of 75 records a failed check" "test: problem in preparation" check quick reserved
same "failed preparation replaces the prior pass" fail jq -sr 'last | .gate' "$LEDGER"
for change in missinggo linkgo; do
  expect refused "invalid coverage program: $change" "missing or linked scripts/go.sh" check quick "$change"
done
for agent in full quick; do
  expect ok "$agent accepts a coverage note before the verdict" PASS check "$agent" info
done
expect refused "a different partial skip cannot qualify" "missing or stale coverage profile" check quick stale
expect refused "an unfamiliar coverage result cannot qualify" "missing changed-line coverage result" check quick unknown
for change in staleinfo missinginfo; do
  expect refused "coverage rejects $change before a passing summary" "missing or stale coverage profile" check quick "$change"
done
expect refused "an invalid module list cannot qualify" "invalid coverage module list" check quick invalidlist
expect refused "2 coverage verdicts cannot qualify" "contradictory coverage results" check quick conflict
expect ok "nested modules and exceptions are valid coverage evidence" PASS check quick exception
expect refused "a failed test stops before fast checks" "test: failed before coverage" check quick testfail
lacks "failed preparation never starts the gate" "gate: lint-branch"
for change in testskip bypass mixed zero; do
  expect refused "fast coverage rejects $change preparation" "missing successful touched-module tests" check quick "$change"
done
expect refused "partial coverage cannot hide a stale profile" "missing or stale coverage profile" check quick partial
expect refused "a silent coverage step cannot qualify" "missing changed-line coverage result" check quick silent
sed -e "s/ staticcheck gosec//g" "$ORIGIN/Makefile" > "$T/repo-wt-feat-quick/Makefile"
sed -e "s/ staticcheck gosec//g" "$ORIGIN/scripts/check.sh" > "$T/repo-wt-feat-quick/scripts/check.sh"
commit_all "$T/repo-wt-feat-quick" "test: shortened gate" > /dev/null
expect refused "a shorter list cannot define its own pass" "" check quick clean
export TEST_GATE="$GATE" TEST_REPO="$REPO"
prior=$(count_lines "$LEDGER" report)
expect refused "a closed launch cannot receive a verified gate pass" "launch changed or closed" check full close
same "the closure was recorded" abandoned jq -sr 'last | .status' "$LEDGER"
same "no verified report after closure" "$prior" count_lines "$LEDGER" report
truth "the refused append released the lock" [ ! -e "$LEDGER.lock" ]
jq 'del(.report_gate)' "$T/opt-in" > "$store.release-tags.json"
expect refused "removing required evidence cannot downgrade a report" "policy changed" check full clean
finish 83
