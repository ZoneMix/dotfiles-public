#!/usr/bin/env bash
# Trims the shared Go build cache, which the agent fleets regrow by tens of
# gigabytes a day. It deletes only entries no build has touched for a day:
# Go refreshes an entry's modification time when a build uses it, so an
# entry a running build needs is never older than that.
set -euo pipefail
cache="${GOCACHE:-$HOME/Library/Caches/go-build}"
[ -d "$cache" ] || exit 0
before=$(du -sk "$cache" 2>/dev/null | cut -f1) || true
find "$cache" -type f -mmin +1440 -delete 2>/dev/null || true
find "$cache" -mindepth 1 -type d -empty -delete 2>/dev/null || true
after=$(du -sk "$cache" 2>/dev/null | cut -f1) || true
printf '%s go-build-trim: %s KiB before, %s KiB after\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$before" "$after"
