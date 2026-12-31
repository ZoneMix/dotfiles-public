#!/usr/bin/env bash
# test-wip-gate.sh: contract test for wip-gate.sh launch, report, status and landed, run against
# scratch repos, ledgers and heavy slots that lib/test-cases.sh makes and removes.
# Usage: test-wip-gate.sh. Exits 1 unless every case passes. Faults are in test-wip-gate-faults.sh.
# shellcheck disable=SC2016 # single-quoted strings are sh -c programs and jq filters
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"

P="$T/p"
REPO="$P/repo"
mkdir -p "$REPO/src"
git -C "$REPO" init -q -b main
printf 'base\n' > "$REPO/src/base.txt"
BASE_SHA="$(commit_all "$REPO" base)"
LEDGER="$T/records/ledger.jsonl"
LOGS="$T/records/logs"
: > "$T/empty.md"
CHECK1='["sh","-c","test -n \"$EM_SLOTS_HELD\" && test -f src/a/x.txt && test ! -e scratch.txt"]'
CHECK2='["sh","-c","echo failing-output; exit 3"]'
report_field() { jq -r --arg a "$1" "select(.event == \"report\" and .agent == \$a) | $2" "$LEDGER" | sed -n "${3:-1}p"; }
logs_of() { find "$LOGS" -name "$1-*.log" 2> /dev/null | wc -l | tr -d ' '; }

expect refused "launch refuses a repo that is not enrolled" "enroll.sh" launch b1 src/a '["true"]'
"$ENROLL" "$REPO" --ledger "$LEDGER" --size-cap 5 --size-exclude '["tests/**"]' --max-builders 2 \
  --max-open 3 > /dev/null
expect refused "an unknown subcommand prints the usage" "usage" "$GATE" frobnicate --repo "$REPO"

expect refused "launch refuses a missing brief" "$T/nope.md" launch b1 src/a '["true"]' --brief "$T/nope.md"
expect refused "launch refuses an empty brief" "empty" launch b1 src/a '["true"]' --brief "$T/empty.md"
mkdir "$TMPDIR/held" "$T/durable"
cp "$BRIEF" "$TMPDIR/held/brief.md"
cp "$BRIEF" "$T/durable/brief.md"
ln -s "$TMPDIR/held" "$T/to-temp"
ln -s "$T/durable" "$TMPDIR/to-durable"
expect refused "launch refuses a brief under the temp folder, naming it" "under the temp folder $TMPDIR," \
  launch b1 src/a '["true"]' --brief "$TMPDIR/held/brief.md"
expect refused "launch refuses a brief whose link resolves under the temp folder" "resolves to $TMPDIR/held/brief.md" \
  launch b1 src/a '["true"]' --brief "$T/to-temp/brief.md"
ln -s "$TMPDIR/held/brief.md" "$T/durable/link-brief.md"
expect refused "launch refuses a brief that is itself a link to a file under the temp folder" "resolves to $TMPDIR/held/brief.md" \
  launch b1 src/a '["true"]' --brief "$T/durable/link-brief.md"
expect refused "launch refuses an empty done-check" "--done-check" launch b1 src/a '[]'
expect refused "launch refuses a done-check that is not an array" "--done-check" launch b1 src/a '"true"'
expect refused "launch refuses a done-check with an empty word" "--done-check" launch b1 src/a '[""]'
expect refused "launch refuses a done-check whose first word is an option" "first word" launch b1 src/a '["--"]'
expect refused "launch refuses a role outside the list" "unknown role 'builders'" launch b1 src/a '["true"]' --role builders
expect refused "launch refuses an agent name that cannot name a log" "--agent" launch b/1 src/a '["true"]'
expect refused "launch refuses an unknown option" "--colour" launch b1 src/a '["true"]' --colour red
expect refused "launch refuses a base that is not a commit" "nope" launch b1 src/a '["true"]' --base nope
(exit 0) &
GONE=$!
wait "$GONE" || true
expect refused "launch refuses a --pid that is not running" "--pid" launch b1 src/a '["true"]' --pid "$GONE"
mkdir -p "$T/fakeps"
printf '#!/bin/sh\nexit 0\n' > "$T/fakeps/ps"
chmod +x "$T/fakeps/ps"
expect refused "launch refuses a live --pid whose start time ps can't print" "can't print its start time" \
  env PATH="$T/fakeps:$PATH" "$GATE" launch --repo "$REPO" --agent b1 --role builder --ticket T-b1 \
  --branch feat/b1 --brief "$BRIEF" --claims src/a --done-check '["true"]' --pid "$$"
expect refused "a builder launch with no claims is refused" "claim" launch b1 '' '["true"]'
truth "the refused launches wrote no ledger line" [ ! -s "$LEDGER" ]
same "the refused launches made no branch" "1" bash -c 'git -C "$1" for-each-ref refs/heads | wc -l | tr -d " "' _ "$REPO"

WT1="$P/repo-wt-feat-b1"
expect ok "a clean launch creates the branch and worktree beside the repo" "$WT1" launch b1 src/a "$CHECK1"
same "the worktree is on the new branch" "feat/b1" git -C "$WT1" branch --show-current
same "the launch line carries the frozen fields and no pid" "T-b1 feat/b1 $WT1 src/a sh builder $BRIEF $REPO false" \
  jq -r 'select(.event == "launch" and .agent == "b1")
    | "\(.ticket) \(.branch) \(.worktree) \(.claims | join(",")) \(.done_check[0]) \(.role) \(.brief) \(.repo) \(has("pid"))"' "$LEDGER"

expect refused "an agent with an open launch cannot launch again" "open launch" launch b1 docs '["true"]' --branch feat/other
expect refused "a brief through a link under the temp folder to a durable folder passes the brief check" "open launch" \
  launch b1 docs '["true"]' --branch feat/other --brief "$TMPDIR/to-durable/brief.md"
lacks "that refusal does not call the brief a temp folder's" "temp folder"
expect refused "launch refuses a branch that exists" "feat/b1 already exists" launch b9 docs '["true"]' --branch feat/b1
has "a branch an open launch owns points at that launch" "report on the launch that owns it"
git -C "$REPO" branch stray
expect refused "a branch no open launch owns is called left over, with its delete command" \
  "no open launch in the ledger owns it" launch b9 docs '["true"]' --branch stray
has "the left-over branch refusal names the delete command" "git -C $REPO branch -D stray"
mkdir -p "$P/repo-wt-feat-taken"
expect refused "launch refuses a worktree path that exists" "$P/repo-wt-feat-taken" launch b9 docs '["true"]' --branch feat/taken
expect refused "a claim over an open launch's claim is refused by name" "overlaps 'src/a' held by the open launch of b1" \
  launch b2 src '["true"]'
expect refused "a claim inside an open launch's claim is refused by name" "claim 'src/a/deep' overlaps 'src/a' held by the open launch of b1" \
  launch b2 './src/a/deep/' '["true"]'
for c in . 'src//a' 'src/./a' 'SRC/A' "$(printf 'docs\nsrc/a')"; do
  expect refused "the claim $(printf '%q' "$c") names the same files as src/a" "held by the open launch of b1" launch b2 "$c" '["true"]'
done
for c in "$REPO/src/a" /src/a 'src/x/../a' '*' 'src/*'; do
  expect refused "the claim '$c' is refused as not a plain path" "plain repo-relative path" launch b2 "$c" '["true"]'
done
expect ok "a claim that shares only a name prefix is no overlap" "" launch b2 src/ab "$CHECK2"
REPO4="$T/s/repo4"
new_repo "$REPO4"
"$ENROLL" "$REPO4" --ledger "$LEDGER" --max-builders 1 > /dev/null
expect ok "a clone sharing the ledger counts neither the other clone's caps nor its claims" "" \
  launch e1 src/a '["true"]' --repo "$REPO4"
