#!/usr/bin/env bash
# work-guard.sh: runs a test command and fails when it did no work, so a wrong path, a filter that
# matches nothing or a silent skip can't pass as green.
# Usage: work-guard.sh [--min N] [--count-re ERE] -- <test command...>
#        work-guard.sh --each [--min N] [--count-re ERE] -- <command...> [::: <command...>]...
# With --each, each command must pass and meet --min on its own. Stop at the first failure.
# It shows the command's output, stdout and stderr together, and counts the tests that ran, passed
# or failed, from the summary lines of pytest, unittest, jest, vitest, node:test, TAP, bats, bun,
# deno, go test -v, cargo test, cargo nextest, mocha, playwright, rspec, swift test and this repo's
# "N of M passed, K failed". Skipped, pending and todo tests are not counted. Counts from several
# summaries, as from a monorepo, are added. --count-re reads another runner: each line that matches
# the extended regex adds the first number inside the match, and no other line counts.
# It fails when fewer than N tests ran, 1 unless --min says more, and when it finds no count at all,
# as with go test without -v, since a run that shows no count has proved nothing. Set --min near the
# suite's size to catch a suite that shrinks.
# It can't see 1 empty suite within a combined command, a test that asserts nothing, or a printed
# line that is a whole summary in a runner's own form.
# Exit: the command's own status when that is not 0, else 1 when it did too little, else 0.
# shellcheck disable=SC2016 # COUNT_AWK is an awk program
set -euo pipefail

die() {
  printf 'work-guard: %s\n' "$*" >&2
  exit 1
}

