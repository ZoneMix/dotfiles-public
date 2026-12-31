#!/usr/bin/env bash
set -euo pipefail
pmset -g batt 2>/dev/null | awk '/InternalBattery/ {gsub(/;/,""); printf "BAT: %s", $3}'
