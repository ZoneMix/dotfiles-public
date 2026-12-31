#!/usr/bin/env bash
# shellcheck disable=SC2016 # check() evals each quoted test, so its variables expand then
# Tests that scripts/configure-skill-links.sh leaves Codex with no stale cached copy of the plugin, against a
# throwaway HOME and repo. It runs the real codex, so it skips when codex is not installed.
# Usage: system/tests/skill-links/codex.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
TOOL="$REPO/scripts/configure-skill-links.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd -P "$WORK" && pwd -P)"
REAL_CODEX="$(command -v codex || true)"
export HOME="$WORK/home" DOTFILES="$WORK/dotfiles" CODEX_HOME="$WORK/home/.codex"
SKILLS="$DOTFILES/plugins/zonemix-skills/skills"
mkdir -p "$SKILLS/alpha"
printf -- '---\nname: alpha\n---\n' > "$SKILLS/alpha/SKILL.md"

pass=0
fail=0
check() {
  if eval "$2"; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi
}

if [ -n "$REAL_CODEX" ]; then
  mkdir -p "$DOTFILES/plugins/.agents/plugins" "$SKILLS/../.codex-plugin"
  cp "$REPO/plugins/.agents/plugins/marketplace.json" "$DOTFILES/plugins/.agents/plugins/"
  cp "$REPO/plugins/zonemix-skills/.codex-plugin/plugin.json" "$SKILLS/../.codex-plugin/"
  CACHED="$CODEX_HOME/plugins/cache/zonemix-dotfiles/zonemix-skills/0.1.0"
  mkdir -p "$CACHED/skills/alpha"
  cp "$SKILLS/alpha/SKILL.md" "$CACHED/skills/alpha/"
  printf '[marketplaces.zonemix-dotfiles]\nsource_type = "local"\nsource = "%s"\n\n[plugins."zonemix-skills@zonemix-dotfiles"]\nenabled = true\n' \
    "$DOTFILES/plugins" > "$CODEX_HOME/config.toml"
  bash "$TOOL" > "$WORK/out" 2>&1
  check "Codex keeps no cached copy of the plugin" '[ ! -e "$CACHED" ]'
  check "Codex no longer lists the plugin as installed" '! grep -q "zonemix-skills@zonemix-dotfiles" "$CODEX_HOME/config.toml"'
  check "Codex keeps the marketplace" 'grep -q "marketplaces.zonemix-dotfiles" "$CODEX_HOME/config.toml"'
else
  echo "SKIP Codex cached-copy cases: codex is not installed"
fi

printf 'skill-links codex: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