# Prints how many tests ran by the summaries on stdin, or nothing when there is no summary. Each
# runner's own summary line is matched whole, so a test's name or skip reason that reads like one is
# not counted. TAP lines count only when no such line did, since node:test prints both, and a line of
# nothing but counts, from a runner not known here, only when neither did.
COUNT_AWK='
  function num(s) { match(s, /[0-9]+/); return substr(s, RSTART, RLENGTH) + 0 }
  function add(n) { ran += n; seen = 1 }
  # The sum of the numbers before each of the words in the line, as in "5 passed, 1 failed". It adds
  # how many it found to hits.
  function total(line, re, hit, n) {
    n = 0
    while (match(line, "[0-9]+ (" re ")([^A-Za-z]|$)")) {
      hit = substr(line, RSTART, RLENGTH)
      line = substr(line, RSTART + RLENGTH)
      n += num(hit)
      hits++
    }
    return n
  }
  BEGIN { all = "passed|failed|xfailed|xpassed|flaky" }
  { gsub(/\033\[[0-9;?]*[A-Za-z]/, ""); sub(/\r$/, "") }
  custom != "" { if (match($0, custom)) add(num(substr($0, RSTART, RLENGTH))); next }
  /^ *(Test Suites|Test Files|Suites|Snapshots)[: ]/ { next }
  /^=* *no tests ran/ { add(0); next }
  /^=* *[0-9]+ [a-z]+(, [0-9]+ [a-z]+)* in [0-9.]+ ?s/ { add(total($0, all)); next }
  /^Ran [0-9]+ tests? in / { add(num($0)); next }
  /^(OK|FAILED) \(.*skipped=[0-9]+/ { match($0, /skipped=[0-9]+/); add(-num(substr($0, RSTART, RLENGTH))); next }
  /^Tests: .*[0-9]+ total$/ { add(total($0, all)); next }
  /^ *Tests  +(no tests|[0-9]+ [a-z ]+( \| [0-9]+ [a-z ]+)* \([0-9]+\))/ { add(total($0, all)); next }
  /^[^A-Za-z0-9]*(pass|fail) [0-9]+$/ { add(num($0)); next }
  /^ *[0-9]+ (pass|fail)$/ { add(num($0)); next }
  /^ *--- (PASS|FAIL): / { add(1); next }
  /^ *--- SKIP: / { add(0); next }
  /^test result: / { add(total($0, "passed|failed")); next }
  /^ *Summary \[/ { add(total($0, "passed|failed")); next }
  /^ *[0-9]+ (passing|failing)( \([^)]*\))?$/ { add(num($0)); next }
  /^[0-9]+ examples?, [0-9]+ failures?/ {
    add(num($0))
    if (match($0, /[0-9]+ pending/)) add(-num(substr($0, RSTART, RLENGTH)))
    next
  }
  /^[ \t]*Executed [0-9]+ tests?, with / {
    n = num($0)
    if (match($0, /[0-9]+ tests? skipped/)) n -= num(substr($0, RSTART, RLENGTH))
    if (n > xctest) xctest = n
    seen = 1; next
  }
  /^[^A-Za-z0-9]*Test run with [0-9]+ tests?/ { add(num($0)); next }
  /^ *[0-9]+ (passed|failed|flaky|skipped|interrupted|did not run)( \([0-9.]+(ms|s|m|h)\))?$/ { add(total($0, all)); next }
  /^(ok|FAILED) \| [0-9]+ passed/ { add(total($0, "passed|failed")); next }
  /^([A-Za-z][^:]*: )?[0-9]+ of [0-9]+ (tests |cases )?passed/ {
    n = total(substr($0, index($0, "passed")), "failed")
    match($0, /[0-9]+ of [0-9]+ (tests |cases )?passed/)
    add(n + num(substr($0, RSTART, RLENGTH))); next
  }
  /^([A-Za-z][^:]*: )?[0-9]+ passed, [0-9]+ failed$/ { add(total($0, "passed|failed")); next }
  /^(not )?ok [0-9]+/ { tap_seen = 1; if (tolower($0) !~ /# *(skip|todo)/) tap++; next }
  /^1\.\.0/ { tap_seen = 1; next }
  /^[^A-Za-z0-9]*([A-Za-z][^:|]*[:|][^A-Za-z0-9]*)?[0-9]+ [a-z]+([^A-Za-z0-9]+[0-9]+ [a-z]+)*([^A-Za-z0-9]+(in )?[0-9.]+ ?[a-z]+)?[^A-Za-z0-9]*$/ {
    guess += total($0, all)
  }
  END {
    if (seen) print ran + xctest
    else if (tap_seen) print tap + 0
    else if (hits) print guess
  }'

main() {
  local min=1 re="" each=0 log arg size=0 start=1 suite=1 label=""
  while [[ $# -gt 0 && "$1" != -- ]]; do
    if [[ "$1" == --each ]]; then
      each=1
      shift
      continue
    fi
    [[ $# -ge 2 ]] || die "$1 needs a value"
    case "$1" in
      --min)
        [[ "$2" =~ ^[1-9][0-9]*$ ]] || die "--min must be a whole number above 0, not '$2'"
        min="$2"
        ;;
      --count-re)
        [[ -n "$2" ]] || die "--count-re needs a regex"
        re="$2"
        ;;
      *) die "unknown option $1; the options are --each, --min N and --count-re ERE" ;;
    esac
    shift 2
  done
  [[ $# -ge 2 || ( $# -eq 1 && $each == 1 ) ]] ||
    die "usage: work-guard.sh [--each] [--min N] [--count-re ERE] -- <command...> [::: <command...>]..."
  shift
  local sizes=("$#")
  if (( each )); then
    sizes=()
    for arg in "$@" :::; do
      if [[ "$arg" == ::: ]]; then
        (( size )) || die "suite $((${#sizes[@]} + 1)): empty command"
        sizes+=("$size")
        size=0
      else
        [[ $size != 0 || -n "$arg" ]] || die "suite $((${#sizes[@]} + 1)): empty command"
        size=$((size + 1))
      fi
    done
  fi
  log="$(mktemp "${TMPDIR:-/tmp}/work-guard.XXXXXX")" || die "can't make a file for the output"
  # shellcheck disable=SC2064 # the path is fixed now
  trap "rm -f $(printf %q "$log")" EXIT
  for size in "${sizes[@]}"; do
    if (( each )); then label="suite $suite: "; fi
    run_suite "$label" "$log" "$min" "$re" "${@:start:size}"
    start=$((start + size + 1))
    suite=$((suite + 1))
  done
}

run_suite() {
  local label="$1" log="$2" min="$3" re="$4" rc=0 ran
  shift 4
  local -a statuses
  "$@" 2>&1 | tee "$log" || {
    statuses=("${PIPESTATUS[@]}")
    rc=${statuses[0]}
    (( rc )) || die "${label}could not capture the command output"
  }
  if (( rc )); then
    [[ -z "$label" ]] || printf 'work-guard: %scommand exited with status %s\n' "$label" "$rc" >&2
    exit "$rc"
  fi
  ran="$(GUARD_RE="$re" LC_ALL=C awk 'BEGIN { custom = ENVIRON["GUARD_RE"] }'"$COUNT_AWK" "$log")" ||
    die "${label}the output could not be read for a count; check the --count-re regex"
  [[ -n "$ran" ]] ||
    die "${label}the command passed but its output shows no count of tests run, so it proves nothing; make the runner print its summary, as go test does with -v, or pass --count-re"
  [[ "$ran" -ge "$min" ]] ||
    die "${label}the command passed but ran $ran test(s), and at least $min must run; look for a wrong path, a filter that matches nothing, or skips"
  printf 'work-guard: %s%s test(s) ran\n' "$label" "$ran" >&2
}

main "$@"
