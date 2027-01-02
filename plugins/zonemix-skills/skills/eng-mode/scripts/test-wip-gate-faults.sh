#!/usr/bin/env bash
# test-wip-gate-faults.sh: wip-gate.sh under faults: racing launches, a launch whose steps fail or
# that is stopped midway, a report stopped by TERM, INT or HUP, and a report whose line can't be
# appended. Scratch repos, ledgers and slots come from lib/test-cases.sh, which removes them.
# Usage: test-wip-gate-faults.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # single-quoted strings are sh -c programs and jq filters
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"

Q="$T/q"
REPO="$Q/repo2"
LEDGER="$T/records2/ledger.jsonl"
REALGIT="$(type -P git)"
FAULT="$T/gitfault"
new_repo "$REPO"
"$ENROLL" "$REPO" --ledger "$LEDGER" --max-builders 1 > /dev/null
SLOW="$(jq -nc --arg m "$T/slow-started" '["sh", "-c", ": > \"$0\"; exec sleep 600", $m]')"
review() { launch "$1" '' '["true"]' --role reviewer --branch "rev/$1"; }

left_nothing() {
  truth "$1: the launch left no branch" no_branch "$REPO" "rev/$1"
  truth "$1: the launch left no folder" [ ! -e "$Q/repo2-wt-rev-$1" ]
  same "$1: the launch left no worktree registered" "$2" worktrees "$REPO"
  same "$1: the launch appended no line" "0" count_lines "$LEDGER" launch "$1"
}

# stop_during <agent> <marker> <TERM|INT> <pid|group> [VAR=value...]: starts a reviewer launch in a
# process group of its own with those variables set, sends the signal to its PID or to its whole
# group once a slowed make step writes the marker, and checks the launch left nothing behind.
stop_during() {
  local a="$1" mark="$2" sig="$3" to="$4" rc=0 code=143 before lp
  shift 4
  [[ "$sig" == TERM ]] || code=130
  before="$(worktrees "$REPO")"
  set -m
  env "$@" "$GATE" launch --repo "$REPO" --agent "$a" --role reviewer --ticket "T-$a" --branch "rev/$a" \
    --brief "$BRIEF" --claims '' --done-check '["true"]' > "$T/$a.out" 2>&1 &
  lp=$!
  set +m
  BG="$BG $lp"
  wait_for "$mark" || true
  if [[ "$to" == group ]]; then kill "-$sig" -- "-$lp" 2> /dev/null || true; else kill "-$sig" "$lp" 2> /dev/null || true; fi
  wait "$lp" || rc=$?
  truth "$a: $sig to the launch's $to during the slowed step exits $code" [ "$rc" -eq "$code" ]
  left_nothing "$a" "$before"
}

# git_fault <case pattern> <sh before> <sh after>: writes a git into $FAULT that, for a call whose
# words, space-padded, match the pattern, runs the first program, then the real git, then the
# second, whose exit becomes the call's. The gate runs git with hooks off, so faults go in here.
git_fault() {
  mkdir -p "$FAULT"
  printf '#!/bin/sh\ncase " $* " in %s) %s ;; esac\n"%s" "$@" || exit $?\ncase " $* " in %s) %s ;; esac\nexit 0\n' \
    "$1" "${2:-:}" "$REALGIT" "$1" "${3:-:}" > "$FAULT/git"
  chmod +x "$FAULT/git"
}

# faulted CMD...: CMD with $FAULT's git first on PATH.
faulted() {
  PATH="$FAULT:$PATH" "$@"
}

pids=""
for a in c1 c2; do
  launch "$a" "$a" "$SLOW" > "$T/race-$a.out" 2>&1 &
  pids="$pids $!"
done
won=0
for p in $pids; do if wait "$p"; then won=$((won + 1)); fi; done
truth "of two racing launches for the last place exactly one passes" [ "$won" -eq 1 ]
same "the race left one launch line" "1" count_lines "$LEDGER" launch
WIN=c1
LOSE=c2
if branch_exists "$REPO" feat/c2; then WIN=c2 LOSE=c1; fi
cp "$T/race-$LOSE.out" "$T/out"
has "the losing launch was refused at max_builders" "max_builders"

