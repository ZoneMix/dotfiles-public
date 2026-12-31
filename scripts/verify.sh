#!/usr/bin/env bash

PASS=0
WARN=0
FAIL=0

check_symlink() {
  if [[ -L "$1" ]]; then
    echo "  [OK] $1"
    PASS=$((PASS + 1))
  elif [[ -e "$1" ]]; then
    echo "  [WARN] $1 exists but is not a symlink"
    WARN=$((WARN + 1))
  else
    echo "  [FAIL] $1 missing"
    FAIL=$((FAIL + 1))
  fi
}

check_dir() {
  if [[ -d "$1" ]]; then
    echo "  [OK] $1"
    PASS=$((PASS + 1))
  else
    echo "  [WARN] $1 missing"
    WARN=$((WARN + 1))
  fi
}

check_file() {
  if [[ -f "$1" ]]; then
    echo "  [OK] $1"
    PASS=$((PASS + 1))
  else
    echo "  [WARN] $1 missing — $2"
    WARN=$((WARN + 1))
  fi
}

echo "Checking symlinks..."
check_symlink "$HOME/.zshrc"
check_symlink "$HOME/.zshenv"
check_symlink "$HOME/.p10k.zsh"
check_symlink "$HOME/.gitconfig"
check_symlink "$HOME/.config/git/ignore"
GIT_REPO="${DOTFILES:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
check_symlink "$HOME/.tmux.conf"
check_symlink "$HOME/.tmuxline.conf"
check_symlink "$HOME/.config/zsh/zshrc.sh"
check_symlink "$HOME/.config/zsh/custom/functions.zsh"
check_symlink "$HOME/.config/ghostty/config"
check_symlink "$HOME/.config/kitty/kitty.conf"
check_symlink "$HOME/.config/cmux/cmux.json"
check_symlink "$HOME/.config/yabai/yabairc"
check_symlink "$HOME/.config/skhd/skhdrc"
check_symlink "$HOME/.config/spacebar/spacebarrc"
check_symlink "$HOME/.config/nvim/init.lua"
check_symlink "$HOME/.agents/AGENTS.md"
check_symlink "$HOME/.claude/rules/common/testing.md"
check_symlink "$HOME/.pi/agent/extensions/skill-watch.ts"
check_symlink "$HOME/.config/rex/init.lua"

echo ""
echo "Checking harness instructions..."
for harness_file in "$HOME/.claude/AGENTS.md" "$HOME/.codex/AGENTS.md" "$HOME/.pi/agent/AGENTS.md"; do
  if [[ "$harness_file" -ef "$HOME/.agents/AGENTS.md" ]]; then
    echo "  [OK] $harness_file"
    PASS=$((PASS + 1))
  else
    echo "  [FAIL] $harness_file does not resolve to ~/.agents/AGENTS.md; run scripts/link.sh, or replace the file with a link if it is a copy"
    FAIL=$((FAIL + 1))
  fi
done
if [[ "$(cat "$HOME/.claude/CLAUDE.md" 2>/dev/null)" == "@AGENTS.md" ]]; then
  echo "  [OK] $HOME/.claude/CLAUDE.md"
  PASS=$((PASS + 1))
else
  echo "  [WARN] $HOME/.claude/CLAUDE.md is not the one-line @AGENTS.md import; Claude Code may not load the shared instructions"
  WARN=$((WARN + 1))
fi

echo ""
echo "Checking cloned repos..."
check_dir "$HOME/.config/zsh"
check_file "$HOME/.config/zsh/oh-my-zsh.sh" "oh-my-zsh not installed"
if [[ -d "$HOME/.config/zsh/custom/themes/powerlevel10k" || -d "$HOME/.config/zsh/themes/powerlevel10k" ]]; then
  echo "  [OK] powerlevel10k theme"
  PASS=$((PASS + 1))
else
  echo "  [WARN] powerlevel10k theme missing"
  WARN=$((WARN + 1))
fi
check_dir "$HOME/.config/zsh/custom/plugins/zsh-autosuggestions"
check_dir "$HOME/.config/zsh/custom/plugins/zsh-syntax-highlighting"
check_dir "$HOME/.tmux/plugins/tpm"

echo ""
echo "Checking secrets..."
check_file "$HOME/.profile.local" "populate with secrets from template"

echo ""
echo "Checking commands..."
for cmd in brew stow nvim tmux git gh; do
  if command -v "$cmd" &>/dev/null; then
    echo "  [OK] $cmd"
    PASS=$((PASS + 1))
  else
    echo "  [WARN] $cmd not found"
    WARN=$((WARN + 1))
  fi