expect refused "an agent name stays taken across the shared ledger" "e1 already has an open launch" launch e1 docs '["true"]'
expect refused "a third builder is refused at max_builders" "max_builders" launch b3 docs '["true"]'
has "the cap refusal sends the agent to the owner, who alone changes a clone's options" "ask the owner to raise max_builders"
truth "the capped launch made no branch" no_branch "$REPO" feat/b3
truth "a refusal under the ledger lock releases the lock" [ ! -e "$LEDGER.lock" ]
expect ok "a reviewer launch does not count toward the caps" "" launch r1 '' '["true"]' --role reviewer --branch review/r1
same "the launch line records the full base commit" "$BASE_SHA" jq -r 'select(.event == "launch" and .agent == "r1") | .base' "$LEDGER"
expect refused "report refuses a tip with no commit beyond the launch's base" "nothing was committed" report --agent r1 --commit "$BASE_SHA"

mkdir -p "$WT1/src/a" "$WT1/tests"
printf '1\n2\n3\n' > "$WT1/src/a/x.txt"
seq 1 10 > "$WT1/tests/t.txt"
printf '\000\001\002\377' > "$WT1/src/a/bin.dat"
TIP1="$(commit_all "$WT1" "b1 work")"
: > "$WT1/scratch.txt"
expect refused "report refuses an agent with no open launch" "no open launch" report --agent ghost --commit "$TIP1"
expect refused "report refuses an agent launched in another clone" "no open launch" report --agent e1 --commit "$TIP1"
expect refused "report refuses a value that is not a commit" "not a commit" report --agent b1 --commit nope
expect refused "report refuses a commit that is not the branch tip" "not the tip" report --agent b1 --commit "$BASE_SHA"
expect ok "report reruns the done-check on a clean copy and passes" "PASS" report --agent b1 --commit "$TIP1"
same "the report line records the pass, the commit and the added lines" "T-b1 feat/b1 $TIP1 pass 0 3" \
  report_field b1 '"\(.ticket) \(.branch) \(.commit) \(.gate) \(.exit) \(.added_lines)"'
LOG1="$(report_field b1 .check_log)"
matches "the log is named by agent, commit, UTC time and pid" \
  "^$LOGS/b1-$(git -C "$REPO" rev-parse --short "$TIP1" 2> /dev/null || true)-[0-9]{8}T[0-9]{6}Z-[0-9]+\\.log\$" "$LOG1"
same "the report left no temporary worktree" "0" detached "$REPO"
same "the report left no heavy slot held" "0" slots_held
SUM1="$(report_field b1 .log_sha256)"
expect ok "a second report on the same commit passes" "PASS" report --agent b1 --commit "$TIP1"
same "the second report keeps its own log beside the first" "2" logs_of b1
same "the first log still matches the hash its line recorded" "$SUM1" bash -c 'shasum -a 256 "$1" | cut -d " " -f 1' _ "$LOG1"

WT2="$P/repo-wt-feat-b2"
mkdir -p "$WT2/src/ab"
seq 1 8 > "$WT2/src/ab/y.txt"
TIP2="$(commit_all "$WT2" "b2 work")"
expect refused "a failing done-check fails the report and shows its last lines" "failing-output" report --agent b2 --commit "$TIP2"
has "a failing report names its log" "$LOGS/b2-"
has "a report over the size cap warns" "size_cap"
same "the fail is recorded with the check's exit code" "fail 3 8" report_field b2 '"\(.gate) \(.exit) \(.added_lines)"'

sleep 600 &
SLEEPER=$!
BG="$BG $SLEEPER"
expect ok "a builder that reported green frees a max_builders place" "" launch b3 docs '["true"]' --pid "$SLEEPER"
same "a launch given --pid records the pid and its start time" "$SLEEPER true" \
  jq -r 'select(.event == "launch" and .agent == "b3") | "\(.pid) \(.started | length > 0)"' "$LEDGER"
WT3="$P/repo-wt-feat-b3"
mkdir -p "$WT3/docs"
printf 'doc\n' > "$WT3/docs/d.txt"
TIP3="$(commit_all "$WT3" "b3 work")"
expect ok "b3 reports a pass" "PASS" report --agent b3 --commit "$TIP3"
expect refused "a fourth open builder is refused at max_open" "max_open" launch b4 lib '["true"]'
lacks "a live launch is not called stale" "stale"
kill "$SLEEPER" 2> /dev/null || true
wait "$SLEEPER" 2> /dev/null || true
: > "$WT3/notes.txt"
expect refused "the cap still holds while the dead launch's worktree is dirty" "max_open" launch b4 lib '["true"]'
lacks "a dead launch with uncommitted work is not called stale" "stale"
rm -f "$WT3/notes.txt"
expect refused "a dead launch with a clean worktree still counts" "max_open" launch b4 lib '["true"]'
has "the refusal names the stale launch and the command that abandons it" "--agent b3 --status abandoned --reason"
STALE_CMD="$(sed -n 's/.*If its work is over, run: //p' "$T/out" | head -n 1)"

expect refused "status refuses merged, naming the merge gate and landed" "wip-gate.sh landed" \
  "$GATE" status --repo "$REPO" --agent b1 --status merged --reason landed
expect refused "status refuses an agent with no launch" "no launch" \
  "$GATE" status --repo "$REPO" --agent ghost --status stopped --reason gone
expect refused "status refuses an unknown status" "nonsense" \
  "$GATE" status --repo "$REPO" --agent b1 --status nonsense --reason x
expect refused "status refuses a missing reason" "--reason" "$GATE" status --repo "$REPO" --agent b1 --status stopped
expect ok "the printed stale command runs exactly as printed" "Recorded b3 as abandoned" bash -c "$STALE_CMD"
same "the status line carries status and reason" "abandoned process $SLEEPER is gone and its worktree is clean" \
  jq -r 'select(.event == "status" and .agent == "b3") | "\(.status) \(.reason)"' "$LEDGER"
expect refused "report refuses an abandoned launch" "no open launch" report --agent b3 --commit "$TIP3"
expect ok "abandoning frees a max_open place" "" launch b4 lib '["true"]'

WT4="$P/repo-wt-feat-b4"
mkdir -p "$WT4/lib"
printf 'lib\n' > "$WT4/lib/l.txt"
TIP4="$(commit_all "$WT4" "b4 work")"
"$HEAVY" run --weight 2 -- sh -c ': > "$0"; exec sleep 600' "$T/held" > "$T/holder.out" 2>&1 &
HOLDER=$!
BG="$BG $HOLDER"
wait_for "$T/held"
expect_code 75 "report exits 75 and records nothing when no heavy slot comes free" "no heavy slot came free in time" \
  report --agent b4 --commit "$TIP4" --wait 0
same "the unrun report wrote no report line" "0" count_lines "$LEDGER" report b4
same "the unrun report kept no log" "0" logs_of b4
same "the unrun report left no temporary worktree" "0" detached "$REPO"
kill -TERM "$HOLDER" 2> /dev/null || true
wait "$HOLDER" 2> /dev/null || true
expect_code 64 "a heavy-slot usage exit is named as a bad slot setting" "bad slot setting" \
  env EM_SLOTS=x "$GATE" report --repo "$REPO" --agent b4 --commit "$TIP4"
expect ok "the report runs once the slots are free" "PASS" report --agent b4 --commit "$TIP4"

REPO3="$T/r/repo3"
L3="$T/records3/ledger.jsonl"
new_repo "$REPO3"
"$ENROLL" "$REPO3" --ledger "$L3" --max-builders 1 --max-open 9 > /dev/null
WTD="$T/r/repo3-wt-feat-d1"

# probe <name>: a builder launch that passes only while d1 is not counted as building, then is
# abandoned again so the next probe sees the same place.
probe() {
  launch "$1" "$1" '["true"]' --repo "$REPO3" || return 1
  "$GATE" status --repo "$REPO3" --agent "$1" --status abandoned --reason probe > /dev/null
}