chmod 555 "$Q"
expect refused "a launch whose worktree folder cannot be made is refused" "nothing was recorded" review rv1
chmod 755 "$Q"
truth "the failed launch left no branch" no_branch "$REPO" rev/rv1
same "the failed launch appended nothing" "1" count_lines "$LEDGER" launch
same "the failed launch left no worktree registered" "2" worktrees "$REPO"

THEIRS="$Q/repo2-wt-rev-rv2"
git_fault '*" branch rev/rv2 "*' '' "mkdir -p '$THEIRS'; echo theirs > '$THEIRS/theirs.txt'"
expect refused "a worktree step that fails after another tool wrote into the folder is refused" "nothing was recorded" \
  faulted review rv2
truth "the undo left the other tool's file in place" [ -e "$THEIRS/theirs.txt" ]
truth "the undo removed the branch this launch made" no_branch "$REPO" rev/rv2
same "the undone launch appended nothing" "1" count_lines "$LEDGER" launch

chmod 444 "$LEDGER"
expect refused "a launch whose line cannot be appended is refused" "could not be appended" review rv3
chmod 644 "$LEDGER"
truth "the unappended launch left no branch" no_branch "$REPO" rev/rv3
truth "the unappended launch left no worktree folder" [ ! -e "$Q/repo2-wt-rev-rv3" ]

git_fault '*" worktree add "*rev-rv4*' '' ": > '$T/in-add'; sleep 3"
env PATH="$FAULT:$PATH" "$GATE" launch --repo "$REPO" --agent rv4 --role reviewer --ticket T-rv4 --branch rev/rv4 --brief "$BRIEF" \
  --claims '' --done-check '["true"]' > "$T/term-launch.out" 2>&1 &
LP=$!
BG="$BG $LP"
wait_for "$T/in-add" || true
kill -TERM "$LP" 2> /dev/null || true
rc=0
wait "$LP" || rc=$?
truth "a launch stopped with TERM during the worktree add exits 143" [ "$rc" -eq 143 ]
truth "the stopped launch left no branch" no_branch "$REPO" rev/rv4
truth "the stopped launch left no worktree folder" [ ! -e "$Q/repo2-wt-rev-rv4" ]
same "the stopped launch appended nothing" "1" count_lines "$LEDGER" launch
truth "the stopped launch released the ledger lock" [ ! -e "$LEDGER.lock" ]

git_fault '*" branch rev/rv5 "*' \
  ": > '$T/rt-prepared'; sleep 3; '$REALGIT' -C '$REPO' update-ref refs/heads/rev/rv5 HEAD; exit 128"
env PATH="$FAULT:$PATH" "$GATE" launch --repo "$REPO" --agent rv5 --role reviewer --ticket T-rv5 --branch rev/rv5 --brief "$BRIEF" \
  --claims '' --done-check '["true"]' > "$T/rv5.out" 2>&1 &
LP=$!
BG="$BG $LP"
wait_for "$T/rt-prepared" || true
kill -TERM "$LP" 2> /dev/null || true
rc=0
wait "$LP" || rc=$?
truth "a launch stopped with TERM while git branch fails exits 143" [ "$rc" -eq 143 ]
truth "the undo kept the same-named branch another tool made meanwhile" branch_exists "$REPO" rev/rv5
truth "the undo removed the folder this launch made" [ ! -e "$Q/repo2-wt-rev-rv5" ]
same "the launch stopped while git branch failed appended nothing" "1" count_lines "$LEDGER" launch

git_fault '*" branch rev/rv7 "*' ": > '$T/rv7-branch'; sleep 2"
stop_during rv7 "$T/rv7-branch" TERM pid PATH="$FAULT:$PATH"
expect ok "rv7: the same branch launches again after the stop" "" review rv7

mkdir -p "$T/slowmkdir"
printf '#!/bin/sh\ncase "$*" in *repo2-wt-rev-rv8) : > "%s"; sleep 2 ;; esac\nexec /bin/mkdir "$@"\n' \
  "$T/rv8-folder" > "$T/slowmkdir/mkdir"
