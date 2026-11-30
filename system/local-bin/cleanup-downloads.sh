#!/usr/bin/env bash
# cleanup-downloads.sh: Auto-clean ~/Downloads on a schedule
# Deletes files older than 30 days and short-lived installer/calendar/pass files older than 7 days.

set -euo pipefail

DOWNLOADS="$HOME/Downloads"
LOG="$HOME/.local/share/cleanup-downloads.log"
mkdir -p "$(dirname "$LOG")"

DAYS_OLD=30
NOW=$(date "+%Y-%m-%d %H:%M:%S")

echo "[$NOW] Cleanup started" >> "$LOG"

# Skip list (never touch these)
skip_pattern="AGENTS\.md|CLAUDE\.md|\.DS_Store|\.localized"

# --- Phase 1: Delete short-lived downloads older than 7 days ---

while IFS= read -r -d '' f; do
    basename_f=$(basename "$f")
    rm -f "$f"
    echo "[$NOW] DELETED (7d short-lived) $basename_f" >> "$LOG"
done < <(find "$DOWNLOADS" -maxdepth 1 -type f \( -name "*.ics" -o -name "*.dmg" -o -name "*.exe" -o -name "*.pkpass" \) -mtime +7 -print0)

# --- Phase 2: Delete anything older than 30 days ---

while IFS= read -r -d '' f; do
    basename_f=$(basename "$f")
    if echo "$basename_f" | grep -qE "$skip_pattern"; then
        continue
    fi
    rm -rf "$f"
    echo "[$NOW] DELETED (${DAYS_OLD}d old) $basename_f" >> "$LOG"
done < <(find "$DOWNLOADS" -maxdepth 1 -mindepth 1 -mtime +${DAYS_OLD} -print0)

# --- Phase 3: Remove empty 0-byte files (broken downloads) ---

while IFS= read -r -d '' f; do
    basename_f=$(basename "$f")
    if echo "$basename_f" | grep -qE "$skip_pattern"; then
        continue
    fi
    rm -f "$f"
    echo "[$NOW] DELETED (empty) $basename_f" >> "$LOG"
done < <(find "$DOWNLOADS" -maxdepth 1 -type f -empty -print0)

# --- Phase 4: Deduplicate "(1)" style files older than 7 days ---

while IFS= read -r -d '' f; do
    basename_f=$(basename "$f")
    rm -f "$f"
    echo "[$NOW] DELETED (duplicate) $basename_f" >> "$LOG"
done < <(find "$DOWNLOADS" -maxdepth 1 -type f \( -name "* (1)*" -o -name "* (2)*" -o -name "* (3)*" -o -name "* (4)*" -o -name "* (5)*" \) -mtime +7 -print0)

# Trim log to last 500 lines
if [[ -f "$LOG" ]]; then
    tail -500 "$LOG" > "${LOG}.tmp" && mv "${LOG}.tmp" "$LOG"
fi

echo "[$NOW] Cleanup complete" >> "$LOG"
