#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted jq filters use jq variables bound by --arg
# Registers the plugin marketplaces in Claude Code's settings and links zonemix-skills
# into Cursor. Sourced by post-install.sh on every install; safe to rerun.
#
# zonemix-skills: personal skills shipped from this repo as one plugin
# (/zonemix-skills:<skill>). Cursor links it in place; Claude Code and Codex run a
# cached copy, so plugins/README.md says how to refresh them after editing a skill.

CLAUDE_PLUGINS_CHANGED=0
PLUGINS_REPO="${DOTFILES:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
PLUGINS_MARKET="$PLUGINS_REPO/plugins"

# Rewrites settings file $1 through jq; the remaining arguments go to jq before the file.
# On a jq failure it leaves the file as it was and returns 1.
update_claude_settings() {
  local settings="$1"
  shift
  if ! jq "$@" "$settings" > "$settings.tmp"; then
    rm -f "$settings.tmp"
    echo "  [WARN] could not update $settings; check that it is valid JSON, then rerun" >&2
    return 1
  fi
  mv "$settings.tmp" "$settings"
  CLAUDE_PLUGINS_CHANGED=1
}

# Points marketplace $2 in settings $1 at directory $3, rewriting a stale path or source type.
register_marketplace() {
  local settings="$1" name="$2" path="$3"
  if jq -e --arg k "$name" --arg p "$path" \
    '.extraKnownMarketplaces[$k].source == {"source": "directory", "path": $p}' "$settings" &>/dev/null; then
    return 0
  fi
  echo "  Registering the $name local marketplace at $path..."
  update_claude_settings "$settings" --arg k "$name" --arg p "$path" \
    '.extraKnownMarketplaces[$k] = {"source": {"source": "directory", "path": $p}}'
}

# Registers this checkout's plugins/ and enables zonemix-skills unless the owner set it already.
configure_dotfiles_marketplace() {
  local settings="$1" market="$2" plugin="zonemix-skills@zonemix-dotfiles"
  if [[ ! -d "$market" ]]; then return 0; fi
  register_marketplace "$settings" zonemix-dotfiles "$market" || return 1
  if ! jq -e --arg k "$plugin" '.enabledPlugins[$k] != null' "$settings" &>/dev/null; then
    echo "  Enabling $plugin..."
    update_claude_settings "$settings" --arg k "$plugin" '.enabledPlugins[$k] = true'
  fi
}

configure_claude_plugin_settings() {
  local settings="$HOME/.claude/settings.json"
  if [[ ! -f "$settings" ]]; then
    echo "  No Claude settings.json found, skipping Claude plugin settings."
    return 0
  fi
  if ! command -v jq &>/dev/null; then
    echo "  jq not found, skipping Claude plugin settings."
    return 0
  fi
  configure_dotfiles_marketplace "$settings" "$PLUGINS_MARKET"
}

link_cursor_plugin() {
  local plugin="$PLUGINS_MARKET/zonemix-skills" link="$HOME/.cursor/plugins/local/zonemix-skills"
  if [[ ! -d "$plugin" || ! -d "$HOME/.cursor/plugins/local" ]]; then
    return 0
  fi
  # Relink a missing or dangling link, or one that points at another checkout, the way
  # register_marketplace repoints Claude, so both harnesses read the same plugin folder.
  if [[ -L "$link" && "$(readlink "$link")" == "$plugin" && -e "$link" ]]; then return 0; fi
  if [[ -e "$link" && ! -L "$link" ]]; then
    echo "  [WARN] $link is a real folder, not a link; left as it is" >&2
    return 0
  fi
  ln -sfn "$plugin" "$link"
  CLAUDE_PLUGINS_CHANGED=1
}

configure_plugins() {
  local settings_ok=1
  configure_claude_plugin_settings || settings_ok=0
  link_cursor_plugin
  if [[ $settings_ok -eq 1 && "$CLAUDE_PLUGINS_CHANGED" -eq 0 ]]; then
    echo "  Plugin settings already configured."
  fi
}

configure_plugins
