#!/usr/bin/env bash
# test-review-round-boundary.sh: contract test for the recorded boundary every round of
# review-round.sh needs, run against a scratch clone enrolled with enroll.sh. It shows that boundary
# refuses a path open could not read back whole, and that open refuses round 1 once the recorded
# file is removed or replaced by a folder. Scratch setup and case helpers come from
# lib/test-cases.sh, since test-review-round.sh may not grow.
# Usage: test-review-round-boundary.sh. Exits 1 unless every case passes.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/test-cases.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/test-cases.sh"
RR="$SCRIPTS/review-round.sh"
REPO="$T/repo" LEDGER="$T/records/ledger.jsonl" B="$T/boundary.md" NL="$T/nl"$'\n'"x.md"
new_repo "$REPO"
"$ENROLL" "$REPO" --ledger "$LEDGER" > /dev/null
printf '%s\n' '# Boundary' 'Callers that keep the answer: none' 'Choices made after the critique: none' \
  '## Checklist' '- lock-early: the lock is released before the write lands' > "$B"
cp "$B" "$NL"
TN="$T/tn.md"$'\n'
cp "$B" "$TN"
cp "$B" "$T/tn.md"
GONE="$T/gone.md"
cp "$B" "$GONE"
TIP="$(git -C "$REPO" rev-parse HEAD)"

expect refused "boundary refuses a path that holds a newline, naming the cause" "holds a newline" \
  "$RR" boundary --repo "$REPO" --ticket NL --file "$NL"
expect refused "boundary refuses a path that ends in a newline while the file without it exists, showing the newline" \
  "the path \$'$T/tn.md\\n' holds a newline" \
  "$RR" boundary --repo "$REPO" --ticket TN --file "$TN"
truth "the refused trailing-newline path is not recorded" \
  [ "$(jq -s '[.[] | select(.ticket == "TN")] | length' "$LEDGER" 2> /dev/null)" = 0 ]

"$RR" boundary --repo "$REPO" --ticket F --file "$GONE"
rm "$GONE"
expect refused "round 1 is refused once its recorded boundary file is removed" \
  "the boundary file $GONE recorded for F no longer exists" "$RR" open --repo "$REPO" --ticket F --tip "$TIP"
mkdir "$GONE"
expect refused "round 1 is refused once its recorded boundary file is replaced by a folder" \
  "the boundary file $GONE recorded for F no longer exists" "$RR" open --repo "$REPO" --ticket F --tip "$TIP"

finish 5