chmod +x "$T/slowmkdir/mkdir"
stop_during rv8 "$T/rv8-folder" TERM pid PATH="$T/slowmkdir:$PATH"
expect ok "rv8: the same branch launches again after the stop" "" review rv8

printf '#!/bin/sh\ncase "$*" in *repo2-wt-rev-rv9) /bin/mkdir "$@"; : > "%s"; exec sleep 3 ;; esac\nexec /bin/mkdir "$@"\n' \
  "$T/rv9-made" > "$T/slowmkdir/mkdir"
stop_during rv9 "$T/rv9-made" TERM group PATH="$T/slowmkdir:$PATH"
expect ok "rv9: a mkdir killed after making the folder is undone, so the branch launches again" "" review rv9

mkdir -p "$T/termrmdir"
printf '#!/bin/sh\ncase "$1" in *ledger.jsonl.lock) [ -e "%s" ] || { : > "%s"; kill -TERM "$PPID"; sleep 1; } ;; esac\nexec /bin/rmdir "$@"\n' \
  "$T/rv10-term" "$T/rv10-term" > "$T/termrmdir/rmdir"
chmod +x "$T/termrmdir/rmdir"
expect ok "a TERM after the launch line is appended is held off until the launch says it launched" "Launched rv10" \
  env PATH="$T/termrmdir:$PATH" "$GATE" launch --repo "$REPO" --agent rv10 --role reviewer --ticket T-rv10 \
  --branch rev/rv10 --brief "$BRIEF" --claims '' --done-check '["true"]'
truth "the TERM reached the launch while it released the ledger lock" [ -e "$T/rv10-term" ]

for sig in TERM INT; do
  a="gw$sig"
  git_fault "*\" worktree add \"*rev-$a*" '' ": > '$T/$a-checkout'; sleep 3"
  stop_during "$a" "$T/$a-checkout" "$sig" group PATH="$FAULT:$PATH"
  expect ok "$a: the same branch launches again after the stop" "" review "$a"
done

git_fault '*" worktree add "*rev-gwfail*' '' 'exit 1'
before="$(worktrees "$REPO")"
expect refused "a worktree add that fails after making the worktree is undone" "was removed" faulted review gwfail
left_nothing gwfail "$before"
expect ok "gwfail: the same branch launches again after the failure" "" review gwfail

git_fault '*" branch rev/gbr "*' '' ": > '$T/gbr-committed'; sleep 3"
stop_during gbr "$T/gbr-committed" TERM group PATH="$FAULT:$PATH"
expect ok "gbr: the same branch launches again after the stop" "" review gbr

REFS="$REPO/.git/refs/heads/rev"
git_fault '*" worktree add "*rev-hl1*' '' \
  ": > '$REFS/hl1.lock'; (sleep 1; rm -f '$REFS/hl1.lock') > /dev/null 2>&1 & exit 1"
before="$(worktrees "$REPO")"
expect refused "an undo waits out a branch lock a dying git still holds" "was removed" faulted review hl1
left_nothing hl1 "$before"

git_fault '*" worktree add "*rev-hl2*' '' ": > '$REFS/hl2.lock'; exit 1"
expect refused "an undo that cannot delete the branch names it with its remove command" \
  "the branch rev/hl2, removed by git -C $REPO branch -D rev/hl2" faulted review hl2
lacks "an undo that left the branch does not say all was removed" "was removed"
rm -f "$REFS/hl2.lock"

HL3="$Q/repo2-wt-rev-hl3"
git_fault '*" worktree add "*rev-hl3*' '' \
  "printf initializing > \"\$('$REALGIT' -C '$HL3' rev-parse --absolute-git-dir)/locked\"; exit 1"
before="$(worktrees "$REPO")"
expect refused "an undo removes a worktree git left locked" "was removed" faulted review hl3
left_nothing hl3 "$before"

