#!/usr/bin/env bash
# tmux status segment: RAM in use (app + wired + compressed), like Activity Monitor's "Memory Used".
# Uses vm_stat and sysctl only, so it is cheap enough to run every status-interval.
set -euo pipefail
total=$(sysctl -n hw.memsize 2>/dev/null) || { echo "RAM: ?"; exit 0; }
vm_stat 2>/dev/null | awk -v total="$total" '
  /page size of/                  { size = $8 }
  /^Anonymous pages/              { anon = $3 }
  /^Pages wired down/             { wired = $4 }
  /^Pages occupied by compressor/ { comp = $5 }
  /^Pages purgeable/              { purge = $3 }
  END {
    if (size == 0 || total == 0) { print "RAM: ?"; exit }
    used = (anon - purge + wired + comp) * size
    printf "RAM: %.0f%% %.1fG", used * 100 / total, used / 1073741824
  }'