done

echo ""
echo "Checking fonts..."
if system_profiler SPFontsDataType 2>/dev/null | grep -qi "JetBrainsMono Nerd"; then
  echo "  [OK] JetBrainsMono Nerd Font"
  PASS=$((PASS + 1))
else
  echo "  [WARN] JetBrainsMono Nerd Font not found — Ghostty/p10k need it"
  WARN=$((WARN + 1))
fi

echo ""
echo "Checking tmux status scripts..."
check_file "$HOME/.local/bin/cpu_percentage.sh" "tmux status bar will show blank"
check_file "$HOME/.local/bin/mem_percentage.sh" "tmux status bar will show blank"
check_file "$HOME/.local/bin/batt.sh" "tmux status bar will show blank"

echo ""
echo "Checking system scripts..."
for plist in local.dotfiles.cleanup-desktop local.dotfiles.cleanup-downloads local.dotfiles.cleanup-tmp local.dotfiles.rex-reap local.dotfiles.go-build-trim; do
  check_file "$HOME/Library/LaunchAgents/${plist}.plist" "launchd agent not installed"
done
check_file "$HOME/.local/bin/prose-lint" "run scripts/install-system.sh; the writing hooks call it"
if [[ "$(command -v gh)" == "$HOME/.local/bin/gh" ]]; then
  echo "  [OK] gh resolves to the prose-lint shim"
  PASS=$((PASS + 1))
else
  echo "  [WARN] gh resolves to $(command -v gh), not ~/.local/bin/gh, so GitHub bodies go unchecked; run scripts/install-system.sh and put ~/.local/bin before Homebrew on PATH"
  WARN=$((WARN + 1))
fi

echo ""

echo ""
echo "Checking that no Claude Code user skill hides a zonemix-skills skill..."
# Claude Code shows a same-named skill in ~/.claude/skills instead of the
# plugin's /zonemix-skills:<name>, so a flat copy or link there hides it.
SHADOWED=0
for skill_dir in "$GIT_REPO/plugins/zonemix-skills/skills"/*/; do
  name="$(basename "$skill_dir")"
  if [[ -e "$HOME/.claude/skills/$name" || -L "$HOME/.claude/skills/$name" ]]; then
    echo "  [FAIL] ~/.claude/skills/$name hides /zonemix-skills:$name in Claude Code; remove it (the plugin and ~/.agents/skills/$name keep the skill)"
    FAIL=$((FAIL + 1))
    SHADOWED=1
  fi
done
if [[ "$SHADOWED" -eq 0 ]]; then
  echo "  [OK] every zonemix-skills skill shows under its plugin prefix"
  PASS=$((PASS + 1))
fi

echo ""
echo "Checking zonemix-skills Cursor link..."
CURSOR_LINK="$HOME/.cursor/plugins/local/zonemix-skills"
if [[ -L "$CURSOR_LINK" && ! -e "$CURSOR_LINK" ]]; then
  echo "  [FAIL] $CURSOR_LINK dangles; rerun scripts/configure-claude-plugins.sh to relink it"
  FAIL=$((FAIL + 1))
elif [[ -e "$CURSOR_LINK" ]]; then
  echo "  [OK] $CURSOR_LINK"
  PASS=$((PASS + 1))
elif [[ -d "$HOME/.cursor/plugins/local" ]]; then
  echo "  [WARN] $CURSOR_LINK missing; rerun scripts/configure-claude-plugins.sh"
  WARN=$((WARN + 1))
else
  echo "  [INFO] Cursor local plugins folder not found (optional)"
fi

echo ""
echo "Checking that Pi and Codex read live zonemix-skills folders..."
STALE_SKILLS=0
for skill_dir in "$GIT_REPO/plugins/zonemix-skills/skills"/*/; do
  name="$(basename "$skill_dir")"
  if [[ ! -e "$HOME/.agents/skills/$name" ]]; then
    echo "  [FAIL] ~/.agents/skills/$name is missing or dead, so Pi and Codex cannot read $name; rerun scripts/configure-skill-links.sh"
    STALE_SKILLS=1
  fi
  for dir in "$HOME/.codex/skills" "$HOME/.cursor/skills"; do
    if [[ -L "$dir/$name" && ! -e "$dir/$name" ]]; then
      echo "  [FAIL] $dir/$name is a dead link; rerun scripts/configure-skill-links.sh"
      STALE_SKILLS=1
    fi
  done
done
if [[ -d "$HOME/.codex/plugins/cache/zonemix-dotfiles/zonemix-skills" ]]; then
  echo "  [FAIL] Codex holds a cached copy of zonemix-skills that goes stale on every edit; rerun scripts/configure-skill-links.sh"
  STALE_SKILLS=1