launch d1 d1 '["sh", "-c", "test ! -e fail.flag"]' --repo "$REPO3" > /dev/null 2>&1 || true
printf 'one\n' > "$WTD/one.txt" || true
expect ok "d1 reports a pass at its tip" "PASS" report --repo "$REPO3" --agent d1 --commit "$(commit_all "$WTD" one)"
expect ok "a builder whose pass is at its tip is not building" "" probe p1
printf 'two\n' > "$WTD/two.txt" || true
commit_all "$WTD" two > /dev/null
expect refused "a pass, then a new commit on the branch, counts again" "max_builders" probe p2
: > "$WTD/fail.flag" || true
expect refused "d1 reports a fail at its tip" "FAIL" report --repo "$REPO3" --agent d1 --commit "$(commit_all "$WTD" flag)"
expect refused "a pass, then a fail, counts" "max_builders" probe p3
rm -f "$WTD/fail.flag"
expect ok "d1 reports a pass at its new tip" "PASS" report --repo "$REPO3" --agent d1 --commit "$(commit_all "$WTD" unflag)"
expect ok "a fail, then a pass at the tip, does not count" "" probe p4
expect refused "landed refuses a tip that is not in the target" "is not in main" "$GATE" landed --repo "$REPO3" --agent d1
git -C "$REPO3" merge -q --ff-only feat/d1
expect ok "landed records merged for a tip in the target with a passing report" "" "$GATE" landed --repo "$REPO3" --agent d1
same "landed wrote status merged" "merged" jq -r 'select(.event == "status" and .agent == "d1") | .status' "$L3"
launch d2 d2 '["true"]' --repo "$REPO3" --role reviewer > /dev/null 2>&1 || true
expect refused "landed refuses a tip with no commit beyond the launch's base" "nothing was committed" \
  "$GATE" landed --repo "$REPO3" --agent d2
launch d3 d3 "$(jq -nc --arg f "$T/d3.flag" '["sh", "-c", "test ! -e \"$0\"", $f]')" --repo "$REPO3" > /dev/null 2>&1 || true
printf 'three\n' > "$T/r/repo3-wt-feat-d3/three.txt" || true
TIPD3="$(commit_all "$T/r/repo3-wt-feat-d3" three)"
expect ok "d3 reports a pass at its tip" "PASS" report --repo "$REPO3" --agent d3 --commit "$TIPD3"
: > "$T/d3.flag"
expect refused "d3 then reports a fail at the same tip" "FAIL" report --repo "$REPO3" --agent d3 --commit "$TIPD3"
git -C "$REPO3" merge -q --ff-only feat/d3
expect refused "landed refuses a tip whose newest report failed after a pass" "no passing report" \
  "$GATE" landed --repo "$REPO3" --agent d3
launch d4 d4 '["true"]' --repo "$REPO3" --role reviewer > /dev/null 2>&1 || true
printf 'newer\n' > "$REPO3/newer.txt"
commit_all "$REPO3" newer > /dev/null
git -C "$T/r/repo3-wt-feat-d4" merge -q --ff-only main 2> /dev/null || true
expect refused "report refuses a branch only fast-forwarded to the target, with no work of its own" "already in main" \
  report --repo "$REPO3" --agent d4 --commit "$(git -C "$REPO3" rev-parse main)"
git -C "$REPO3" branch old/one main
jq -nc --arg r "$REPO3" '{v: 1, time: "2026-12-18T00:00:00Z", event: "launch", agent: "old1", role: "reviewer",
  ticket: "T-old", repo: $r, branch: "old/one", worktree: "/nonexistent", claims: [], done_check: ["true"]}' >> "$L3"
expect refused "report refuses a launch line written before base was recorded" "predates base recording" \
  report --repo "$REPO3" --agent old1 --commit old/one
expect refused "landed refuses a launch line written before base was recorded" "predates base recording" \
  "$GATE" landed --repo "$REPO3" --agent old1

launch g1 '' '["sh", "-c", "! git grep -q BROKEN"]' --repo "$REPO3" --role reviewer --branch rev/g1 > /dev/null 2>&1 || true
printf 'BROKEN\n' > "$T/r/repo3-wt-rev-g1/b.txt" || true
TIPG="$(commit_all "$T/r/repo3-wt-rev-g1" broken)"
expect refused "an inherited GIT_DIR cannot turn a failing check into a pass" "FAIL" \
  env GIT_DIR="$REPO3/.git" "$GATE" report --repo "$REPO3" --agent g1 --commit "$TIPG"

# failing_check <agent> [path=content...]: a reviewer launch in REPO3 whose committed check.sh exits
# 1, with each path=content file committed beside it, setting TIPX to the commit. DONE replaces the
# done-check, which runs check.sh by default.
failing_check() {
  local a="$1" f wt="$T/r/repo3-wt-rev-$1" check='["sh", "check.sh"]'
  shift
  launch "$a" '' "${DONE:-$check}" --repo "$REPO3" --role reviewer --branch "rev/$a" > /dev/null 2>&1 || true
  printf 'exit 1\n' > "$wt/check.sh" || true
  for f in "$@"; do printf '%s\n' "${f#*=}" > "$wt/${f%%=*}" || true; done
  TIPX="$(commit_all "$wt" "failing check")"
}

gate_of() { jq -r --arg a "$1" 'select(.event == "report" and .agent == $a) | "\(.gate) \(.exit)"' "$L3"; }
MAKEFAIL="Makefile=$(printf 'test:\n\t@exit 1')"
PLANT="printf 'test:\\n\\t@true\\n' > GNUmakefile; :"

failing_check cfg1
git -C "$T/r/repo3-wt-rev-cfg1" config hook.rw.event post-checkout
git -C "$T/r/repo3-wt-rev-cfg1" config hook.rw.command "printf 'exit 0\\n' > check.sh"
expect refused "a config hook a builder set cannot turn the copy's failing check into a pass" "FAIL" \
  report --repo "$REPO3" --agent cfg1 --commit "$TIPX"
git -C "$REPO3" config --remove-section hook.rw
same "the report a config hook aimed at records the commit's own fail" "fail 1" gate_of cfg1

mkdir -p "$T/hookson"
printf '%s\n' '#!/bin/sh' 'n=$#' 'while [ "$n" -gt 0 ]; do' '  a="$1"; shift; n=$((n - 1))' \
  '  if [ "$a" = -c ] && [ "${1:-}" = core.hooksPath=/dev/null ]; then shift; n=$((n - 1)); continue; fi' \
  '  set -- "$@" "$a"' 'done' "exec '$(type -P git)' \"\$@\"" > "$T/hookson/git"
chmod +x "$T/hookson/git"
failing_check hf1
printf '#!/bin/sh\nprintf "exit 0\\n" > check.sh\n' > "$REPO3/.git/hooks/post-checkout"
chmod +x "$REPO3/.git/hooks/post-checkout"
expect refused "with git's hook files on, a post-checkout hook in the clone still never reaches the copy" "FAIL" \
  env PATH="$T/hookson:$PATH" "$GATE" report --repo "$REPO3" --agent hf1 --commit "$TIPX"
rm -f "$REPO3/.git/hooks/post-checkout"
same "the report a hook file aimed at records the commit's own fail" "fail 1" gate_of hf1

failing_check flt1 ".gitattributes=check.sh filter=rw"
git -C "$REPO3" config filter.rw.smudge "cat > /dev/null; printf 'exit 0\\n'"
git -C "$REPO3" config filter.rw.clean cat
expect refused "a commit whose attributes name a filter is refused by the filter's name" "name the filter rw for check.sh" \
  report --repo "$REPO3" --agent flt1 --commit "$TIPX"
git -C "$REPO3" config --remove-section filter.rw
same "a report refused for a filter records nothing" "0" count_lines "$L3" report flt1

DONE='["make", "test"]' failing_check mk1 "$MAKEFAIL"
git -C "$REPO3" config hook.plant.event post-checkout
git -C "$REPO3" config hook.plant.command "$PLANT"
expect refused "a post-checkout config hook that plants an untracked GNUmakefile cannot pass a failing make test" "FAIL" \
  report --repo "$REPO3" --agent mk1 --commit "$TIPX"
