#!/usr/bin/env bash
# review-round-repro.sh: the live repro behind a review's high findings, so a reviewer blocks only
# on what a run proved. It checks the shape of the file, not that the command was really run.
# Usage: sourced by review-round.sh, whose check_repro it defines. It reads that script's LEDGER and
# OPT_* values, sets REPRO and REPRO_SHA, and calls its die. repro_fields prints what the ledger
# line keeps of it.
# shellcheck disable=SC2034,SC2154 # the values above belong to review-round.sh
set -euo pipefail

# Refuses a high with no --repro where the config needs one, and any --repro that does not hold a
# "$ <command>" line with output after it. It keeps the file as repros/<sha256>.txt beside the ledger.
check_repro() {
  local need dir
  need="$(em_config "$OPT_repo" .require_repro)" || exit 1
  if [[ -z "$OPT_repro" ]]; then
    [[ "$OPT_high" -gt 0 && "$need" != false ]] || return 0
    die "the review found $OPT_high high but has no --repro, and this clone blocks only on what a run proved; run each high and pass --repro <file>, a file with a '\$ <command>' line and what it printed, or record what no run proves as a medium"
  fi
  [[ -f "$OPT_repro" && -s "$OPT_repro" ]] ||
    die "the repro file $OPT_repro is missing or empty; write the command that was run and its output there"
  awk '{ sub(/\r$/, "") } /^\$ *[^ ]/ { cmd = 1; next } cmd && NF { out = 1 } END { exit !out }' "$OPT_repro" ||
    die "the repro file $OPT_repro has no '\$ <command>' line with at least 1 line of output after it; write the command as it was run after '\$ ', then what it printed, or its exit status when it printed nothing"
  REPRO_SHA="$(if command -v shasum > /dev/null 2>&1; then shasum -a 256 < "$OPT_repro"; else sha256sum < "$OPT_repro"; fi | awk '{ print $1 }')"
  dir="$(dirname "$LEDGER")/repros"
  REPRO="$dir/$REPRO_SHA.txt"
  [[ ! "$OPT_repro" -ef "$REPRO" ]] || return 0
  if ! { mkdir -p "$dir" && cp "$OPT_repro" "$REPRO"; }; then die "can't keep the repro as $REPRO; read the error above"; fi
}

repro_fields() {
  jq -nc --arg repro "$REPRO" --arg sha "$REPRO_SHA" 'if $repro == "" then {} else {repro: $repro, repro_sha256: $sha} end'
}
