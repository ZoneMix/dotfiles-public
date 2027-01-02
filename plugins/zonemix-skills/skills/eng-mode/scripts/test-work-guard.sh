#!/usr/bin/env bash
# test-work-guard.sh: contract test for work-guard.sh. Each runner's summary is a sample of its real
# output, printed by a stub, and node:test and unittest also run for real where they are installed.
# Scratch setup and case helpers come from lib/test-cases.sh.
# Usage: test-work-guard.sh. Exits 1 unless every case passes.
# shellcheck disable=SC2016 # sh -c expands its own words
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
W="$SCRIPTS/work-guard.sh"
ESC="$(printf '\033')"

# reads <count> <runner> <line>...: a passing command that prints the lines counts as that many tests.
reads() {
  local want="$1" name="$2"
  shift 2
  printf '%s\n' "$@" > "$T/sample"
  if [[ "$want" -gt 0 ]]; then
    expect ok "$name: $want ran" "work-guard: $want test(s) ran" "$W" -- cat "$T/sample"
  else
    expect refused "$name: a run of 0 tests fails" "ran 0 test(s)" "$W" -- cat "$T/sample"
  fi
}

reads 6 pytest '==== 1 failed, 5 passed, 2 skipped in 0.12s ===='
reads 0 "pytest with every test skipped" '==== 4 skipped in 0.01s ====' '==== 0 passed ===='
reads 0 "pytest that matched nothing" '==== no tests ran in 0.00s ===='
reads 3 unittest 'Ran 5 tests in 0.001s' '' 'OK (skipped=2)'
reads 0 "unittest with every test skipped" 'Ran 2 tests in 0.000s' '' 'OK (skipped=2)'
reads 7 jest 'Test Suites: 1 failed, 2 passed, 3 total' 'Tests:       1 failed, 4 skipped, 6 passed, 11 total' 'Snapshots:   9 passed, 9 total'
reads 0 "jest whose suites passed with no test" 'Test Suites: 2 passed, 2 total' 'Tests:       3 skipped, 0 passed, 3 total'
reads 5 "vitest, in colour" "${ESC}[2m Test Files ${ESC}[22m ${ESC}[1m${ESC}[32m1 passed${ESC}[39m${ESC}[22m (1)" \
  "${ESC}[2m      Tests ${ESC}[22m ${ESC}[1m${ESC}[32m5 passed${ESC}[39m${ESC}[22m | 2 skipped (7)"
reads 4 "node:test" 'ℹ tests 5' 'ℹ suites 1' 'ℹ pass 4' 'ℹ fail 0' 'ℹ skipped 1'
reads 4 "node:test as TAP, counted once" 'TAP version 13' 'ok 1 - a' 'ok 2 - b' '1..2' '# tests 4' '# pass 4' '# fail 0'
reads 2 "TAP with a skip" 'TAP version 14' 'ok 1 - a' 'ok 2 - b # SKIP no network' 'ok 3 - c' '1..3'
reads 0 "TAP with an empty plan" 'TAP version 14' '1..0'
reads 3 "go test -v" '=== RUN   TestA' '--- PASS: TestA (0.00s)' '    --- PASS: TestA/x (0.00s)' '--- SKIP: TestB (0.00s)' '--- PASS: TestC (0.00s)' 'ok  	pkg	0.01s'
reads 9 "cargo test, over 2 crates" 'test result: ok. 5 passed; 0 failed; 1 ignored; 0 measured; 0 filtered out; finished in 0.00s' \
  'test result: ok. 4 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s'
reads 0 "cargo test with a filter that matches nothing" 'test result: ok. 0 passed; 0 failed; 0 ignored; 0 measured; 12 filtered out'
reads 6 "cargo nextest" '     Summary [   0.012s] 6 tests run: 6 passed, 2 skipped'
reads 5 mocha '  5 passing (10ms)' '  2 pending'
reads 8 playwright '  2 skipped' '  8 passed (3.1s)'
reads 4 rspec '5 examples, 0 failures, 1 pending'
reads 3 bun ' 3 pass' ' 0 fail' 'Ran 3 tests across 1 file. [12.00ms]'
reads 3 deno 'ok | 3 passed | 0 failed (12ms)'
reads 4 "swift, whose nested totals are not added" "	 Executed 4 tests, with 0 failures (0 unexpected) in 0.001 (0.002) seconds" \
  "	 Executed 4 tests, with 0 failures (0 unexpected) in 0.001 (0.003) seconds"
reads 40 "this repo's own tests" '38 of 42 passed, 2 failed'
reads 0 "this repo's own tests with none run" '0 of 42 passed, 0 failed'

LIKE='until 3 failed logins lock'
reads 0 "unittest whose skip reason reads like a count" "test_a (t.T) ... skipped '$LIKE'" '' 'Ran 1 test in 0.000s' '' 'OK (skipped=1)'
reads 0 "pytest whose test name reads like a count" "t.py::test_a[$LIKE] SKIPPED (3 passed)" '==== 1 skipped in 0.01s ===='
reads 1 "jest whose test names read like counts" "  ✓ locks $LIKE (5 ms)" '  ○ skipped 9 passed' 'Tests:       1 skipped, 1 passed, 2 total'
reads 0 "vitest with no test that ran" " ↓ $LIKE" '      Tests  2 skipped (2)'
reads 0 "playwright whose skipped test reads like a count" "  -  1 $LIKE" '  1 skipped'
reads 0 "TAP whose skipped test reads like a count" 'TAP version 14' "ok 1 - $LIKE # SKIP" '# 4 passed by hand' '1..1'
reads 0 "go test -v whose log reads like a count" '    lock_test.go:9: 3 failed' '--- SKIP: TestLock (0.00s)'
reads 6 "a runner not known here, by a line of nothing but counts" 'Results: 5 passed, 1 failed (3.2s)'
printf '%s\n' "a test skipped $LIKE" 'done' > "$T/sample"
expect refused "a lookalike alone is no count" "shows no count of tests run" "$W" -- cat "$T/sample"