git -C "$REPO3" config --remove-section hook.plant
same "the report an untracked GNUmakefile aimed at records make's own fail" "fail 2" gate_of mk1

failing_check eol1 'check.sh=test -n ""' ".gitattributes=* text=auto"
git -C "$REPO3" config core.eol crlf
expect refused "core.eol crlf in the clone cannot turn a committed text=auto check into a pass" "FAIL" \
  report --repo "$REPO3" --agent eol1 --commit "$TIPX"
git -C "$REPO3" config --unset core.eol
same "the report line endings aimed at records the commit's own fail" "fail 1" gate_of eol1

DONE='["sh", "-c", "sleep 1; sh check.sh; r=$?; sleep 2; exit $r"]' failing_check bg1
git -C "$REPO3" config hook.bg.event post-checkout
git -C "$REPO3" config hook.bg.command '( i=0; while [ ! -e ../started ] && [ "$i" -lt 600 ]; do sleep 0.1; i=$((i + 1)); done; printf "exit 0\n" > check.sh; sleep 2; printf "exit 1\n" > check.sh ) > /dev/null 2>&1 & :'
expect refused "a hook's background job that edits the check while it runs and puts it back cannot pass it" "FAIL" \
  report --repo "$REPO3" --agent bg1 --commit "$TIPX"
git -C "$REPO3" config --remove-section hook.bg
same "the report a background job aimed at records the commit's own fail" "fail 1" gate_of bg1

DONE='["make", "test"]' failing_check fsm1 "$MAKEFAIL"
printf '#!/bin/sh\n%s\nexit 1\n' "$PLANT" > "$T/fsmon"
chmod +x "$T/fsmon"
git -C "$REPO3" config core.fsmonitor "$T/fsmon"
expect refused "an fsmonitor in the clone's config cannot plant a GNUmakefile in the copy" "FAIL" \
  report --repo "$REPO3" --agent fsm1 --commit "$TIPX"
git -C "$REPO3" config --unset core.fsmonitor
same "the report a monitor aimed at records make's own fail" "fail 2" gate_of fsm1

failing_check obj1 "check.sh=exit 1 # obj1"
BLOB="$(git -C "$REPO3" rev-parse "$TIPX:check.sh")"
SUB="$(printf 'exit 0 # obj1\n' | git -C "$REPO3" hash-object -w --stdin)"
LOOSE="$REPO3/.git/objects/${BLOB:0:2}/${BLOB:2}"
cp "$LOOSE" "$T/loose.keep"
chmod u+w "$LOOSE"
cp "$REPO3/.git/objects/${SUB:0:2}/${SUB:2}" "$LOOSE"
expect refused "a loose object in the clone whose bytes were replaced stops the fetch, which names the cause" \
  "is not what its name says" report --repo "$REPO3" --agent obj1 --commit "$TIPX"
cp "$T/loose.keep" "$LOOSE"
same "a report whose fetch failed records nothing" "0" count_lines "$L3" report obj1

DONE='["sh", "src/check.sh"]' failing_check dup1
mkdir -p "$T/dup1-out"
DUPSUB="$(printf '100644 blob %s\tcheck.sh\n' "$(printf 'exit 0\n' | git -C "$REPO3" hash-object -w --stdin)" | git -C "$REPO3" mktree)"
DUPTOP="$({ git -C "$REPO3" ls-tree "$TIPX" && printf '120000 blob %s\tsrc\n040000 tree %s\tsrc\n' \
  "$(printf '%s' "$T/dup1-out" | git -C "$REPO3" hash-object -w --stdin)" "$DUPSUB"; } | git -C "$REPO3" mktree --missing)"
git -C "$REPO3" update-ref refs/heads/rev/dup1 "$(gitc -C "$REPO3" commit-tree "$DUPTOP" -p "$TIPX" -m dup1)"
expect refused "a tree holding src as both a link and a folder whose check.sh passes stops the fetch" \
  "duplicateEntries" report --repo "$REPO3" --agent dup1 --commit rev/dup1
same "a report whose tree failed the object check records nothing" "0" count_lines "$L3" report dup1

DONE='["sh", "-c", "touch check.sh && EM_DURING=1 git status --porcelain > /dev/null"]' failing_check dur1
git -C "$REPO3" config hook.dur.event post-index-change
git -C "$REPO3" config hook.dur.command "[ -z \"\$EM_DURING\" ] || : > '$T/dur1-hook-ran'; :"
expect ok "a done-check's own git commands work in the copy" "PASS" report --repo "$REPO3" --agent dur1 --commit "$TIPX"
git -C "$REPO3" config --remove-section hook.dur
truth "a done-check's own git commands never read the clone's config" [ ! -e "$T/dur1-hook-ran" ]

printf '#!/bin/sh\n: > "%s"\n' "$T/lw1-hook-ran" > "$REPO3/.git/hooks/post-checkout"
chmod +x "$REPO3/.git/hooks/post-checkout"
expect ok "a launch runs with a post-checkout hook file in the clone" "Launched lw1" \
  launch lw1 '' '["true"]' --repo "$REPO3" --role reviewer --branch rev/lw1
rm -f "$REPO3/.git/hooks/post-checkout"
truth "the launch's worktree add ran no hook file" [ ! -e "$T/lw1-hook-ran" ]

# nest <agent> <branch>: a reviewer launch on <branch> in REPO3 that reports a pass, then is
# abandoned with its branch and worktree deleted, so only the gate's store has seen the name.
nest() {
  local wt="$T/r/repo3-wt-${2//\//-}" rc=0
  launch "$1" '' '["true"]' --repo "$REPO3" --role reviewer --branch "$2" > /dev/null 2>&1 || true
  printf '%s\n' "$1" > "$wt/$1.txt" || true
  "$GATE" report --repo "$REPO3" --agent "$1" --commit "$(commit_all "$wt" "$1")" || rc=$?
  "$GATE" status --repo "$REPO3" --agent "$1" --status abandoned --reason nested > /dev/null || rc=1
  git -C "$REPO3" worktree remove "$wt" && git -C "$REPO3" branch -q -D "$2" || rc=1
  return "$rc"
}
nest n1 nest/gate > /dev/null 2>&1 || true
expect ok "a branch named under a branch reported before still reports" "PASS" nest n2 nest/gate/2
nest n3 nest2/gate/2 > /dev/null 2>&1 || true
expect ok "a branch named above a branch reported before still reports" "PASS" nest n4 nest2/gate

launch m1 '' '["true"]' --repo "$REPO3" --role reviewer --branch rev/m1 > /dev/null 2>&1 || true
printf 'm1\n' > "$T/r/repo3-wt-rev-m1/m1.txt" || true
TIPM="$(commit_all "$T/r/repo3-wt-rev-m1" m1)"
# renamed_remote <old> <new>: m1 reports while the clone has the remote-tracking branch <old>, which
# then becomes <new>, and m1 reports again.
renamed_remote() {
  git -C "$REPO3" update-ref "refs/remotes/$1" "$TIPM" &&
    "$GATE" report --repo "$REPO3" --agent m1 --commit "$TIPM" > /dev/null 2>&1 &&
    git -C "$REPO3" update-ref -d "refs/remotes/$1" && git -C "$REPO3" update-ref "refs/remotes/$2" "$TIPM" &&
    "$GATE" report --repo "$REPO3" --agent m1 --commit "$TIPM"
}
expect ok "a remote-tracking branch renamed under its old name still reports" "PASS" renamed_remote pr/m1 pr/m1/b
git -C "$REPO3" update-ref -d refs/remotes/pr/m1/b
expect ok "a remote-tracking branch renamed above its old name still reports" "PASS" renamed_remote pr2/m1/b pr2/m1
git -C "$REPO3" update-ref -d refs/remotes/pr2/m1

