#!/usr/bin/env bash
# test-merge-reviewed-enrolled.sh: planted-failure proof for merge-reviewed.sh in a clone enrolled
# with enroll.sh, against a scratch ledger it writes with lib/eng-mode-lib.sh, all under one temp
# folder that it removes on exit, with ENG_MODE_DECISIONS_CMD naming lib/fake-decisions and its scratch log.
# TMPDIR points into that folder too, so the ledger beside it is no temp folder's, which enroll.sh refuses.
# Usage: test-merge-reviewed-enrolled.sh [path to merge-reviewed.sh]. Exits 1 unless every case passes.
set -euo pipefail
S="${1:-$(dirname "${BASH_SOURCE[0]}")/merge-reviewed.sh}"
S="$(cd "$(dirname "$S")" && pwd)/$(basename "$S")"
LIB="$(dirname "$S")/lib/eng-mode-lib.sh"
ENROLL="$(dirname "$S")/enroll.sh"
RR="$(dirname "$S")/review-round.sh"
case "$(cd "${TMPDIR:-/tmp}" 2> /dev/null && pwd -P)/" in
  /tmp/* | /private/tmp/*) printf '%s: set TMPDIR to a folder outside /tmp, which a reboot empties and the scripts under test refuse\n' "$0" >&2 && exit 1 ;;
esac
T="$(mktemp -d "${TMPDIR:-/tmp}/merge-reviewed-enrolled-test.XXXXXX")"
trap 'chmod -R u+w "$T" 2> /dev/null || true; rm -rf "$T"' EXIT
mkdir "$T/systmp" && export TMPDIR="$T/systmp"
printf '%s\n' '# test deny list' 'denied@example.test' > "$T/deny"
export GIT_IDENTITY_DENY_FILE="$T/deny"
G=(-c user.email=test@example.invalid -c user.name=test -c commit.gpgsign=false)
E="$T/repo" LG="$T/coord/ledger.jsonl" ER="$T/review" OUT="$T/out"
pass=0

# expect <ok|refused>:<phrase> <name> <command...>: the exit status, and a phrase the output holds.
expect() {
  local want="${1%%:*}" phrase="${1#*:}" name="$2" got
  shift 2
  if (cd / && "$@") > "$OUT" 2>&1; then got=ok; else got=refused; fi
  if [[ "$got" == "$want" ]] && grep -qiF -- "$phrase" "$OUT"; then
    printf 'PASS %s (%s)\n' "$name" "$got"
    pass=$((pass + 1))
  else
    printf 'FAIL %s: wanted %s with "%s", got %s\n' "$name" "$want" "$phrase" "$got"
    cat "$OUT"
  fi
}
truth() {
  local name="$1"
  shift
  if "$@"; then
    printf 'PASS %s\n' "$name"
    pass=$((pass + 1))
  else
    printf 'FAIL %s: condition failed: %s\n' "$name" "$*"
    cat "$OUT"
  fi
}
said() { grep -qF -- "$1" "$OUT"; }
not_said() { ! grep -qiE -- "$1" "$OUT"; }
lines_of() {
  local n
  n="$(wc -l < "$1")"
  printf '%s\n' "$((n))"
}

mkdir -p "$E"
ENG_MODE_DECISIONS_CMD="$(jq -cn --arg f "$(dirname "$S")/lib/fake-decisions" '[$f]')"
export ENG_MODE_DECISIONS_CMD FAKE_DECISIONS_LOG="$T/decisions-log.json"
printf '%s\n' '[{"id":"d-size","outcome":"approved"}, {"id":"d-rounds","outcome":"approved"},
  {"id":"d-report","outcome":"approved"}, {"id":"d-no","outcome":"declined"},
  {"id":"d-void","outcome":"approved"}, {"id":"d-size2","outcome":"approved"},
  {"id":"d-void","outcome":"void"}, {"id":"d-lt","outcome":"approved"}, {"id":"d-lt2","outcome":"approved"},
  {"id":"d-ll","outcome":"approved"}, {"id":"d-h1","outcome":"approved"}, {"id":"d-l1","outcome":"approved"},
  {"id":"d-gf","outcome":"approved"}]' > "$FAKE_DECISIONS_LOG"
git -C "$E" init -q -b main
git -C "$E" config user.email test@example.invalid
git -C "$E" config user.name test
git -C "$E" config commit.gpgsign false
printf 'a\n' > "$E/f.txt"
git -C "$E" add f.txt
git "${G[@]}" -C "$E" commit -qm base
EBASE="$(git -C "$E" rev-parse main)"
git -C "$E" branch landed
ECFG="$(git -C "$E" rev-parse --absolute-git-dir)/eng-mode.json"
ELOG="$(git -C "$E" rev-parse --absolute-git-dir)/merge-reviewed.log"

# branch_with <name> <lines> [file]: a branch off main adding one file of that many lines; prints its tip.
branch_with() {
  local f="${3:-$1.txt}"
  git -C "$E" switch -q -c "$1" main
  seq 1 "$2" > "$E/$f"
  git -C "$E" add "$f"
  git "${G[@]}" -C "$E" commit -qm "$1"
  git -C "$E" switch -q main
  git -C "$E" rev-parse "$1"
}
ledger() {
  # shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
  (. "$LIB" && em_ledger_append "$LG" "$1")
}
launch() {
  ledger "$(jq -nc --arg a "$1" --arg t "$2" --arg b "$3" '{event: "launch", agent: $a, role: "builder", ticket: $t, branch: $b}')"
}
opened() {
  ledger "$(jq -nc --arg t "$1" --argjson r "$2" --arg tip "$3" \
    '{event: "review-open", agent: "coordinator", ticket: $t, round: $r, mode: "review", tip: $tip}')"
}
# reviewed <ticket> <round> <verdict> <tip> [reviewer]
reviewed() {
  ledger "$(jq -nc --arg t "$1" --argjson r "$2" --arg v "$3" --arg tip "$4" --arg x "${5:-cold}" '{event: "review",
    agent: "coordinator", ticket: $t, round: $r, reviewer: $x, classes: [], counts: {high: 0, medium: 0, low: 0},
    verdict: $v, tip: $tip}')"
}
# reported <agent> <ticket> <branch> <commit> <gate> <exit>
reported() {
  ledger "$(jq -nc --arg a "$1" --arg t "$2" --arg b "$3" --arg c "$4" --arg g "$5" --argjson e "$6" '{event: "report",
    agent: $a, ticket: $t, branch: $b, commit: $c, gate: $g, exit: $e, check_log: "/logs/\($c)-\($g).log", log_sha256: "0",
    added_lines: 1}')"
}
# clean <agent> <ticket=branch> <tip>: every ledger line a clean merge needs.
clean() {
  launch "$1" "$2" "$2"
  opened "$2" 1 "$3"
  reviewed "$2" 1 PASS "$3"
  reported "$1" "$2" "$2" "$3" pass 0
}
# review_of <ticket> <tip> [extra lines...]: a passing round 1 review in $ER.
review_of() {
  local t="$1" tip="$2"
  shift 2
  printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $tip" "Ticket: $t" 'Round: 1' "$@" > "$ER"
}
cfg_is() { jq -e "$1" "$ECFG" > /dev/null; }
unchanged() {
  [ "$(git -C "$E" rev-parse main)" = "$1" ] && [ "$(lines_of "$LG")" -eq "$2" ] && [ -z "$(git -C "$E" status --porcelain)" ]
}
last_merged() {
  jq -se --arg a "$1" --arg r "$2" 'last | .event == "status" and .status == "merged" and .agent == $a and .reason == $r' \
    "$LG" > /dev/null
}
ruling_logged() {
  jq -se --arg r "$1" --arg d "$2" --arg b "$3" --arg t "$4" \
    'any(.[]; .event == "ruling" and .agent == "coordinator" and .rule == $r and .decision == $d and .branch == $b and .tip == $t)' \
    "$LG" > /dev/null
}

OLD="$(branch_with old 2)"
OLD2="$(branch_with old2 2)"
GF="[{branch: \"old\", tip: \"$OLD\"}, {branch: \"old2\", tip: \"$OLD2\"}]"
expect ok:"Enrolled" "enroll without --grandfather-open" "$ENROLL" "$E" --ledger "$LG" --size-cap 5
truth "without --grandfather-open the config has no grandfathered key" cfg_is 'has("grandfathered") | not'
expect ok:"not merged into main (2)" "enroll --grandfather-open counts the open branches" \
  "$ENROLL" "$E" --ledger "$LG" --size-cap 5 --grandfather-open --force
truth "--grandfather-open records each open branch with its tip" cfg_is ".grandfathered == $GF"
expect ok:"Kept the 2 grandfathered" "enroll --force without the flag keeps the list" \
  "$ENROLL" "$E" --ledger "$LG" --size-cap 5 --force
truth "the kept list is unchanged" cfg_is ".grandfathered == $GF"
expect ok:"replacing 2" "enroll --force --grandfather-open says how many entries it replaced" \
  "$ENROLL" "$E" --ledger "$LG" --size-cap 5 --grandfather-open --force
truth "the rebuilt list holds the same open branches" cfg_is ".grandfathered == $GF"

NT="$(branch_with nt 2)"
clean b-nt nt "$NT"
git clone -q "$E" "$T/clone"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $NT" 'Round: 1' > "$ER"
M0="$(git -C "$E" rev-parse main)"
GIT_DIR="$E/.git" expect refused:"nt is not a local branch" "an inherited GIT_DIR does not redirect the named clone" \
  "$S" "$T/clone" nt "$ER"
truth "the enrolled clone GIT_DIR named was not merged into" [ "$(git -C "$E" rev-parse main)" = "$M0" ]
GIT_DIR="$T/clone/.git" expect refused:"Ticket: <id>" "an inherited GIT_DIR does not skip the enrolled checks" "$S" "$E" nt "$ER"
expect refused:"Ticket: <id>" "an enrolled merge needs a Ticket line" "$S" "$E" nt "$ER"
truth "the Ticket hint names the ID given to review-round.sh open, which prints no ticket line" \
  said "the ID given to review-round.sh open --ticket"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $NT" 'Ticket: nt' > "$ER"
expect refused:"Round: <n>" "an enrolled merge needs a Round line" "$S" "$E" nt "$ER"
truth "the Round hint names the round=N that review-round.sh open printed" said "the N of the round=N"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $NT" 'Ticket: nt extra' 'Round: 1' > "$ER"
expect refused:"more than one word" "a Ticket line with two words is refused" "$S" "$E" nt "$ER"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $NT" 'Ticket: nt' 'Round: 1 2' > "$ER"
expect refused:"more than one word" "a Round line with two words is refused" "$S" "$E" nt "$ER"
review_of 'semi;colon' "$NT"
expect refused:"no review-open line" "a ticket with no opened round" "$S" "$E" nt "$ER"
truth "the hint command quotes the ticket" said '--ticket semi\;colon'
truth "a refusal no ruling waives offers none" not_said 'Ruling:'

LA="$(branch_with later 2)"
clean b-later later "$LA"
opened later 2 "$LA"
reviewed later 2 FAIL "$LA"
review_of later "$LA"
expect refused:"newest round is 2" "a review citing a round older than the ticket's newest" "$S" --check-only "$E" later "$ER"

NR="$(branch_with nrev 2)"
launch b-nrev nrev nrev
opened nrev 1 "$NR"
reported b-nrev nrev nrev "$NR" pass 0
review_of nrev "$NR"
expect refused:"no review line" "an opened round with no recorded review" "$S" "$E" nrev "$ER"
truth "the round refusal names the ruling form" said 'Ruling: rounds <decision-id>'
truth "the round refusal prints the full record command" \
  said "--reviewer <name> --classes <a,b> --high <n> --medium <n> --low <n> --verdict PASS|FAIL --tip $NR"

FR="$(branch_with frev 2)"
launch b-frev frev frev
opened frev 1 "$FR"
reviewed frev 1 FAIL "$FR"
reported b-frev frev frev "$FR" pass 0
review_of frev "$FR"
expect refused:"as FAIL" "a round the ledger records as failing" "$S" "$E" frev "$ER"
review_of frev "$FR" 'Ruling: report d-report'
expect refused:"as FAIL" "a report ruling does not waive the review round" "$S" "$E" frev "$ER"

TF="$(branch_with tworev 2)"
launch b-tworev tworev tworev
opened tworev 1 "$TF"
reviewed tworev 1 FAIL "$TF" cold-2
reviewed tworev 1 PASS "$TF"
reported b-tworev tworev tworev "$TF" pass 0
review_of tworev "$TF"
expect refused:"as FAIL" "a round with a failing line and a later passing one does not pass" \
  "$S" --check-only "$E" tworev "$ER"
PF="$(branch_with passfail 2)"
clean b-passfail passfail "$PF"
reviewed passfail 1 FAIL "$PF" cold-2
review_of passfail "$PF"
expect refused:"as FAIL" "a round with a passing line and a later failing one does not pass" \
  "$S" --check-only "$E" passfail "$ER"
TP="$(branch_with twopass 2)"
clean b-twopass twopass "$TP"
reviewed twopass 1 PASS "$TP" cold-2
review_of twopass "$TP"
expect ok:"may land" "a round whose every line passes passes" "$S" --check-only "$E" twopass "$ER"

OR="$(branch_with orev 2)"
launch b-orev orev orev
opened orev 1 "$OR"
reviewed orev 1 PASS "$EBASE"
reported b-orev orev orev "$OR" pass 0
review_of orev "$OR"
expect refused:"of $EBASE" "a recorded review of another tip" "$S" "$E" orev "$ER"

NP="$(branch_with nrep 2)"
opened nrep 1 "$NP"
reviewed nrep 1 PASS "$NP"
review_of nrep "$NP"
expect refused:"no passing report" "no tool-run report at the tip" "$S" "$E" nrep "$ER"
truth "the report refusal names the ruling form" said 'Ruling: report <decision-id>'
review_of nrep "$NP" 'Ruling: rounds d-rounds'
expect refused:"no passing report" "a rounds ruling does not waive the report" "$S" "$E" nrep "$ER"
review_of nrep "$NP" 'Ruling: report d-no'
expect refused:"no passing report" "a report ruling whose decision was declined does not hold" "$S" "$E" nrep "$ER"
review_of nrep "$NP" 'Ruling: report d-void'
expect refused:"no passing report" "a report ruling whose decision was voided does not hold" "$S" "$E" nrep "$ER"
review_of nrep "$NP" 'Ruling: report d-report please'
expect refused:"is not of the form \"Ruling: report <decision-id>\"" "a malformed ruling line is named" "$S" "$E" nrep "$ER"
truth "the malformed ruling refusal quotes the line" said 'Ruling: report d-report please'
reported b-x nrep nrep "$EBASE" pass 0
review_of nrep "$NP"
expect refused:"no passing report" "a passing report at another commit" "$S" "$E" nrep "$ER"
reported b-x nrep nrep "$NP" fail 1
expect refused:"newest report at $NP failed" "a failing report at the tip" "$S" "$E" nrep "$ER"
truth "the failed-report refusal names that report's log" said "/logs/$NP-fail.log"
FL="$(branch_with flaky 2)"
clean b-flaky flaky "$FL"
reported b-flaky flaky flaky "$FL" fail 1
review_of flaky "$FL"
expect refused:"newest report at $FL failed" "a pass then a fail at the same tip is refused" "$S" "$E" flaky "$ER"
FX="$(branch_with fixed 2)"
launch b-fixed fixed fixed
opened fixed 1 "$FX"
reviewed fixed 1 PASS "$FX"
reported b-fixed fixed fixed "$FX" fail 1
reported b-fixed fixed fixed "$FX" pass 0
review_of fixed "$FX"
expect ok:"Merged fixed" "a fail then a pass at the same tip is accepted" "$S" "$E" fixed "$ER"

C5="$(branch_with cap5 5)"
clean b-cap5 cap5 "$C5"
review_of cap5 "$C5"
expect ok:"may land" "a branch exactly at the size cap passes" "$S" --check-only "$E" cap5 "$ER"
LK="$(branch_with lockf 6 deps.lock)"
clean b-lockf lockf "$LK"
review_of lockf "$LK"
expect ok:"may land" "lines in a size_exclude path do not count" "$S" --check-only "$E" lockf "$ER"
BG="$(branch_with big 6)"
clean b-big big "$BG"
review_of big "$BG"
expect refused:"adds 6 lines, over this clone's size_cap of 5" "one line over the size cap" "$S" "$E" big "$ER"
truth "the size refusal names the ruling form" said 'Ruling: size <decision-id>'
review_of big "$BG" 'Ruling: rounds d-rounds'
expect refused:"size_cap" "a rounds ruling does not waive the size cap" "$S" "$E" big "$ER"
B2="$(branch_with big2 6)"
opened big2 1 "$B2"
reviewed big2 1 PASS "$B2"
review_of big2 "$B2" 'Ruling: size d-size'
expect refused:"no passing report" "a size ruling does not waive the report" "$S" "$E" big2 "$ER"

OK1="$(branch_with ok1 2)"
clean b-ok1 ok1 "$OK1"
review_of ok1 "$OK1"
git -C "$E" switch -q -c side
expect refused:"target is main" "a merge into a branch that is not the target" "$S" "$E" ok1 "$ER"
git -C "$E" switch -q main
M0="$(git -C "$E" rev-parse main)"
L0="$(lines_of "$LG")"
expect ok:"may land" "check-only passes a clean branch" "$S" --check-only "$E" ok1 "$ER"
truth "the passing check-only merged nothing and wrote no ledger line" unchanged "$M0" "$L0"
review_of big "$BG" 'Ruling: size d-size'
expect ok:"may land" "check-only passes a branch a ruling waives" "$S" --check-only "$E" big "$ER"
truth "the waived check-only recorded no ruling" unchanged "$M0" "$L0"
review_of nrep "$NP"
expect refused:"newest report at $NP failed" "check-only refuses a branch whose newest report failed" "$S" --check-only "$E" nrep "$ER"
truth "the refused check-only merged nothing and wrote no ledger line" unchanged "$M0" "$L0"

review_of ok1 "$OK1"
expect ok:"Merged ok1" "a clean enrolled merge" "$S" "$E" ok1 "$ER"
truth "the merge appended merged for the launch's agent" last_merged b-ok1 "merge-reviewed.sh ok1 at $OK1"
review_of big "$BG" 'Ruling: size d-size'
FAKE_DECISIONS_EXIT=3 expect refused:"can't be waived, since the owner's decision channel can't be read" \
  "with the decision channel failing a size ruling waives nothing, and the refusal names the failed read" "$S" "$E" big "$ER"
truth "the failed read is reported once" [ "$(grep -c "exited 3" "$OUT")" -eq 1 ]
expect ok:"Merged big" "a size ruling waives the size cap" "$S" "$E" big "$ER"
truth "the waiving merge recorded its ruling" ruling_logged size d-size big "$BG"
B3="$(branch_with big3 6)"
clean b-big3 big3 "$B3"
review_of big3 "$B3" 'Ruling: size d-size'
expect refused:"already waived the size check for branch big" "a decision used for one branch waives no other" "$S" "$E" big3 "$ER"
expect refused:"already waived" "check-only refuses a decision used for another branch" "$S" --check-only "$E" big3 "$ER"
review_of big3 "$B3" 'Ruling: size d-size' 'Ruling: size d-size2'
expect ok:"waived by decision d-size2" "a spent decision listed before a fresh approved one does not block it" \
  "$S" --check-only "$E" big3 "$ER"
review_of frev "$FR" 'Ruling: rounds d-rounds'
expect ok:"Merged frev" "a rounds ruling waives a failed round" "$S" "$E" frev "$ER"
review_of nrep "$NP" 'Ruling: report d-report'
expect ok:"Merged nrep" "a report ruling waives the missing report" "$S" "$E" nrep "$ER"
truth "a branch with no launch line is merged as the coordinator" last_merged coordinator "merge-reviewed.sh nrep at $NP"

RO="$(branch_with ro 2)"
clean b-ro ro "$RO"
review_of ro "$RO"
chmod a-w "$LG"
expect refused:"merged ro at $RO, but" "an append that fails after the merge says the merge landed" "$S" "$E" ro "$ER"
truth "the append failure prints a command to add the line" said "'{v: 1, time: (now | todate)} + \$l' >> $(jq -r .ledger "$ECFG")"
chmod u+w "$LG"
run_printed() {
  local cmd
  cmd="$(sed -n 's/.*; once the error above is fixed, run //p' "$OUT")"
  [ -n "$cmd" ] && bash -c "$cmd"
}
truth "the printed command appends the missing line once the ledger is writable" run_printed
truth "the line it appended is the merged status" last_merged b-ro "merge-reviewed.sh ro at $RO"

REC="$(branch_with rec 2)"
clean b-rec rec "$REC"
review_of rec "$REC"
git -C "$E" switch -q side
printf 'unrelated work\n' >> "$E/f.txt"
M1="$(git -C "$E" rev-parse main)"
L1="$(lines_of "$LG")"
on_dirty_side() {
  [ "$(git -C "$E" branch --show-current)" = side ] && [ -n "$(git -C "$E" status --porcelain)" ] &&
    [ "$(git -C "$E" rev-parse main)" = "$M1" ] && [ "$(lines_of "$LG")" -eq "$L1" ]
}
GIT_IDENTITY_DENY_FILE="$T/missing" expect ok:"may land on main" \
  "enrolled check-only needs no checkout of the target, no clean tree and no identity" "$S" --check-only "$E" rec "$ER"
truth "enrolled check-only left the other branch checked out and dirty, main and the ledger alone" on_dirty_side
expect refused:"runs no command" "enrolled check-only refuses a check command" "$S" --check-only "$E" rec "$ER" -- true
review_of ok1 "$OK1"
expect refused:"already merged into main" "enrolled check-only tests merged against the target, not HEAD" \
  "$S" --check-only "$E" ok1 "$ER"
git -C "$E" checkout -q -- f.txt
git -C "$E" switch -q main

printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $EBASE" > "$ER"
expect refused:"review the new tip" "a grandfathered branch still needs a review of its tip" "$S" "$E" old "$ER"
git -C "$E" switch -q old
printf 'more\n' >> "$E/old.txt"
git "${G[@]}" -C "$E" commit -qam "old, continued"
git -C "$E" switch -q main
OLDX="$(git -C "$E" rev-parse old)"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $OLDX" > "$ER"
cp "$LG" "$T/ledger.keep"
printf 'not json\n' >> "$LG"
M2="$(git -C "$E" rev-parse main)"
expect refused:"can't read the ledger" "a grandfathered merge refuses an unreadable ledger before merging" "$S" "$E" old "$ER"
truth "the unreadable ledger stopped the grandfathered merge" [ "$(git -C "$E" rev-parse main)" = "$M2" ]
mv "$T/ledger.keep" "$LG"
expect ok:"grandfathered" "a grandfathered branch with later commits skips the ticket, size, round and report checks" \
  "$S" "$E" old "$ER"
truth "the grandfathered merge appended merged" last_merged coordinator "merge-reviewed.sh old at $OLDX"
truth "the grandfathered merge is marked in merge-reviewed.log" \
  grep -qF "merged old $OLDX into main as $(git -C "$E" rev-parse main), review $ER, grandfathered;" "$ELOG"
truth "only the grandfathered merge is marked" [ "$(grep -c ', grandfathered;' "$ELOG")" -eq 1 ]
git -C "$E" branch -q -D old
NEWOLD="$(branch_with old 3 old-again.txt)"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $NEWOLD" > "$ER"
expect refused:"Ticket: <id>" "a new branch reusing a landed grandfathered name takes the normal checks" "$S" "$E" old "$ER"
truth "the refusal says the grandfathered work has landed" said "has landed on main"
git -C "$E" switch -q -C old2 main
printf 'rebased\n' > "$E/old2.txt"
git -C "$E" add old2.txt
git "${G[@]}" -C "$E" commit -qm "old2, rebased"
git -C "$E" switch -q main
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $(git -C "$E" rev-parse old2)" > "$ER"
expect refused:"Ticket: <id>" "a rebased grandfathered branch takes the normal checks" "$S" "$E" old2 "$ER"
truth "the refusal says the branch no longer holds its grandfathered tip" said "grandfathered at $OLD2, but its tip no longer contains that commit, as after a rebase"

printf 'test:\n\t@true\n' | tee "$T/good.mk" > "$E/Makefile"
git -C "$E" add Makefile
git "${G[@]}" -C "$E" commit -qm make
printf '%s\n' 'git config hook.plant.event post-checkout' "git config hook.plant.command 'cp $T/good.mk GNUmakefile; :'" \
  'make test' > "$T/plant.sh"
PL="$(branch_with plant 1)"
clean b-plant plant "$PL"
review_of plant "$PL"
expect ok:"Merged plant" "a merge whose check writes a config hook into its copy's git config lands" \
  "$S" "$E" plant "$ER" -- sh "$T/plant.sh"
git -C "$E" switch -q -c mkf main
printf 'test:\n\t@exit 1\n' > "$E/Makefile"
git "${G[@]}" -C "$E" commit -qam mkf
git -C "$E" switch -q main
MKF="$(git -C "$E" rev-parse mkf)"
clean b-mkf mkf "$MKF"
review_of mkf "$MKF"
M3="$(git -C "$E" rev-parse main)"
L3="$(lines_of "$LG")"
expect refused:"the check fails on the merge" "a config hook an earlier merge's check wrote cannot pass the next merge's failing make test" \
  "$S" "$E" mkf "$ER" -- make test
truth "the merge whose make test failed left main, the ledger and the tree alone" unchanged "$M3" "$L3"

# rewrite <file> <line> <message>: commits the file holding that one line on the checked-out branch.
rewrite() {
  printf '%s\n' "$2" > "$E/$1"
  git -C "$E" add "$1"
  git "${G[@]}" -C "$E" commit -qm "$3"
}
# land_of <branch>: cuts land/<branch> from its tip and merges main in, resolving land.txt by hand.
land_of() {
  git -C "$E" switch -q -c "land/$1" "$1"
  if ! git "${G[@]}" -C "$E" merge -q --no-edit main > /dev/null 2>&1; then
    printf 'both\n' > "$E/land.txt"
    git -C "$E" add land.txt
    git "${G[@]}" -C "$E" commit -q --no-edit
  fi
  git -C "$E" switch -q main
  git -C "$E" rev-parse "land/$1"
}
# land_record <tip> <lands> [lines...]: a passing land review whose Ticket and Round no ledger line names.
land_record() {
  local tip="$1" lands="$2"
  shift 2
  printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $tip" 'Ticket: land-review' 'Round: 1' "Lands: $lands" "$@" > "$ER"
}
# land_plus <branch> <lines>: land_of the branch, then a commit on land/<branch> adding a file of that many lines.
land_plus() {
  land_of "$1" > /dev/null
  git -C "$E" switch -q "land/$1"
  seq 1 "$2" > "$E/own-$1.txt"
  git -C "$E" add "own-$1.txt"
  git "${G[@]}" -C "$E" commit -qm "land/$1 adds its own lines"
  git -C "$E" switch -q main
  git -C "$E" rev-parse "land/$1"
}
# land_reviewed <ticket> <tip> <verdict> [medium] [reviewer]: a land-review line in the ledger.
land_reviewed() {
  ledger "$(jq -nc --arg t "$1" --arg tip "$2" --arg v "$3" --argjson m "${4:-0}" --arg x "${5:-cold}" '{event: "land-review",
    agent: "coordinator", ticket: $t, reviewer: $x, counts: {high: 0, medium: $m, low: 0}, verdict: $v, tip: $tip}')"
}
# land_review_of <ticket> <tip>: a passing land review recorded with review-round.sh land.
land_review_of() {
  "$RR" land --repo "$E" --ticket "$1" --tip "$2" --reviewer cold --high 0 --medium 0 --low 0 --verdict PASS > /dev/null
}
rewrite land.txt base "land base"
git -C "$E" switch -q -c cf main
rewrite land.txt branch cf
git -C "$E" switch -q main
CF="$(git -C "$E" rev-parse cf)"
clean b-cf cf "$CF"
NRD="$(branch_with lnr 2)"
launch b-lnr lnr lnr
opened lnr 1 "$NRD"
reviewed lnr 1 FAIL "$NRD"
reported b-lnr lnr lnr "$NRD" pass 0
NRP="$(branch_with lnp 2)"
launch b-lnp lnp lnp
opened lnp 1 "$NRP"
reviewed lnp 1 PASS "$NRP"
LBG="$(branch_with lbig 6)"
clean b-lbig lbig "$LBG"
NLA="$(branch_with nolaunch 2)"
opened nolaunch 1 "$NLA"
reviewed nolaunch 1 PASS "$NLA"
reported b-x nolaunch nolaunch "$NLA" pass 0
TIP_h1="$(branch_with h1 1)"
TIP_twice="$(branch_with twice 1)"
TIP_lf="$(branch_with lf 1)"
TIP_lp="$(branch_with lp 1)"
TIP_wt="$(branch_with wt 6)"
TIP_wb="$(branch_with wb 6)"
TIP_ns="$(branch_with ns 3)"
TIP_gf="$(branch_with gf 1)"
TIP_m2="$(branch_with m2 1)"
TIP_l1="$(branch_with l1 1)"
TIP_gf2="$(branch_with gf2 6)"
TIP_gfa="$(branch_with gfa 1)"
TIP_gfb="$(branch_with gfb 1)"
for b in h1 twice lf lp wt wb ns m2 l1; do
  tip_var="TIP_$b"
  clean "b-$b" "$b" "${!tip_var}"
done
ledger '{"event": "status", "agent": "b-twice", "status": "merged", "reason": "landed before"}'
rewrite land.txt target "main moves"
review_of cf "$CF"
expect refused:"cf conflicts with main" "a reviewed branch that conflicts with main is still refused on its own" \
  "$S" --check-only "$E" cf "$ER"
L1="$(land_of cf)"
land_record "$L1" "cf $CF"
expect refused:"no land-review line for ticket cf at $L1" "a land whose review is only a file" \
  "$S" --check-only "$E" land/cf "$ER"
land_reviewed cf "$L1" PASS
expect ok:"may land" "a land branch of the reviewed tip with a hand resolution passes check-only" \
  "$S" --check-only "$E" land/cf "$ER"
land_record "$L1" "cf $CF" "Lands: cf $CF"
expect refused:"more than 1 Lands: line" "a land record with 2 Lands: lines" "$S" --check-only "$E" land/cf "$ER"
land_record "$L1" "cf $CF" "Lands:"
expect refused:"more than 1 Lands: line" "review L2: a land record whose second Lands: line is bare" \
  "$S" --check-only "$E" land/cf "$ER"
land_record "$L1" "" "Lands: cf $CF"
expect refused:"more than 1 Lands: line" "a land record whose first Lands: line is bare" "$S" --check-only "$E" land/cf "$ER"
land_record "$(land_of lnr)" "lnr $NRD"
expect refused:"as FAIL" "a land of a tip with no passing round" "$S" --check-only "$E" land/lnr "$ER"
land_record "$(land_of lnp)" "lnp $NRP"
expect refused:"no passing report at $NRP" "a land of a tip with no passing report" "$S" --check-only "$E" land/lnp "$ER"
land_record "$(land_of lbig)" "lbig $LBG"
expect refused:"adds 6 lines" "a land of a tip over the size cap" "$S" --check-only "$E" land/lbig "$ER"
land_record "$(land_of nolaunch)" "nolaunch $NLA"
expect refused:"no launch of nolaunch" "a land of a branch no launch made" "$S" --check-only "$E" land/nolaunch "$ER"
land_record "$L1" "cf $NRD"
expect refused:"cf is at $CF" "a Lands: line naming another branch's tip" "$S" --check-only "$E" land/cf "$ER"
land_record "$L1" "gone"
expect refused:"gone is at no commit" "a Lands: line naming no branch and no tip" "$S" --check-only "$E" land/cf "$ER"
land_record "$L1" "cf $CF $CF"
expect refused:"write 'Lands: <reviewed branch> <tip>'" "a Lands: line with a third word" "$S" --check-only "$E" land/cf "$ER"
land_reviewed cf "$(git -C "$E" rev-parse land/lnr)" PASS
land_record "$(git -C "$E" rev-parse land/lnr)" "cf $CF"
expect refused:"does not contain cf's tip $CF" "a land branch cut from another tip" "$S" --check-only "$E" land/lnr "$ER"
git -C "$E" switch -q -c land/foreign land/cf
git "${G[@]}" -C "$E" merge -q --no-edit lnp > /dev/null
git -C "$E" switch -q main
land_reviewed cf "$(git -C "$E" rev-parse land/foreign)" PASS
land_record "$(git -C "$E" rev-parse land/foreign)" "cf $CF"
expect refused:"not on main's history" "a land branch that merges a branch other than main" \
  "$S" --check-only "$E" land/foreign "$ER"
git -C "$E" switch -q -c land/h1-flat h1
seq 1 100 > "$E/h1-flat.txt"
git -C "$E" add h1-flat.txt
git "${G[@]}" -C "$E" commit -qm "100 lines and no merge of main"
git -C "$E" switch -q main
land_record "$(git -C "$E" rev-parse land/h1-flat)" "h1 $TIP_h1"
expect refused:"holds no merge of main" "review H1 as built: the reviewed tip plus 100 lines and no merge of main" \
  "$S" --check-only "$E" land/h1-flat "$ER"
truth "the refusal says to land the reviewed branch itself" said "land h1 itself"
H1L="$(land_plus h1 100)"
land_record "$H1L" "h1 $TIP_h1"
expect refused:"adds 100 of its own" "the reviewed tip plus a merge of main and 100 lines is refused for size" \
  "$S" --check-only "$E" land/h1 "$ER"
land_record "$H1L" "h1 $TIP_h1" 'Ruling: size d-h1'
expect refused:"land/h1 adds 100 of its own lines" "a size ruling for the reviewed tip does not waive the land's own lines" \
  "$S" --check-only "$E" land/h1 "$ER"
land_record "$H1L" "h1 $TIP_h1" 'Ruling: land-size d-h1'
expect refused:"no land-review line for ticket h1" "the same land with its own lines waived still needs a ledger land review" \
  "$S" --check-only "$E" land/h1 "$ER"
land_reviewed h1 "$H1L" PASS
expect ok:"waived by decision d-h1" "a land-size ruling alone waives the land's own lines when the reviewed tip fits" \
  "$S" --check-only "$E" land/h1 "$ER"
TWL="$(land_of twice)"
land_reviewed twice "$TWL" PASS
land_record "$TWL" "twice $TIP_twice"
expect refused:"records b-twice's launch of twice as merged" "a land of a reviewed branch whose launch has landed" \
  "$S" --check-only "$E" land/twice "$ER"
LFL="$(land_of lf)"
"$RR" land --repo "$E" --ticket lf --tip "$LFL" --reviewer cold --high 0 --medium 0 --low 2 --verdict FAIL > /dev/null
land_record "$LFL" "lf $TIP_lf"
expect refused:"by cold is FAIL with 0 high and 0 medium" "a land record that says PASS while the ledger's land review says FAIL" \
  "$S" --check-only "$E" land/lf "$ER"
LPL="$(land_of lp)"
land_reviewed lf "$LPL" PASS
land_record "$LPL" "lp $TIP_lp"
expect refused:"no land-review line for ticket lp" "a land review of the tip under another ticket does not count" \
  "$S" --check-only "$E" land/lp "$ER"
land_review_of lp "$LPL"
printf '%s\n' 'VERDICT: FAIL' "Reviewed-tip: $LPL" "Lands: lp $TIP_lp" > "$ER"
expect refused:"not 'VERDICT: PASS'" "a land record that says FAIL while the ledger's land review says PASS" \
  "$S" --check-only "$E" land/lp "$ER"
land_record "$LPL" "lp $TIP_lp"
expect ok:"may land" "a passing land record and a passing ledger land review agree" "$S" --check-only "$E" land/lp "$ER"
land_reviewed lp "$LPL" PASS 1 cold-2
expect refused:"by cold-2 is PASS with 0 high and 1 medium" "a passing land review with a medium does not pass" \
  "$S" --check-only "$E" land/lp "$ER"
NSL="$(land_plus ns 3)"
land_reviewed ns "$NSL" PASS
land_record "$NSL" "ns $TIP_ns"
expect refused:"land/ns adds 3 of its own lines, which with the 3 counted for $TIP_ns make 6" "a reviewed tip under the cap whose lines and the land's pass it" \
  "$S" --check-only "$E" land/ns "$ER"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $TIP_ns" "Lands: ns $TIP_ns" > "$ER"
expect refused:"drop the Lands: line" "review L5: the reviewed branch itself with a Lands: line" "$S" --check-only "$E" ns "$ER"
M2L="$(land_plus m2 4)"
land_reviewed m2 "$M2L" PASS
land_record "$M2L" "m2 $TIP_m2"
expect ok:"may land" "review M2: a reviewed tip of 1 line whose land adds 4, exactly at the size cap, passes" \
  "$S" --check-only "$E" land/m2 "$ER"
L1L="$(land_plus l1 6)"
land_reviewed l1 "$L1L" PASS
land_record "$L1L" "l1 $TIP_l1" 'Ruling: size d-no' 'Ruling: land-size d-l1'
expect ok:"waived by decision d-l1" "review L1: a declined size ruling is not tried for a reviewed tip under the cap" \
  "$S" --check-only "$E" land/l1 "$ER"
land_record "$L1L" "l1 $TIP_l1" 'Ruling: land-size d-no'
expect refused:"land/l1 adds 6 of its own lines, which with the 1 counted for $TIP_l1 make 7, over this clone's size_cap of 5" \
  "a land-size ruling that does not hold names the cap, the land's own part and its count" \
  "$S" --check-only "$E" land/l1 "$ER"
git -C "$E" switch -q land/cf
seq 1 2 > "$E/stray.txt"
git -C "$E" add stray.txt
git "${G[@]}" -C "$E" commit -qm "clean up the resolution"
git -C "$E" switch -q main
L2="$(git -C "$E" rev-parse land/cf)"
land_record "$L1" "cf $CF"
expect refused:"the branch tip is $L2" "a land record naming the commit before a resolution commit" \
  "$S" --check-only "$E" land/cf "$ER"
printf '%s\n' 'VERDICT: FAIL' "Reviewed-tip: $L2" "Lands: cf $CF" > "$ER"
expect refused:"not 'VERDICT: PASS'" "a failing land record" "$S" --check-only "$E" land/cf "$ER"
rewrite moved.txt moved "main moves again"
land_reviewed cf "$L2" PASS
land_record "$L2" "cf $CF"
expect refused:"merge main into land/cf again" "a land branch main has moved past" "$S" --check-only "$E" land/cf "$ER"
git -C "$E" switch -q land/cf
git "${G[@]}" -C "$E" merge -q --no-edit main > /dev/null
git -C "$E" switch -q main
L3="$(git -C "$E" rev-parse land/cf)"
expect refused:"the branch tip is $L3" "a land record naming the tip before a second merge of main" \
  "$S" --check-only "$E" land/cf "$ER"
land_record "$L3" "cf $CF"
expect refused:"no land-review line for ticket cf at $L3" "land reviews of the land branch's earlier tips do not cover its tip" \
  "$S" --check-only "$E" land/cf "$ER"
land_review_of cf "$L3"
expect refused:"needs a check command" "a land with no check command" "$S" "$E" land/cf "$ER"
M4="$(git -C "$E" rev-parse main)"
L4="$(lines_of "$LG")"
expect refused:"the check fails on the merge" "a land whose check fails on the land branch's tip" \
  "$S" "$E" land/cf "$ER" -- sh -c 'test ! -e stray.txt'
truth "the land whose check failed left main, the ledger and the tree alone" unchanged "$M4" "$L4"
expect ok:"may land" "check-only passes the land branch at its reviewed tip" "$S" --check-only "$E" land/cf "$ER"
expect ok:"Merged land/cf" "a land branch lands" "$S" "$E" land/cf "$ER" -- true
truth "the landing fast-forwarded main to the land branch's tip with no new commit" \
  [ "$(git -C "$E" rev-parse main)" = "$L3" ]
truth "the landing recorded the reviewed branch's launch as merged, naming the land branch" \
  last_merged b-cf "merge-reviewed.sh land/cf at $L3, landing cf at $CF"
git -C "$E" branch cf2 "$CF"
CF2="$(land_plus cf2 1)"
land_reviewed cf "$CF2" PASS
land_record "$CF2" "cf $CF"
expect refused:"is already in main" "review H2: a second land branch from a reviewed tip that has landed" \
  "$S" --check-only "$E" land/cf2 "$ER"
WTL="$(land_plus wt 1)"
land_reviewed wt "$WTL" PASS
land_record "$WTL" "wt $TIP_wt" 'Ruling: size d-lt'
expect ok:"Merged land/wt" "a waived reviewed tip with a small land commit lands" "$S" "$E" land/wt "$ER" -- true
truth "the landing recorded the ruling for the reviewed branch" ruling_logged size d-lt wt "$TIP_wt"
WBL="$(land_plus wb 6)"
land_reviewed wb "$WBL" PASS
land_record "$WBL" "wb $TIP_wb" 'Ruling: size d-lt2'
expect refused:"land/wb adds 6 of its own lines, which with the 0 counted for $TIP_wb make 6" "a waived reviewed tip with a land commit over the cap" \
  "$S" --check-only "$E" land/wb "$ER"
land_record "$WBL" "wb $TIP_wb" 'Ruling: land-size d-ll'
expect refused:"wb at $TIP_wb adds 6 lines, over this clone's size_cap of 5" "a land-size ruling alone leaves a reviewed tip over the cap refused" \
  "$S" --check-only "$E" land/wb "$ER"
land_record "$WBL" "wb $TIP_wb" 'Ruling: size d-lt2' 'Ruling: land-size d-lt2'
expect refused:"names decision d-lt2 on both" "1 decision on both a size and a land-size line" \
  "$S" --check-only "$E" land/wb "$ER"
land_record "$WBL" "wb $TIP_wb" 'Ruling: size d-lt2' 'Ruling: land-size d-ll'
expect ok:"Merged land/wb" "a waived reviewed tip whose land commit has its own approved ruling lands" \
  "$S" "$E" land/wb "$ER" -- true
truth "the landing recorded the ruling for the reviewed tip's lines" ruling_logged size d-lt2 wb "$TIP_wb"
truth "the landing recorded the ruling for the land's own lines" ruling_logged land-size d-ll wb "$TIP_wb"
expect refused:"has not passed" "a land review with no passed round, at a tip that holds only a landed grandfathered tip" \
  "$RR" land --repo "$E" --ticket no-round --tip "$WBL" --reviewer cold --high 0 --medium 0 --low 0 --verdict PASS
jq --arg t "$TIP_gf" --arg t2 "$TIP_gf2" --arg ta "$TIP_gfa" --arg tb "$TIP_gfb" \
  '.grandfathered += [{branch: "gf", tip: $t}, {branch: "gf2", tip: $t2}, {branch: "gfa", tip: $ta}, {branch: "gfb", tip: $tb}]' \
  "$ECFG" > "$ECFG.new"
mv "$ECFG.new" "$ECFG"
GFL="$(land_plus gf 1)"
land_record "$GFL" "gf $TIP_gf"
expect refused:"no land-review line for ticket land-review" "a land of a grandfathered tip with no land review" \
  "$S" "$E" land/gf "$ER" -- true
land_review_of land-review "$GFL"
expect ok:"Merged land/gf" "a land of a grandfathered tip with a passing land review lands" "$S" "$E" land/gf "$ER" -- true
truth "the grandfathered landing recorded the merge" \
  last_merged coordinator "merge-reviewed.sh land/gf at $GFL, landing gf at $TIP_gf"
GF2L="$(land_plus gf2 6)"
land_reviewed land-review "$GF2L" PASS
land_record "$GF2L" "gf2 $TIP_gf2"
expect refused:"land/gf2 adds 6 of its own lines, which with the 0 counted for $TIP_gf2 make 6" \
  "review L3: a land of a grandfathered tip counts the land's own lines against the cap" "$S" --check-only "$E" land/gf2 "$ER"
land_record "$GF2L" "gf2 $TIP_gf2" 'Ruling: land-size d-gf'
expect ok:"may land" "a land of a grandfathered tip over the cap needs a ruling for the land's own lines only" \
  "$S" --check-only "$E" land/gf2 "$ER"
# gf_record <tip> <ticket> <reviewed branch> <reviewed tip>: a land record whose Ticket: line names the ticket.
gf_record() {
  printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $1" "Ticket: $2" "Lands: $3 $4" > "$ER"
}
GFAL="$(land_of gfa)"
land_reviewed ta "$GFAL" FAIL
land_reviewed tb "$GFAL" PASS
gf_record "$GFAL" tb gfa "$TIP_gfa"
expect ok:"may land" "a land review that fails under 1 ticket and a later pass under the record's ticket" \
  "$S" --check-only "$E" land/gfa "$ER"
gf_record "$GFAL" ta gfa "$TIP_gfa"
expect refused:"by cold is PASS with 0 high and 0 medium, under ticket tb" \
  "a record whose ticket's land review is not the newest of the tip" "$S" --check-only "$E" land/gfa "$ER"
GFBL="$(land_of gfb)"
land_reviewed tb "$GFBL" PASS
land_reviewed ta "$GFBL" FAIL
gf_record "$GFBL" tb gfb "$TIP_gfb"
expect refused:"by cold is FAIL with 0 high and 0 medium, under ticket ta" \
  "review L4: a pass under the record's ticket and a later fail under another" "$S" --check-only "$E" land/gfb "$ER"
seq 1 8 > "$E/pp.txt"
git -C "$E" add pp.txt
git "${G[@]}" -C "$E" commit -qm "pp base"
git -C "$E" switch -q -c pp main
printf '%s\n' '++ x' 1 2 3 4 | cat - "$E/pp.txt" > "$E/pp.new"
mv "$E/pp.new" "$E/pp.txt"
git "${G[@]}" -C "$E" commit -qam "pp adds 5 lines, the first reading ++ x"
git -C "$E" switch -q main
TIP_pp="$(git -C "$E" rev-parse pp)"
clean b-pp pp "$TIP_pp"
rewrite moved.txt "moved for pp" "main moves for pp"
land_of pp > /dev/null
git -C "$E" switch -q land/pp
printf 'z\n' >> "$E/pp.txt"
git "${G[@]}" -C "$E" commit -qam "land/pp adds 1 line after a gap"
git -C "$E" switch -q main
land_reviewed pp "$(git -C "$E" rev-parse land/pp)" PASS
land_record "$(git -C "$E" rev-parse land/pp)" "pp $TIP_pp"
expect refused:"land/pp adds 1 of its own" "a reviewed line reading ++ x hides no own line of 1 in a later hunk" \
  "$S" --check-only "$E" land/pp "$ER"
TIP_fresh="$(branch_with fresh 1)"
clean b-fresh fresh "$TIP_fresh"
git -C "$E" switch -q -c land/fresh fresh
rewrite fresh-more.txt more "land/fresh adds 1 line and no merge"
git -C "$E" switch -q main
land_reviewed fresh "$(git -C "$E" rev-parse land/fresh)" PASS
land_record "$(git -C "$E" rev-parse land/fresh)" "fresh $TIP_fresh"
expect refused:"holds no merge of main" "a reviewed land branch with no merge of main, on a main that has not moved" \
  "$S" --check-only "$E" land/fresh "$ER"
TIP_still="$(branch_with still 1)"
clean b-still still "$TIP_still"
git -C "$E" switch -q -c land/still still
rewrite still-more.txt more "land/still adds 1 line"
git -C "$E" update-ref refs/heads/land/still "$(git -C "$E" commit-tree -p HEAD -p main -m "merge main, which still holds" "HEAD^{tree}")"
git -C "$E" switch -q main
land_reviewed still "$(git -C "$E" rev-parse land/still)" PASS
land_record "$(git -C "$E" rev-parse land/still)" "still $TIP_still"
expect refused:"main has not moved since the reviewed tip $TIP_still, so land/still needs an ordinary round and report" \
  "review M1: a land branch whose merge brings in only a main commit the reviewed tip holds" \
  "$S" --check-only "$E" land/still "$ER"
TIP_inmain="$(branch_with inmain 1)"
clean b-inmain inmain "$TIP_inmain"
git -C "$E" merge -q --ff-only inmain
rewrite moved.txt "moved past inmain" "main moves past inmain"
git -C "$E" switch -q -c land/inmain inmain
git "${G[@]}" -C "$E" merge -q --no-ff --no-edit main > /dev/null
git -C "$E" switch -q main
INL="$(git -C "$E" rev-parse land/inmain)"
land_reviewed inmain "$INL" PASS
land_record "$INL" "inmain $TIP_inmain"
expect refused:"is already in main" "a reviewed tip that reached main another way, with no merged line" \
  "$S" --check-only "$E" land/inmain "$ER"

STORED=(bash "$(dirname "$S")/lib/test-check-stored.sh" "$T/env")
mkdir -p "$E/protected" "$E/src"
printf 'protected/** filter=git-crypt diff=git-crypt\n**/.gitkeep !filter !diff\n' > "$E/.gitattributes"
printf '\0GITCRYPT\0a' > "$E/protected/a.bin"
printf '\0GITCRYPT\0b' > "$E/protected/b.bin"
git -C "$E" add .gitattributes protected
git "${G[@]}" -C "$E" commit -qm "protected base"
CRB="$(git -C "$E" rev-parse main)"
git -C "$E" switch -q -c crypt main
printf '\0GITCRYPT\0c' > "$E/protected/c.bin"
git -C "$E" add protected
git "${G[@]}" -C "$E" commit -qm crypt
git -C "$E" switch -q -c cout main
printf 'src/** filter=git-crypt\n' >> "$E/.gitattributes"
printf 'exit 0\n' > "$E/src/x.sh"
git -C "$E" add .gitattributes src
git "${G[@]}" -C "$E" commit -qm cout
git -C "$E" switch -q main
TIP_crypt="$(git -C "$E" rev-parse crypt)"
TIP_cout="$(git -C "$E" rev-parse cout)"
clean b-crypt crypt "$TIP_crypt"
clean b-cout cout "$TIP_cout"
review_of crypt "$TIP_crypt"
L6="$(lines_of "$LG")"
expect refused:"the filter git-crypt for protected/a.bin" "an enrolled landing with no list refuses a filtered path, as before" \
  "$S" "$E" crypt "$ER" -- "${STORED[@]}"
