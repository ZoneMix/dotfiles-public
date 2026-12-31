#!/usr/bin/env bash
# test-check-stored.sh: the done-check the gate's filter tests run in a copy. It passes when every
# tracked file holds the bytes git stores for it, and prints how many files it compared. Given a
# file, it first appends "tip=<EM_GATE_TIP> base=<EM_GATE_BASE>" to it, so a test can read what the
# gate told each run of the check.
# Usage: test-check-stored.sh [<file>]
set -euo pipefail
[[ -z "${1:-}" ]] || printf 'tip=%s base=%s\n' "${EM_GATE_TIP:-}" "${EM_GATE_BASE:-}" >> "$1"
want="$(git ls-files --format='%(objectname)')"
got="$(git ls-files -z | xargs -0 git hash-object --no-filters --)"
[[ -n "$want" && "$want" == "$got" ]] || { printf 'the copy does not hold the bytes git stores\n'; exit 1; }
printf '%s files hold the bytes git stores\n' "$(printf '%s\n' "$want" | wc -l | tr -d ' ')"