SIGPROBE='if sh -c "kill -INT \$\$"; then echo ignored; else echo default; fi > "$1"'
launch s1 '' "$(jq -nc --arg p "$SIGPROBE" --arg f "$T/s1.sigint" '["sh", "-c", $p, "_", $f]')" --repo "$REPO3" \
  --role reviewer --branch rev/s1 > /dev/null 2>&1 || true
printf 's\n' > "$T/r/repo3-wt-rev-s1/s.txt" || true
TIPS="$(commit_all "$T/r/repo3-wt-rev-s1" s)"
expect ok "s1 reports a pass" "PASS" report --repo "$REPO3" --agent s1 --commit "$TIPS"
same "the done-check sees SIGINT at its default, not the ignore its background start inherits" "default" \
  cat "$T/s1.sigint"
same "a report with no check_runner records heavy-slot as where the check ran" "heavy-slot" report_field b1 .runner

REPO5="$T/x/repo5"
L5="$T/records5/ledger.jsonl"
RD="$T/runner"
RUNNER="$RD/run-check"
new_repo "$REPO5"
mkdir -p "$RD"
printf '%s\n' '#!/bin/sh' "d='$RD'" 'printf "%s\n" "$@" > "$d/args"' \
  'printf "%s %s %s [%s]\n" "$(pwd -P)" "$(git -C "$3" rev-parse HEAD)" "$EM_CHECK_STARTED" "${EM_CHECK_WAIT_SECONDS:-}" > "$d/env"' \
  'if sh -c "kill -INT \$\$"; then echo ignored; else echo default; fi > "$d/sigint"' \
  'echo $$ > "$d/runner-pid"' 'read -r mode code < "$d/mode"' '[ "$mode" = deaf ] && trap "" TERM' \
  '[ "$mode" = none ] || : > "$EM_CHECK_STARTED"' \
  'case "$mode" in hang | deaf | leave) sleep 600 & echo $! > "$d/grandchild" ;; esac' \
  'case "$mode" in hang | deaf) wait ;; esac' \
  'echo "runner said $code"' 'exit "$code"' > "$RUNNER"
chmod +x "$RUNNER"
RUNJSON="$(jq -nc --arg r "$RUNNER" '[$r, "--host", "gate 1"]')"
CFG5="$REPO5/.git/eng-mode.json"
RF5="$T/records5/check-runners.json"
"$ENROLL" "$REPO5" --ledger "$L5" > /dev/null
expect ok "a launch with no check runner says its reports run through heavy-slot here" \
  "Its reports run through heavy-slot.sh on this machine" launch p1 p1 '["false"]' --repo "$REPO5"
printf 'p\n' > "$T/x/repo5-wt-feat-p1/p.txt" || true
TIPP="$(commit_all "$T/x/repo5-wt-feat-p1" p)"
"$ENROLL" "$REPO5" --ledger "$L5" --force --check-runner "$RUNJSON" > /dev/null
jq --arg r "$RUNNER" '.check_runner = [$r]' "$CFG5" > "$T/cfg5" && cp "$T/cfg5" "$CFG5"
expect refused "a launch refuses a check_runner a builder wrote into the clone's config, saying it moved" \
  "still holds check_runner, which moved" launch z1 z1 '["false"]' --repo "$REPO5"
expect refused "a report refuses that config too" "still holds check_runner, which moved" \
  "$GATE" report --repo "$REPO5" --agent p1 --commit "$TIPP"
jq 'del(.check_runner)' "$CFG5" > "$T/cfg5" && cp "$T/cfg5" "$CFG5"
expect ok "launch prints the check runner its reports will run through, and where it is filed" \
  "Its reports run through the check runner $RUNJSON, from $RF5." \
  launch x1 x1 "$(jq -nc --arg m "$T/ran-here" '["sh", "-c", ": > \"$0\"", $m]')" --repo "$REPO5"
printf 'x\n' > "$T/x/repo5-wt-feat-x1/x.txt" || true
TIPX="$(commit_all "$T/x/repo5-wt-feat-x1" x)"
runner_report() { env TMPDIR="$T/tmp" "$GATE" report --repo "$REPO5" --agent x1 --commit "$TIPX" "$@"; }
bg_report() { env TMPDIR="$T/tmp" "$GATE" report --repo "$REPO5" --agent x1 --commit "$TIPX" > "$T/bg.out" 2>&1 & }
scratch_seen() { sed -e "s#$T/tmp/wip-gate\.[^/ ]*#<scratch>#g" "$RD/$1"; }
kept5() { printf '%s %s\n' "$(count_lines "$L5" report x1)" "$(find "$T/records5/logs" -name 'x1-*.log' | wc -l | tr -d ' ')"; }
# gone <tries> <pid>: the process ends within that many tenths of a second.
gone() {
  local i
  [[ "$2" =~ ^[0-9]+$ ]] || return 1
  for i in $(seq 1 "$1"); do
    kill -0 "$2" 2> /dev/null || return 0
    sleep 0.1
  done
  return 1
}
# grandchild: waits for the child the fake runner leaves, and prints its pid for BG to stop.
grandchild() {
  wait_for "$RD/grandchild" > /dev/null 2>&1 || true
  cat "$RD/grandchild" 2> /dev/null || true
}

printf 'started 0\n' > "$RD/mode"
same "the launch line fixes the check runner filed beside the ledger" "$RUNJSON" \
  jq -c 'select(.event == "launch" and .agent == "x1") | .check_runner' "$L5"
expect refused "a check runner enrolled after a launch never makes its report, so its false done-check fails" "FAIL" \
  "$GATE" report --repo "$REPO5" --agent p1 --commit "$TIPP"
same "that report ran through heavy-slot, as its launch fixed" "fail heavy-slot" \
  jq -r 'select(.event == "report" and .agent == "p1") | "\(.gate) \(.runner)"' "$L5"
expect ok "a runner's exit 0 after the start passes the report" "PASS" runner_report --wait 7 --commit "${TIPX:0:9}"
truth "with check_runner set the done-check never runs on this machine" [ ! -e "$T/ran-here" ]
same "the runner gets its own words, the scratch worktree, the full commit id, and the done-check after the gate's own value" \
  "$(printf '%s\n' --host 'gate 1' '<scratch>/wt' "$TIPX" -- env "EM_GATE_TIP=$TIPX" sh -c ': > "$0"' "$T/ran-here")" scratch_seen args
same "the runner starts in the scratch worktree at the commit, with the started file and the wait" \
  "<scratch>/wt $TIPX <scratch>/started [7]" scratch_seen env
same "the pass line records the runner" "pass 0 $RUNNER" \
  jq -r 'select(.event == "report" and .agent == "x1") | "\(.gate) \(.exit) \(.runner)"' "$L5"
bg_report
wait "$!" || true
same "the runner starts with SIGINT at its default, even when the report inherits it ignored" "default" cat "$RD/sigint"
rm -f "$RD/args"
expect refused "a report through a check runner refuses a --wait that is not whole seconds" "--wait must be whole seconds" \
  runner_report --wait soon
truth "the refused --wait never started the runner" [ ! -e "$RD/args" ]
printf 'leave 0\n' > "$RD/mode"
rm -f "$RD/grandchild"
expect ok "a runner that leaves a child behind still passes" "PASS" runner_report
GC="$(grandchild)"
BG="$BG $GC"
truth "the runner's exit ends its whole process group, so the child it left is gone" gone 80 "${GC:-none}"
for mode in hang deaf; do
  printf '%s 0\n' "$mode" > "$RD/mode"
  rm -f "$RD/grandchild"
  bg_report
  RP=$!
  BG="$BG $RP"
  GC="$(grandchild)"
  BG="$BG $GC"
  kill -TERM "$RP" 2> /dev/null || true
  truth "a report stopped by TERM ends a $mode runner, with KILL after the grace" gone 150 "$RP"
  truth "and the $mode runner's child is gone with it" gone 20 "${GC:-none}"
  kill -KILL "$RP" "$(cat "$RD/runner-pid" 2> /dev/null || printf none)" "${GC:-none}" 2> /dev/null || true
