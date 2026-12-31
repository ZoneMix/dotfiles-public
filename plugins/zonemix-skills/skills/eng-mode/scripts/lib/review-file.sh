#!/usr/bin/env bash
# review-file.sh: reads the lines of a review file that merge-reviewed.sh and land-queue.sh both act on.
# Usage: . "<eng-mode>/scripts/lib/review-file.sh", then call the functions.
set -euo pipefail

# Prints the words after each of the review file's "Lands:" lines, 1 line each.
lands_of() {
  awk '{ sub(/\r$/, "") } $1 == "Lands:" { $1 = ""; sub(/^[[:space:]]+/, ""); print }' "$1"
}

# malformed_rulings <review-file> <rule>: prints a clause for each Ruling: line of the rule that
# does not name exactly 1 decision.
malformed_rulings() {
  awk -v r="$2" '{ sub(/\r$/, "") } $1 == "Ruling:" && $2 == r && NF != 3 {
    printf "; line %d, \"%s\", is not of the form \"Ruling: %s <decision-id>\"", NR, $0, r }' "$1"
}