printf '%s\n' 'ok  	example/pkg	0.012s' '?   	example/other	[no test files]' > "$T/sample"
expect refused "a passing run that shows no count fails" "shows no count of tests run" "$W" -- cat "$T/sample"
expect refused "a passing command with no output fails" "shows no count of tests run" "$W" -- true
printf '==== 5 passed in 0.1s ====\n' > "$T/sample"
expect refused "fewer tests than --min fail" "ran 5 test(s), and at least 9 must run" "$W" --min 9 -- cat "$T/sample"
expect ok "as many tests as --min pass" "5 test(s) ran" "$W" --min 5 -- cat "$T/sample"
has "the command's output is shown" "==== 5 passed in 0.1s ===="
printf '%s\n' 'checked 12 routes' '1 passed' > "$T/sample"
expect ok "--count-re reads another runner, and only it" "12 test(s) ran" "$W" --count-re 'checked [0-9]+ routes' -- cat "$T/sample"
printf 'checked 0 routes\n' > "$T/sample"
expect refused "--count-re of 0 fails" "ran 0 test(s)" "$W" --count-re 'checked [0-9]+ routes' -- cat "$T/sample"
expect_code 7 "a failing command keeps its own status" "5 passed" "$W" -- sh -c 'echo "5 passed" >&2; exit 7'
expect refused "a --min of 0 is refused, since it would switch the guard off" "--min must be a whole number above 0" "$W" --min 0 -- true
expect refused "a missing command is refused" "usage: work-guard.sh" "$W" --min 2 --

expect ok "without --each the separator is an argument" "work-guard: 2 test(s) ran" \
  "$W" -- printf "%s\\n" "2 passed" ::: "1 skipped"
expect refused "a silent suite cannot reuse the preceding count" "suite 2: the command passed but its output shows no count" \
  "$W" --each -- echo "8 passed" ::: true
expect refused "the minimum applies to each custom summary" "suite 2: the command passed but ran 1 test(s), and at least 2" \
  "$W" --min 2 --each --count-re "checked [0-9]+ routes" -- echo "checked 3 routes" ::: echo "checked 1 routes"
expect refused "a passing suite cannot cover a skipped suite" "suite 2: the command passed but ran 0 test(s)" \
  "$W" --each -- echo "8 passed" ::: echo "1 skipped"
expect_code 7 "a passing line cannot hide a later failure" "suite 2: command exited with status 7" \
  "$W" --each -- echo "8 passed" ::: sh -c 'echo "5 passed" >&2; exit 7' ::: echo "9 passed"
has "the failing suite printed its passing line" "5 passed"
lacks "later suites stop at the first failure" "9 passed"
expect refused "a leading separator is refused" "suite 1: empty command" "$W" --each -- ::: echo "1 passed"
expect refused "a missing middle suite is refused" "suite 2: empty command" "$W" --each -- echo "1 passed" ::: ::: echo "1 passed"
expect refused "a trailing separator is refused" "suite 2: empty command" "$W" --each -- echo "1 passed" :::
lacks "malformed groups fail before any suite runs" "1 passed"
expect refused "an empty command name is refused" "suite 2: empty command" "$W" --each -- echo "1 passed" ::: ""
lacks "a blank command is rejected before starting work" "1 passed"
same "no output file is left behind" "0" bash -c 'find "$1" -name "work-guard.*" | wc -l | tr -d " "' _ "$TMPDIR"

printf '%s\n' "import test from 'node:test';" "test('a', () => {});" "test('b', { skip: true }, () => {});" > "$T/one.test.mjs"
printf '%s\n' "import test from 'node:test';" "test('b', { skip: true }, () => {});" > "$T/skip.test.mjs"
expect ok "a real node:test run is counted without its skip" "1 test(s) ran" "$W" -- node --test "$T/one.test.mjs"
expect refused "a real node:test run that skips everything fails" "ran 0 test(s)" "$W" -- node --test "$T/skip.test.mjs"
printf '%s\n' 'import unittest' 'class A(unittest.TestCase):' "    @unittest.skip('$LIKE')" '    def test_a(self): pass' > "$T/test_like.py"
expect refused "a real unittest run that skips all of it, for a reason that reads like a count, fails" "ran 0 test(s)" \
  "$W" -- python3 -m unittest discover -v -s "$T" -p 'test_like.py'
printf '%s\n' 'import unittest' 'class A(unittest.TestCase):' '    def test_a(self): pass' > "$T/test_one.py"
expect ok "a real unittest run is counted" "1 test(s) ran" "$W" -- python3 -m unittest discover -s "$T" -p 'test_one.py'

expect ok "both real suites meet their own minimum" "suite 2: 1 test(s) ran" \
  "$W" --each -- node --test "$T/one.test.mjs" ::: python3 -m unittest discover -s "$T" -p "test_one.py"
has "the real node suite has its own count" "suite 1: 1 test(s) ran"
expect refused "a real passing suite cannot cover a skipped node suite" "suite 2: the command passed but ran 0 test(s)" \
  "$W" --each -- python3 -m unittest discover -s "$T" -p "test_one.py" ::: node --test "$T/skip.test.mjs"

finish 64
