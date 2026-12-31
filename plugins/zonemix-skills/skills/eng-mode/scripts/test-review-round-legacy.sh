#!/usr/bin/env bash
# test-review-round-legacy.sh: contract test for a ticket whose round 1 opened before
# review-round.sh open needed a recorded boundary. It writes that round's ledger lines by hand into
# a scratch ledger of a clone enrolled with enroll.sh, then shows that record, check, redesign,
# fix-list and land answer as before, that merge-reviewed.sh lands the ticket, and that only a new
# open is refused. Scratch setup and case helpers come from lib/test-cases.sh.
# Usage: test-review-round-legacy.sh. Exits 1 unless every case passes.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
RR="$SCRIPTS/review-round.sh"
MERGE="$SCRIPTS/merge-reviewed.sh"
REPO="$T/repo" LEDGER="$T/records/ledger.jsonl" REVIEW="$T/review.md" NOTE="$T/note.md"
printf '%s\n' '# test deny list' 'denied@example.test' > "$T/deny"
export GIT_IDENTITY_DENY_FILE="$T/deny"
printf '%s\n' '# Note' 'Drop the retry loop.' > "$NOTE"

new_repo "$REPO"
git -C "$REPO" config user.email t@example.invalid
git -C "$REPO" config user.name t
"$ENROLL" "$REPO" --ledger "$LEDGER" > /dev/null
git -C "$REPO" switch -q -c legacy
printf 'one line\n' > "$REPO/legacy.txt"
TIP="$(commit_all "$REPO" legacy)"
printf 'land\n' > "$REPO/land.txt"
LAND="$(commit_all "$REPO" "land legacy")"
git -C "$REPO" switch -q main
git -C "$REPO" branch -q -f legacy "$TIP"

ledger() {
  # shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
  (. "$SCRIPTS/lib/eng-mode-lib.sh" && em_ledger_append "$LEDGER" "$1")
}
ledger '{"event": "launch", "agent": "b-legacy", "role": "builder", "ticket": "legacy", "branch": "legacy"}'
ledger "$(jq -nc --arg tip "$TIP" '{event: "review-open", agent: "coordinator", ticket: "legacy", round: 1, mode: "review", tip: $tip}')"

# rec <classes> <high> <verdict>: a review of round 1 of the ticket.
rec() {
  "$RR" record --repo "$REPO" --ticket legacy --round 1 --reviewer cold-1 --classes "$1" \
    --high "$2" --medium 0 --low 0 --verdict "$3" --tip "$TIP"
}

expect refused "record refuses a checklist ID on a round opened with no boundary" \
  "no boundary is recorded for legacy" rec lock-early 1 FAIL
expect ok "record takes an other: class on a round opened with no boundary" "recorded round 1 of legacy: PASS" \
  rec other:x 0 PASS
expect ok "check takes a class the ticket's review holds" "" \
  "$RR" check --repo "$REPO" --ticket legacy --class other:x --commit "$TIP"
expect ok "redesign takes a class the ticket's review holds" "" \
  "$RR" redesign --repo "$REPO" --ticket legacy --class other:x --file "$NOTE"
expect refused "fix-list after 1 round is refused as no fix list is due" "no fix list is due for legacy" \
  "$RR" fix-list --repo "$REPO" --ticket legacy --file "$NOTE"
expect ok "land records a land review of a tip after the round that passed" "PASS" \
  "$RR" land --repo "$REPO" --ticket legacy --tip "$LAND" --reviewer cold-1 --high 0 --medium 0 --low 0 --verdict PASS
expect refused "a new open of the ticket needs a recorded boundary" \
  "review-round.sh boundary --repo $REPO --ticket legacy --file <file>" \
  "$RR" open --repo "$REPO" --ticket legacy --tip "$TIP"
same "the refused open wrote no review-open line" "1" \
  jq -s '[.[] | select(.event == "review-open")] | length' "$LEDGER"

ledger "$(jq -nc --arg c "$TIP" '{event: "report", agent: "b-legacy", ticket: "legacy", branch: "legacy",
  commit: $c, gate: "pass", exit: 0, check_log: "/logs/\($c)-pass.log", log_sha256: "0", added_lines: 1}')"
printf '%s\n' 'VERDICT: PASS' "Reviewed-tip: $TIP" 'Ticket: legacy' 'Round: 1' > "$REVIEW"
expect ok "merge-reviewed.sh lands a ticket whose round 1 opened with no boundary" "Merged legacy" \
  "$MERGE" "$REPO" legacy "$REVIEW"
truth "main now holds the reviewed tip" git -C "$REPO" merge-base --is-ancestor "$TIP" main

finish 10
