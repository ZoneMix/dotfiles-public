#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted jq filters use jq variables bound by --arg
# Merges the tracked hook entries in system/claude-hooks.json into Claude Code's settings.json, so every
# guard and writing hook this repo ships is wired. It only adds: an entry already present under the same
# event and matcher is left alone, and entries the file does not list (project hooks) are never touched.
# Safe to rerun. Usage:
#   scripts/configure-claude-hooks.sh           merge, keeping a .bak copy of the settings file
#   scripts/configure-claude-hooks.sh --check   list fragment entries missing from settings; exit 1 if any
# CLAUDE_SETTINGS overrides the settings path (default ~/.claude/settings.json). Codex's ~/.codex/hooks.json
# has the same shape, so install-system.sh merges system/codex-hooks.json into it with HOOKS_FRAGMENT.
set -euo pipefail

DOTFILES="${DOTFILES:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
FRAGMENT="${HOOKS_FRAGMENT:-$DOTFILES/system/claude-hooks.json}"
SETTINGS="${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"

# Each fragment entry as {event, matcher, hook}, with ~/ expanded to $HOME.
ENTRIES='[to_entries[] | .key as $ev | .value[] | (.matcher // "") as $m | .hooks[]
  | {event: $ev, matcher: $m, hook: (.command |= gsub("~/"; $home + "/"))}]'
PRESENT='def present($e): [(.hooks[$e.event] // [])[] | select((.matcher // "") == $e.matcher) | .hooks[]?.command]
  | index($e.hook.command) != null;'

if ! command -v jq > /dev/null 2>&1; then
  echo "configure-claude-hooks: jq not found; brew install jq" >&2
  exit 1
fi
if [[ ! -f "$SETTINGS" ]]; then
  echo "configure-claude-hooks: no $SETTINGS; start Claude Code once, then rerun" >&2
  exit 1
fi

entries="$(jq --arg home "$HOME" "$ENTRIES" "$FRAGMENT")"

if [[ "${1:-}" == --check ]]; then
  missing="$(jq -r --argjson es "$entries" "$PRESENT"'
    . as $s | $es[] | . as $e | select(($s | present($e)) | not) | "\(.event)\(if .matcher != "" then " [" + .matcher + "]" else "" end): \(.hook.command)"' \
    "$SETTINGS")"
  if [[ -n "$missing" ]]; then
    printf '%s\n' "$missing"
    exit 1
  fi
  exit 0
fi

merged="$(jq --argjson es "$entries" "$PRESENT"'
  reduce $es[] as $e (.;
    if present($e) then .
    elif any((.hooks[$e.event] // [])[]; (.matcher // "") == $e.matcher) then
      (.hooks[$e.event] | map((.matcher // "") == $e.matcher) | index(true)) as $i
        | .hooks[$e.event][$i].hooks += [$e.hook]
    else
      .hooks[$e.event] = ((.hooks[$e.event] // [])
        + [(if $e.matcher != "" then {matcher: $e.matcher} else {} end) + {hooks: [$e.hook]}])
    end)' "$SETTINGS")"

if [[ "$merged" == "$(jq . "$SETTINGS")" ]]; then
  echo "  Claude hooks already wired."
  exit 0
fi
cp "$SETTINGS" "$SETTINGS.bak"
printf '%s\n' "$merged" > "$SETTINGS.tmp"
mv "$SETTINGS.tmp" "$SETTINGS"
echo "  Wired the missing Claude hooks into $SETTINGS (previous copy: $SETTINGS.bak)."