mkdir -p "$T/slowjq"
printf '#!/bin/sh\nif [ "$1" = -cs ] && [ ! -e "%s" ]; then : > "%s"; sleep 3; fi\nexec "%s" "$@"\n' \
  "$T/in-append" "$T/in-append" "$(command -v jq)" > "$T/slowjq/jq"
chmod +x "$T/slowjq/jq"
env PATH="$T/slowjq:$PATH" "$GATE" launch --repo "$REPO" --agent rv6 --role reviewer --ticket T-rv6 \
  --branch rev/rv6 --brief "$BRIEF" --claims '' --done-check '["true"]' > "$T/rv6.out" 2>&1 &
LP=$!
BG="$BG $LP"
wait_for "$T/in-append" || true
kill -TERM "$LP" 2> /dev/null || true
rc=0
wait "$LP" || rc=$?
truth "a TERM during the launch's append is held off, so the launch completes" [ "$rc" -eq 0 ]
truth "the completed launch kept its branch" branch_exists "$REPO" rev/rv6
same "the completed launch has its line" "1" count_lines "$LEDGER" launch rv6

WTW="$Q/repo2-wt-feat-$WIN"
printf 'w\n' > "$WTW/w.txt" || true
TIPW="$(commit_all "$WTW" "winner work")"
for sig in TERM:143 INT:130 HUP:129; do
  name="${sig%%:*}"
  code="${sig##*:}"
  rm -f "$T/slow-started"
  set -m
  TMPDIR="$T/tmp" "$GATE" report --repo "$REPO" --agent "$WIN" --commit "$TIPW" > "$T/sig.out" 2>&1 &
  RP=$!
  set +m
  BG="$BG $RP"
  wait_for "$T/slow-started" || true
  kill -"$name" "$RP" 2> /dev/null || true
  rc=0
  wait "$RP" || rc=$?
  truth "a report stopped with $name exits $code" [ "$rc" -eq "$code" ]
  same "the report stopped with $name removed its temp folder" "" ls -A "$T/tmp"
  same "the report stopped with $name left no temporary worktree" "0" detached "$REPO"
  same "the report stopped with $name freed its heavy slot" "0" slots_held
  same "the report stopped with $name recorded nothing" "0" count_lines "$LEDGER" report
done

review mv1 > /dev/null 2>&1 || true
printf 'm\n' > "$Q/repo2-wt-rev-mv1/m.txt" || true
TIPM="$(commit_all "$Q/repo2-wt-rev-mv1" "mv1 work")"
git_fault '*" upload-pack "*' "'$REALGIT' -C '$REPO' update-ref refs/heads/rev/mv1 '$(git -C "$REPO" rev-parse main)'"
expect refused "a branch moved off the reported commit before the gate fetches it is refused" \
  "the branch moved during the report" faulted report --agent mv1 --commit "$TIPM"
same "the report on a moved branch records nothing" "0" count_lines "$LEDGER" report mv1

review ca1 > /dev/null 2>&1 || true
printf 'c\n' > "$Q/repo2-wt-rev-ca1/c.txt" || true
TIPC="$(commit_all "$Q/repo2-wt-rev-ca1" "ca1 work")"
git_fault '*" check-attr "*' '' 'exit 1'
expect refused "a report whose filter attributes git fails to read is refused, never copied unchecked" \
  "could not read the filter attributes" faulted report --agent ca1 --commit "$TIPC"
same "the report whose filter attributes git failed to read records nothing" "0" count_lines "$LEDGER" report ca1

review rq > /dev/null 2>&1 || true
printf 'q\n' > "$Q/repo2-wt-rev-rq/q.txt" || true
TIPQ="$(commit_all "$Q/repo2-wt-rev-rq" "rq work")"
chmod 444 "$LEDGER"
expect refused "an uncertain report write requires checking the ledger before retrying" "inspect the ledger before retrying" \
  report --agent rq --commit "$TIPQ"
chmod 644 "$LEDGER"
same "the read-only ledger holds no report for the failed write" 0 count_lines "$LEDGER" report rq
truth "the failed write released the ledger lock" [ ! -e "$LEDGER.lock" ]

finish 104