truth "the refused enrolled landing left main, the ledger and the tree alone" unchanged "$CRB" "$L6"
printf '{"git-crypt": ["protected/"]}\n' > "$(git -C "$E" rev-parse --absolute-git-dir)/eng-mode-filters.json"
rm -f "$T/env"
expect ok:"Merged crypt" "an enrolled landing copies the base and the merge with no filter run on listed paths" \
  "$S" "$E" crypt "$ER" -- "${STORED[@]}"
truth "the landing says in 1 line per copy that the base holds 2 files of git-crypt and the merge 3" \
  [ "$(grep -F 'with no filter run' "$OUT" | grep -oE '(^|[^0-9])[0-9]+ files of git-crypt' | tr -dc '0-9\n')" = "$(printf '2\n3')" ]
truth "both runs of the enrolled check see EM_GATE_TIP as the reviewed tip and EM_GATE_BASE as main before the merge" \
  [ "$(cat "$T/env" 2> /dev/null)" = "$(printf 'tip=%s base=%s\ntip=%s base=%s' "$TIP_crypt" "$CRB" "$TIP_crypt" "$CRB")" ]
review_of cout "$TIP_cout"
M7="$(git -C "$E" rev-parse main)"
L7="$(lines_of "$LG")"
expect refused:"the filter git-crypt for src/x.sh" "an enrolled landing refuses a branch that puts a listed filter outside the prefixes" \
  "$S" "$E" cout "$ER" -- "${STORED[@]}"
truth "the enrolled landing refused for a path outside the prefixes left main, the ledger and the tree alone" \
  unchanged "$M7" "$L7"

jq '.target = "gone"' "$ECFG" > "$ECFG.new"
mv "$ECFG.new" "$ECFG"
review_of rec "$REC"
expect refused:"gone is not a local branch" "enrolled check-only refuses a target that is not a local branch" \
  "$S" --check-only "$E" rec "$ER"

EXPECTED=163
printf '%s of %s passed, %s failed\n' "$pass" "$EXPECTED" "$((EXPECTED - pass))"
[[ "$pass" -eq "$EXPECTED" ]]
