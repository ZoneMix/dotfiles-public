#!/usr/bin/env bash
# Stand-in for lsappinfo: the visible apps, front to back, are the pids in $MOCK_FRONT_PIDS.
set -euo pipefail
case "${1:-}" in
  visibleProcessList)
    for pid in ${MOCK_FRONT_PIDS:-}; do printf 'ASN:0x0-0x%s-"app%s": ' "$pid" "$pid"; done
    echo ;;
  info) printf '    pid = %s !cgsConnection\n' "$(printf '%s' "${4:-}" | sed 's/^ASN:0x0-0x//')" ;;
  *) exit 1 ;;
esac