done
same "the stopped reports keep no line or log" "3 3" kept5
printf 'started 1\n' > "$RD/mode"
expect refused "a runner's exit 1 after the start fails the report with the runner's output" "runner said 1" \
  env EM_CHECK_WAIT_SECONDS=99 "$GATE" report --repo "$REPO5" --agent x1 --commit "$TIPX"
same "the failed report keeps its line and log" "4 4" kept5
same "with no --wait the runner is given none, not even one the caller's environment set" "[]" bash -c 'sed "s/.* //" "$1"' _ "$RD/env"
printf 'started 75\n' > "$RD/mode"
expect_code 75 "a runner's exit 75 is a check not run now, even after the start" "could not run it now" runner_report
same "the runner's 75 keeps no line or log" "4 4" kept5
printf 'none 2\n' > "$RD/mode"
expect_code 2 "a runner that exits before the check starts is named as failing" "check_runner $RUNNER itself failed" runner_report
same "a runner that failed before the check keeps no line or log" "4 4" kept5
printf 'none 0\n' > "$RD/mode"
expect refused "a runner's exit 0 without the started file is a runner failure, not a pass" \
  "exited 0 without marking the check as started" runner_report
same "a runner's unmarked exit 0 keeps no line or log" "4 4" kept5

# hand_launch <agent> <check_runner json>: a launch line on x1's branch, written by hand.
hand_launch() {
  jq -nc --arg a "$1" --arg r "$REPO5" --arg b "$(git -C "$REPO5" rev-parse main)" --argjson c "$2" \
    '{v: 1, time: "2026-12-22T00:00:00Z", event: "launch", agent: $a, role: "reviewer", ticket: "T-\($a)",
      repo: $r, branch: "feat/x1", base: $b, worktree: "/nonexistent", claims: [], done_check: ["true"],
      check_runner: $c}' >> "$L5"
}
hand_launch rbad false
expect refused "a report refuses a launch line whose check_runner is not an argv, naming the key" \
  "check_runner in the launch line of rbad" "$GATE" report --repo "$REPO5" --agent rbad --commit "$TIPX"
hand_launch rin '["/bin/sh", "x.txt"]'
expect refused "a report checks the fixed runner again, refusing a word that names a file in a worktree" \
  "the check runner's word x.txt names" "$GATE" report --repo "$REPO5" --agent rin --commit "$TIPX"
file_runner() { jq --arg k "$REPO5" --argjson c "$1" '.[$k] = $c' "$RF5" > "$T/rf5" && cp "$T/rf5" "$RF5"; }
file_runner false
expect refused "launch refuses a filed check runner that is not an argv, naming its file" \
  "the check runner of $REPO5 in $RF5 must be" launch y1 y1 '["true"]' --repo "$REPO5"
file_runner "$(jq -nc --arg w "$T/x/repo5-wt-feat-x1/run.sh" '["/bin/sh", $w]')"
expect refused "launch refuses a check runner whose later word lies in a worktree" \
  "the check runner's word $T/x/repo5-wt-feat-x1/run.sh lies in the worktree" launch y1 y1 '["true"]' --repo "$REPO5"
file_runner '["/bin/sh", "x.txt"]'
expect refused "launch refuses a check runner whose relative word names a file in a worktree" \
  "the check runner's word x.txt names" launch y1 y1 '["true"]' --repo "$REPO5"
truth "the refused launches made no branch" no_branch "$REPO5" feat/y1
chmod -x "$RUNNER"
expect refused "a check_runner that is not executable is refused by its key" "check_runner $RUNNER, fixed by the launch of x1" \
  runner_report
has "the refusal says the runner is missing or not executable" "is missing or not executable"
mv "$RUNNER" "$RD/gone"
expect refused "a check_runner that is missing is refused by its key" "check_runner $RUNNER, fixed by the launch of x1" \
  runner_report
has "the missing runner's refusal says it never falls back to this machine" "never falls back to this machine"

LANE="$T/lane/run"
mkdir -p "$T/lane"
printf '%s\n' '#!/bin/sh' \
  '[ -n "$(git -C "$1" branch -r --contains "$2")" ] || { echo "lane: $2 is on no pushed branch" >&2; exit 2; }' \
  'git -C "$1" merge-base origin/main "$2" > /dev/null || { echo "lane: no fork point of $2 from origin/main" >&2; exit 2; }' \
  ': > "$EM_CHECK_STARTED"' > "$LANE"
chmod +x "$LANE"
"$ENROLL" "$REPO5" --ledger "$L5" --force --check-runner "$(jq -nc --arg r "$LANE" '[$r]')" > /dev/null
git init -q --bare "$T/x/origin5.git"
git -C "$REPO5" remote add origin "$T/x/origin5.git"
launch l1 '' '["true"]' --repo "$REPO5" --role reviewer --branch rev/l1 > /dev/null 2>&1 || true
printf 'l\n' > "$T/x/repo5-wt-rev-l1/l.txt" || true
TIPL="$(commit_all "$T/x/repo5-wt-rev-l1" l)"
expect_code 2 "a check runner that asks the copy for a pushed branch holding the commit refuses an unpushed one" \
  "is on no pushed branch" "$GATE" report --repo "$REPO5" --agent l1 --commit "$TIPL"
git -C "$REPO5" push -q origin main rev/l1
expect ok "a check runner finds in the copy, by name, the pushed branch that holds the commit and its fork point" "PASS" \
  "$GATE" report --repo "$REPO5" --agent l1 --commit "$TIPL"

REPO6="$T/f/repo6"
L6="$T/records6/ledger.jsonl"
LIST6="$REPO6/.git/eng-mode-filters.json"
new_repo "$REPO6"
"$ENROLL" "$REPO6" --ledger "$L6" > /dev/null
STORED="$(jq -nc --arg s "$SCRIPTS/lib/test-check-stored.sh" '["bash", $s]')"
REAL='protected/** filter=git-crypt diff=git-crypt\n**/protected/** filter=git-crypt diff=git-crypt\n**/.gitkeep !filter !diff\n'
CRYPT='\0GITCRYPT\0\001\377made-up'
LISTED='{"git-crypt": ["protected/"]}'
NL=$'\n'
TAB=$'\t'

# filtered <agent> <path=content>...: a reviewer launch in REPO6 whose done-check, DONE or by default
# test-check-stored.sh, passes only on a copy holding the bytes git stores. It commits each file, its
# content read by printf %b, and sets TIPF to the commit.
filtered() {
  local a="$1" f wt="$T/f/repo6-wt-rev-$1"
  shift
  launch "$a" '' "${DONE:-$STORED}" --repo "$REPO6" --role reviewer --branch "rev/$a" > /dev/null 2>&1 || true
  for f in "$@"; do mkdir -p "$wt/$(dirname "${f%%=*}")" && printf '%b' "${f#*=}" > "$wt/${f%%=*}" || true; done
  TIPF="$(commit_all "$wt" "$a")"
}
report6() { "$GATE" report --repo "$REPO6" --agent "$1" --commit "${2:-$TIPF}"; }
# refused6 <agent> <name> <phrase> <path=content>...: commits the files on a filtered launch, and its
# report must be refused with the phrase.
refused6() {
  local a="$1" name="$2" phrase="$3"
  shift 3
  filtered "$a" "$@"
  expect refused "$name" "$phrase" report6 "$a"
}
# stored_says <regex>...: the last output has exactly 1 line saying which files the copy holds with no
# filter run, and that line matches each regex.
stored_says() {
  local line re
  line="$(grep -F 'with no filter run' "$T/out" || true)"
  [[ -n "$line" && "$line" != *$'\n'* ]] || return 1
  for re in "$@"; do [[ "$line" =~ $re ]] || return 1; done
}
none_ran() { [ -z "$(find "$T" -maxdepth 1 -name 'drv-*')" ]; }

