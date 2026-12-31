#!/usr/bin/env bash
# review-tally.sh: tally an enrolled clone's review finding classes across tickets, so a class that
# keeps coming back is named and moved to a check. It only reads the ledger.
# Usage: review-tally.sh --repo R [--min-tickets N]
# Prints a tab-separated line per class found in at least N tickets (2 by default), with no
# header: class, tickets, rounds, and state. Only review lines with 1 or more findings count. The
# class's first check line holds it, or its first redesign line when it has no check line. The
# state is held (no other ticket names the class in a review line after its first check line),
# redesigned (no other ticket does after its first redesign line, whose brief continues under a new
# ticket), recurs:<n> (n other tickets do, so that check or redesign does not carry it), or
# unchecked (neither line). other:<text> and <text> count as 1 class. Lines are sorted by tickets,
# most first, then by class.
# shellcheck disable=SC2016 # single-quoted strings are jq filters
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")/lib/eng-mode-lib.sh"

TALLY_JQ='
def name: sub("^other:"; "");
def found: ([.counts[]?] | add // 0) > 0;
def firsts($l; $event): [$l[] | select(.event == $event) | {c: (.class | name), i, t: .ticket}]
  | group_by(.c) | map({key: .[0].c, value: min_by(.i)}) | from_entries;
to_entries | map(.value + {i: .key}) as $l
| firsts($l; "check") as $check | firsts($l; "redesign") as $redesign
| [$l[] | select(.event == "review" and found) as $r | $r.classes[]? | {c: name, t: $r.ticket, n: $r.round, i: $r.i}]
| group_by(.c)
| map(.[0].c as $c | $check[$c] as $k | {c: $c, tickets: (map(.t) | unique | length),
    rounds: (map([.t, .n]) | unique | length),
    state: (($k // $redesign[$c]) as $h
            | if $h then ([.[] | select(.i > $h.i and .t != $h.t) | .t] | unique | length) as $after
              | if $after > 0 then "recurs:\($after)" elif $k then "held" else "redesigned" end
              else "unchecked" end)})
| map(select(.tickets >= $min)) | sort_by(-.tickets, .c)[]
| [.c, .tickets, .rounds, .state] | map(tostring) | join("\t")'

die() {
  em_die review-tally "$*"
}

main() {
  local repo="" min=2 ledger
  while [[ $# -gt 0 ]]; do
    [[ $# -ge 2 ]] || die "usage: review-tally.sh --repo R [--min-tickets N]"
    case "$1" in
      --repo) repo="$2" ;;
      --min-tickets) min="$2" ;;
      *) die "usage: review-tally.sh --repo R [--min-tickets N]" ;;
    esac
    shift 2
  done
  [[ -n "$repo" ]] || die "usage: review-tally.sh --repo R [--min-tickets N]"
  [[ "$min" =~ ^[0-9]+$ && "$((10#$min))" -ge 1 ]] || die "--min-tickets must be a whole number of 1 or more, not '$min'"
  ledger="$(em_ledger "$repo")" || exit 1
  [[ -f "$ledger" ]] || die "the ledger $ledger does not exist, so $repo has no review on record; record a review with review-round.sh first, or point enroll.sh $repo --ledger <file> --force at the right file"
  em_ledger_query "$ledger" "$TALLY_JQ" -r --argjson min "$((10#$min))" ||
    die "jq could not read the ledger $ledger; repair or remove that line, the one jq names above, and run the tally again"
}

main "$@"