fi
if [[ "$STALE_SKILLS" -eq 0 ]]; then
  echo "  [OK] every zonemix-skills skill is read from this checkout"
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
fi

echo ""
echo "Checking Claude hooks..."
if [[ ! -f "$HOME/.claude/settings.json" ]] || ! command -v jq &>/dev/null; then
  echo "  [INFO] ~/.claude/settings.json or jq not found (optional)"
elif HOOKS_MISSING="$(bash "$(dirname "${BASH_SOURCE[0]}")/configure-claude-hooks.sh" --check)"; then
  echo "  [OK] every hook in system/claude-hooks.json is wired, every guard included"
  PASS=$((PASS + 1))
else
  printf '%s\n' "$HOOKS_MISSING" | sed 's/^/  [FAIL] not wired: /'
  echo "  [FAIL] a guard or writing hook is not wired, so nothing runs it; run scripts/configure-claude-hooks.sh"
  FAIL=$((FAIL + 1))
fi
if [[ -f "$HOME/.codex/hooks.json" ]] && command -v jq &>/dev/null; then
  if HOOKS_MISSING="$(CLAUDE_SETTINGS="$HOME/.codex/hooks.json" HOOKS_FRAGMENT="$GIT_REPO/system/codex-hooks.json" \
    bash "$(dirname "${BASH_SOURCE[0]}")/configure-claude-hooks.sh" --check)"; then
    echo "  [OK] every hook in system/codex-hooks.json is wired into ~/.codex/hooks.json"
    PASS=$((PASS + 1))
  else
    printf '%s\n' "$HOOKS_MISSING" | sed 's/^/  [FAIL] not wired in Codex: /'
    echo "  [FAIL] a Codex hook is not wired; run scripts/install-system.sh"
    FAIL=$((FAIL + 1))
  fi
fi

echo ""
echo "Checking Claude plugin marketplaces..."
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
if [[ ! -f "$CLAUDE_SETTINGS" ]] || ! command -v jq &>/dev/null; then
  echo "  [INFO] $CLAUDE_SETTINGS or jq not found (optional)"
else
  market=zonemix-dotfiles
  MARKET_PATH="$(jq -r --arg k "$market" '.extraKnownMarketplaces[$k].source | select(.source == "directory") | .path' "$CLAUDE_SETTINGS" 2>/dev/null || true)"
  if [[ -n "$MARKET_PATH" && -f "$MARKET_PATH/.claude-plugin/marketplace.json" ]]; then
    echo "  [OK] $market -> $MARKET_PATH"
    PASS=$((PASS + 1))
  elif jq -e --arg k "$market" '.extraKnownMarketplaces[$k]' "$CLAUDE_SETTINGS" &>/dev/null; then
    echo "  [FAIL] $market is not a directory marketplace holding .claude-plugin/marketplace.json; rerun scripts/configure-claude-plugins.sh"
    FAIL=$((FAIL + 1))
  else
    echo "  [WARN] $market is not registered; rerun scripts/configure-claude-plugins.sh"
    WARN=$((WARN + 1))
  fi
fi

echo ""
echo "Checking optional tools..."
for cmd in pyenv cargo node go; do
  if command -v "$cmd" &>/dev/null; then
    echo "  [OK] $cmd"
    PASS=$((PASS + 1))
  else
    echo "  [INFO] $cmd not found (optional)"
  fi
done

echo ""
echo "Checking macOS Spaces (yabai needs 'Displays have separate Spaces')..."
if [[ "$(defaults read com.apple.spaces spans-displays 2>/dev/null || echo 0)" == "1" ]]; then
  echo "  [WARN] Displays have separate Spaces is off; turn it on in System Settings > Desktop & Dock"
  WARN=$((WARN + 1))
else
  echo "  [OK] Displays have separate Spaces"
  PASS=$((PASS + 1))
fi

echo ""
echo "Running repo lint (scripts/lint.sh)..."
VERIFY_REPO="${DOTFILES:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if LINT_OUT="$(bash "$VERIFY_REPO/scripts/lint.sh" 2>&1)"; then
  printf '%s\n' "$LINT_OUT" | sed 's/^/  /'
  PASS=$((PASS + 1))
else
  printf '%s\n' "$LINT_OUT" | sed 's/^/  /'
  echo "  [FAIL] scripts/lint.sh failed; fix the failures above before committing"
  FAIL=$((FAIL + 1))
fi

echo ""
echo "Results: $PASS passed, $WARN warnings, $FAIL failures"