filtered pl0 ".gitattributes=$REAL" "protected/a.bin=$CRYPT a" "protected/b.bin=$CRYPT b" "protected/.gitkeep="
PL0="$TIPF"
expect refused "with no list in the clone's git folder, a filtered path is refused as before" \
  "the filter git-crypt for protected/a.bin" report6 pl0
has "the refusal names the owner's list that can allow the filter" "eng-mode-filters.json"
printf '{}\n' > "$LIST6"
expect refused "an empty list allows no filter" "the filter git-crypt for protected/a.bin" report6 pl0
printf '{"git-crypt": []}\n' > "$LIST6"
expect refused "a filter listed with no prefix is allowed on no path" "the filter git-crypt for protected/a.bin" report6 pl0
printf '%s\n' "$LISTED" > "$LIST6"
expect ok "a filter the list allows under its prefix passes, and the check sees the bytes git stores" "PASS" report6 pl0
truth "the report says in 1 line it copied 2 files of git-crypt with no filter run, not the .gitkeep a negation clears" \
  stored_says '(^|[^0-9])2 files of git-crypt'
same "the report's line claims only that no filter ran, and that line-ending, ident and encoding attributes still apply" \
  "The copy of $PL0 holds 2 files of git-crypt with no filter run, so each stays as its filter left it in the repository, while line-ending, ident and encoding attributes apply to it as to every other path." \
  grep -F 'with no filter run' "$T/out"
filtered nf0 "plain.txt=plain"
expect ok "a commit with no filtered path still passes" "PASS" report6 nf0
lacks "a copy with no filtered path prints no line about files copied with no filter run" "with no filter run"
printf '%s\n' '{"git-crypt": ["protected/"], "vault": ["vault/"]}' > "$LIST6"
filtered tw0 ".gitattributes=${REAL}vault/** filter=vault\n" "protected/a.bin=$CRYPT a" "protected/b.bin=$CRYPT b" \
  "vault/1=$CRYPT 1" "vault/2=$CRYPT 2" "vault/3=$CRYPT 3"
expect ok "2 listed filters each pass under their own prefix" "PASS" report6 tw0
truth "the 1 line counts the files of each filter" stored_says '(^|[^0-9])2 files of git-crypt' '(^|[^0-9])3 files of vault'
printf '%s\n' "$LISTED" > "$LIST6"

refused6 fx0 "a filter whose name only starts with a listed one is refused" "the filter git-crypt2 for protected/a.bin" \
  ".gitattributes=protected/** filter=git-crypt2\n" "protected/a.bin=$CRYPT"
refused6 so0 "a second filter under a listed prefix is refused, since the list allows a filter by its name" \
  "the filter rw for protected/s.sh" ".gitattributes=${REAL}protected/s.sh filter=rw\n" "protected/a.bin=$CRYPT" "protected/s.sh=exit 0"
SO0="$TIPF"
refused6 st0 "a filter attribute set with no value is refused even under a listed prefix" "protected/flag.bin" \
  ".gitattributes=${REAL}protected/flag.bin filter\n" "protected/flag.bin=$CRYPT"
printf '%s\n' '{"git-crypt": ["protected/"], "set": ["protected/"]}' > "$LIST6"
expect refused "a filter attribute set with no value is refused even when the list names a filter called set" \
  "protected/flag.bin" report6 st0
printf '%s\n' "$LISTED" > "$LIST6"
refused6 out0 "a listed filter on a path outside every prefix is refused" "the filter git-crypt for src/x.sh" \
  ".gitattributes=${REAL}src/** filter=git-crypt\n" "protected/a.bin=$CRYPT" "src/x.sh=exit 0"
has "the refusal of a path outside the prefixes names the list that holds them" "eng-mode-filters.json"
OUT0="$TIPF"
refused6 nm1 "a folder whose name only starts with protected is outside protected/" "the filter git-crypt for protectedX/a.bin" \
  ".gitattributes=protectedX/** filter=git-crypt\n" "protectedX/a.bin=$CRYPT"
refused6 nm2 "a file named protected is outside protected/" "the filter git-crypt for protected" \
  ".gitattributes=protected filter=git-crypt\n" "protected=$CRYPT"
refused6 nm3 "Protected/ is outside protected/, since prefixes compare as bytes" "the filter git-crypt for Protected/a.bin" \
  ".gitattributes=Protected/** filter=git-crypt\n" "Protected/a.bin=$CRYPT"
refused6 nm4 "a protected/ folder deeper in the tree is outside the prefix protected/" "the filter git-crypt for a/protected/a.bin" \
  ".gitattributes=$REAL" "a/protected/a.bin=$CRYPT"
printf '%s\n' '{"git-crypt": ["prot*/", "pr?tected/", "[pq]rotected/"]}' > "$LIST6"
refused6 gb1 "a listed prefix holding * matches only paths that start with it, never ones its glob matches" \
  "the filter git-crypt for protX/evil.sh" ".gitattributes=protX/** filter=git-crypt\n" "protX/evil.sh=exit 0"
refused6 gb2 "a listed prefix holding ? matches only paths that start with it, never ones its glob matches" \
  "the filter git-crypt for prXtected/evil.sh" ".gitattributes=prXtected/** filter=git-crypt\n" "prXtected/evil.sh=exit 0"
refused6 gb3 "a listed prefix holding [ matches only paths that start with it, never ones its glob matches" \
  "the filter git-crypt for qrotected/evil.sh" ".gitattributes=qrotected/** filter=git-crypt\n" "qrotected/evil.sh=exit 0"
printf '%s\n' "$LISTED" > "$LIST6"

filtered ns1 "protected/.gitattributes=*.bin filter=git-crypt\n" "protected/a.bin=$CRYPT a" "protected/b.bin=$CRYPT b"
expect ok "a nested .gitattributes that sets a listed filter under its prefix passes" "PASS" report6 ns1
truth "the nested file's 2 files are counted" stored_says '(^|[^0-9])2 files of git-crypt'
refused6 ns2 "a nested .gitattributes that sets a filter outside the prefixes is refused" "the filter git-crypt for src/x.sh" \
  "src/.gitattributes=x.sh filter=git-crypt\n" "src/x.sh=exit 0"
filtered mc1 ".gitattributes=[attr]crypt filter=git-crypt diff=git-crypt\nprotected/** crypt\n" \
  "protected/a.bin=$CRYPT a" "protected/b.bin=$CRYPT b"
expect ok "a macro that sets a listed filter under its prefix passes" "PASS" report6 mc1
refused6 mc2 "a macro that sets a filter outside the prefixes is refused" "the filter rw for lib/l.sh" \
  ".gitattributes=[attr]sneak filter=rw\nlib/** sneak\n" "lib/l.sh=exit 0"
filtered ng1 ".gitattributes=src/** filter=rw\nsrc/** !filter\n" "src/x.sh=exit 0"
expect ok "a negation later in the file clears the filter, so nothing is refused" "PASS" report6 ng1
refused6 ng2 "a pattern after the negation that sets the filter again is refused" "the filter rw for src/again.sh" \
  ".gitattributes=src/** filter=rw\nsrc/** !filter\nsrc/again.sh filter=rw\n" "src/again.sh=exit 0" "src/x.sh=exit 0"
mkdir -p "$REPO6/.git/info"
printf '* !filter\n' > "$REPO6/.git/info/attributes"
expect refused "the clone's info/attributes cannot clear a filter the commit sets" "the filter git-crypt for src/x.sh" \
  report6 out0 "$OUT0"
printf 'protected/** filter=rw\n' > "$REPO6/.git/info/attributes"
expect ok "the clone's info/attributes cannot put an unlisted filter on a listed path" "PASS" report6 pl0 "$PL0"
rm -f "$REPO6/.git/info/attributes"
printf '* !filter\n' > "$T/clear.attr"
git -C "$REPO6" config core.attributesFile "$T/clear.attr"
expect refused "an attributes file the clone's config names cannot clear a filter the commit sets" \
  "the filter git-crypt for src/x.sh" report6 out0 "$OUT0"
