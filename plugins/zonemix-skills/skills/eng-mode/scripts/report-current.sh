#!/usr/bin/env bash
# Usage: bash report-current.sh LEDGER. A staged check runner calls this before dispatch.
# Compare the launch and its position, not its timestamp. Reused names can have identical rows.
# shellcheck disable=SC2016 # jq variables
set -euo pipefail

report_fingerprint() {
  if command -v shasum > /dev/null 2>&1; then shasum -a 256; else sha256sum; fi | awk '{print $1}'
}

report_current() {
  local ledger="$1" current
  [[ -f "$ledger" && -n "${EM_REPORT_AGENT:-}" && "${EM_REPORT_GENERATION:-}" =~ ^[0-9a-f]{64}$ ]] || return 1
  current="$(jq -ecsS --arg a "$EM_REPORT_AGENT" '
    to_entries | map(select(.value.agent == $a and
      (.value.event == "launch" or (.value.event == "status" and
        (.value.status == "abandoned" or .value.status == "merged")))))
    | last | select(.value.event == "launch") | .value + {em_row: .key} | del(.reports)
  ' "$ledger" | report_fingerprint)" || return 1
  [[ "$current" == "$EM_REPORT_GENERATION" ]]
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  if [[ "$#" != 1 ]] || ! report_current "$1"; then
    printf '%s\n' 'report-current: launch changed or closed, or its identity cannot be verified; start no new stages' >&2
    exit 1
  fi
fi
