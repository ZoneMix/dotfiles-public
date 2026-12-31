#!/usr/bin/env bash
# shellcheck disable=SC2016 # check() evals each quoted test, so its variables expand then
# Tests for scripts/configure-skill-links.sh against a throwaway HOME and repo: every repo skill gets a
# live ~/.agents/skills link, dead links to repo skills are dropped from each harness's skills folder,
# other skills are left alone, and a rerun changes nothing. codex.sh covers Codex's cached copy of the plugin.
# Usage: system/tests/skill-links/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
TOOL="$REPO/scripts/configure-skill-links.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd -P "$WORK" && pwd -P)"
export HOME="$WORK/home" DOTFILES="$WORK/dotfiles" CODEX_HOME="$WORK/home/.codex"
SKILLS="$DOTFILES/plugins/zonemix-skills/skills"
mkdir -p "$SKILLS/alpha" "$SKILLS/beta" "$HOME/.agents/skills/own" "$HOME/.cursor/skills" "$CODEX_HOME/skills"
printf -- '---\nname: alpha\n---\n' > "$SKILLS/alpha/SKILL.md"
printf -- '---\nname: beta\n---\n' > "$SKILLS/beta/SKILL.md"
ln -s "$HOME/.claude/skills/alpha" "$HOME/.agents/skills/alpha"
ln -s "$HOME/.claude/skills/beta" "$CODEX_HOME/skills/beta"
ln -s "$HOME/.claude/skills/alpha" "$HOME/.cursor/skills/alpha"
ln -s "$HOME/gone/unrelated" "$CODEX_HOME/skills/unrelated"
ln -s "$SKILLS/alpha" "$CODEX_HOME/skills/alpha"
ln -s "$SKILLS/merged" "$HOME/.agents/skills/merged"

pass=0
fail=0
check() {
  if eval "$2"; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}
links_to() { [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ] && [ -e "$1" ]; }
links() { find "$1" -type l | sort | while IFS= read -r l; do printf '%s -> %s\n' "$l" "$(readlink "$l")"; done; }

bash "$TOOL" > "$WORK/out" 2>&1
check "a dead ~/.agents/skills link to a repo skill is pointed back at the repo" 'links_to "$HOME/.agents/skills/alpha" "$SKILLS/alpha"'
check "a repo skill with no ~/.agents/skills link gets one" 'links_to "$HOME/.agents/skills/beta" "$SKILLS/beta"'
check "a dead Codex skills link to a repo skill is removed" '[ ! -L "$CODEX_HOME/skills/beta" ]'
check "a dead Cursor skills link to a repo skill is removed" '[ ! -L "$HOME/.cursor/skills/alpha" ]'
check "a live link to a repo skill is kept" 'links_to "$CODEX_HOME/skills/alpha" "$SKILLS/alpha"'
check "a dead link left by a skill that was removed from the repo is removed" '[ ! -L "$HOME/.agents/skills/merged" ]'
check "a dead link that names no repo skill is left alone" '[ -L "$CODEX_HOME/skills/unrelated" ]'
check "a skill folder of its own in ~/.agents/skills is left alone" '[ -d "$HOME/.agents/skills/own" ] && [ ! -L "$HOME/.agents/skills/own" ]'
links "$HOME" > "$WORK/links-first"
bash "$TOOL" > "$WORK/out2" 2>&1
check "a rerun changes no link and reports nothing" '[ ! -s "$WORK/out2" ] && links "$HOME" | cmp -s - "$WORK/links-first"'

printf 'skill-links: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