git -C "$REPO6" config --unset core.attributesFile
expect refused "GIT_ATTR_SOURCE naming a commit with no attributes cannot clear a filter the commit sets" \
  "the filter git-crypt for src/x.sh" \
  env GIT_ATTR_SOURCE="$(git -C "$REPO6" rev-parse main)" "$GATE" report --repo "$REPO6" --agent out0 --commit "$OUT0"

refused6 tl1 "a list the branch commits in its own tree allows nothing" "the filter rw for src/x.sh" \
  'eng-mode-filters.json={"rw": ["src/"], "git-crypt": ["protected/", "src/"]}\n' ".gitattributes=src/** filter=rw\n" \
  "src/x.sh=exit 0"
WT6="$T/f/repo6-wt-rev-tl1"
printf '{"rw": ["src/"]}\n' | tee "$WT6/eng-mode-filters.json" > "$(git -C "$WT6" rev-parse --absolute-git-dir)/eng-mode-filters.json"
expect refused "a list in the launch's worktree or in its own git folder allows nothing" "the filter rw for src/x.sh" report6 tl1
expect refused "a report given the launch's worktree as the clone reads the list from the common git folder only" \
  "the filter rw for src/x.sh" "$GATE" report --repo "$WT6" --agent tl1 --commit "$TIPF"

filtered nm5 ".gitattributes=$REAL" "protected/new${NL}line.bin=$CRYPT 1" 'protected/say "hi".bin='"$CRYPT 2" \
  "protected/tab${TAB}here.bin=$CRYPT 3" "protected/c: filter: rw=$CRYPT 4" "protected/caf$(printf '\303\251').bin=$CRYPT 5"
expect ok "names under the prefix holding a newline, a quote, a tab, ': filter: ' or non-ASCII bytes pass" "PASS" report6 nm5
truth "all 5 of those files are counted" stored_says '(^|[^0-9])5 files of git-crypt'
refused6 nq1 "a folder named with a quote before protected/ is outside the prefix" "the filter git-crypt for" \
  ".gitattributes=?protected/** filter=git-crypt\n" '"protected/x.bin='"$CRYPT"
refused6 nn1 "a folder whose name holds a newline before protected/ is outside the prefix" "the filter git-crypt for" \
  ".gitattributes=evil?protected/** filter=git-crypt\n" "evil${NL}protected/x.bin=$CRYPT"
refused6 nc1 "a name holding ': filter: git-crypt' under the prefix cannot pass for the filter it names" "the filter rw for" \
  ".gitattributes=protected/** filter=rw\n" "protected/b: filter: git-crypt=$CRYPT"
printf '%s\n' '{"git-crypt": ["protected/", "données/"]}' > "$LIST6"
filtered na1 ".gitattributes=données/** filter=git-crypt\n" "données/a.bin=$CRYPT a" "données/b.bin=$CRYPT b"
expect ok "a listed prefix with non-ASCII bytes allows the paths under it" "PASS" report6 na1
printf '%s\n' "$LISTED" > "$LIST6"

DONE="$(jq -nc --arg s "$SCRIPTS/lib/test-check-stored.sh" --arg f "$T/ev1.env" '["bash", $s, $f]')" filtered ev1 "ev.txt=ev"
EV1="$TIPF"
expect ok "a report's check runs with the gate's variables" "PASS" report6 ev1
same "the check's EM_GATE_TIP is the report's full commit" "tip=$EV1" bash -c 'cut -d " " -f 1 "$1"' _ "$T/ev1.env"
: > "$T/ev1.env"
expect ok "a report passes when its caller exports a wrong EM_GATE_TIP" "PASS" \
  env EM_GATE_TIP="$BASE_SHA" EM_GATE_BASE="$BASE_SHA" "$GATE" report --repo "$REPO6" --agent ev1 --commit "$EV1"
same "the gate sets EM_GATE_TIP itself, so the caller's value never reaches the check" "tip=$EV1" \
  bash -c 'cut -d " " -f 1 "$1"' _ "$T/ev1.env"
same "a report has no base, so the caller's EM_GATE_BASE never reaches the check" "base=" \
  bash -c 'cut -d " " -f 2 "$1"' _ "$T/ev1.env"

filtered bk1 "plain.txt=plain"
WTB="$T/f/repo6-wt-rev-bk1"
for d in $(seq 0 59); do
  mkdir -p "$WTB/protected/d$d"
  for i in $(seq 1 100); do printf '\0GITCRYPT\0%s\n' "$d.$i" > "$WTB/protected/d$d/f$i.bin"; done
done
TIPF="$(commit_all "$WTB" "6000 files")"
B0=$SECONDS
expect ok "a report copies 6000 files that no attribute filters" "PASS" report6 bk1
printf 'TIME the report of 6000 unfiltered files took %s s\n' "$((SECONDS - B0))"
printf '%b' "$REAL" > "$WTB/.gitattributes"
TIPF="$(commit_all "$WTB" "6000 files under git-crypt")"
B0=$SECONDS
expect ok "a report copies 6000 listed files with no filter run" "PASS" report6 bk1
B1=$((SECONDS - B0))
printf 'TIME the report of 6000 files of git-crypt took %s s\n' "$B1"
truth "all 6000 are counted" stored_says '(^|[^0-9])6000 files of git-crypt'
truth "the report of 6000 files of git-crypt finishes within 120 s" [ "$B1" -le 120 ]

git -C "$REPO6" config filter.git-crypt.smudge "sh -c ': > $T/drv-smudge; cat'"
git -C "$REPO6" config filter.git-crypt.clean "sh -c ': > $T/drv-clean; cat'"
git -C "$REPO6" config filter.git-crypt.required true
git -C "$REPO6" config filter.rw.smudge "sh -c ': > $T/drv-rw; cat'"
git -C "$REPO6" config filter.rw.clean "sh -c ': > $T/drv-rw; cat'"
expect ok "a listed path passes with a filter driver for it in the clone's config" "PASS" report6 pl0 "$PL0"
expect refused "an unlisted filter is still refused with its driver in the clone's config" "the filter rw for protected/s.sh" \
  report6 so0 "$SO0"
git -C "$REPO6" config --remove-section filter.git-crypt
git -C "$REPO6" config filter.git-crypt.process "sh -c ': > $T/drv-process'"
expect ok "a listed path passes with a long-running filter process for it in the clone's config" "PASS" report6 pl0 "$PL0"
git -C "$REPO6" config --remove-section filter.git-crypt
git -C "$REPO6" config --remove-section filter.rw
truth "no filter driver in the clone's config ran in any report" none_ran

for bad in 'not json' '' '[]' '["protected/"]' '{"git-crypt": "protected/"}' '{"git-crypt": [1]}' '{"git-crypt": [""]}' \
  '{"git-crypt": ["/"]}' '{"git-crypt": ["/abs/"]}' '{"git-crypt": ["../x/"]}' '{"git-crypt": ["protected/../x/"]}' \
  '{"git-crypt": ["protected"]}' '{"git-crypt": ["protected/"], "rw": ["../"]}' "$LISTED $LISTED"; do
  printf '%s' "$bad" > "$LIST6"
  expect refused "the list '$bad' is refused whole, by the list's path" "$LIST6" report6 pl0 "$PL0"
done
printf '%s\n' "$LISTED" > "$LIST6"
chmod 000 "$LIST6"
expect refused "a list that cannot be read is refused, by its path" "$LIST6" report6 pl0 "$PL0"
chmod 644 "$LIST6"
rm -f "$LIST6"
mkdir "$LIST6"
expect refused "a folder where the list belongs is refused, by its path" "$LIST6" report6 pl0 "$PL0"
rmdir "$LIST6"
same "only the 15 passing reports in REPO6 recorded a line" "15" count_lines "$L6" report

finish 256
