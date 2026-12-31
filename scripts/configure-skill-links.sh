#!/usr/bin/env bash
# configure-skill-links.sh: points every harness at the live zonemix-skills folder in this checkout, so an
# edited skill is what the next session reads. Run by post-install.sh on every install; safe to rerun.
#   - ~/.agents/skills/<name> links to each repo skill. Pi and Codex read skills there.
#   - A dead link named after a repo skill is removed from the Codex, Cursor, Claude and agents skills
#     folders, and so is a dead link into any checkout's zonemix-skills folder, which a removed or renamed
#     skill leaves behind. Links to other skills, live links and real folders are left as they are.
#   - Codex drops its cached copy of the plugin, which goes stale on every edit, and keeps reading the
#     ~/.agents/skills links instead. Undo: codex plugin add zonemix-skills@zonemix-dotfiles.
# Claude Code needs nothing here: it reads a directory marketplace's plugin from that folder, and Cursor
# reads the link configure-claude-plugins.sh makes.
set -euo pipefail

DOTFILES="${DOTFILES:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SKILLS="$DOTFILES/plugins/zonemix-skills/skills"
CODEX_DIR="${CODEX_HOME:-$HOME/.codex}"
PLUGIN="zonemix-skills@zonemix-dotfiles"

link_agents_skills() {
  local skill name link
  mkdir -p "$HOME/.agents/skills"
  for skill in "$SKILLS"/*/; do
    skill="${skill%/}" name="$(basename "$skill")" link="$HOME/.agents/skills/$name"
    [[ -f "$skill/SKILL.md" ]] || continue
    if [[ -L "$link" && "$(readlink "$link")" == "$skill" && -e "$link" ]]; then continue; fi
    if [[ -e "$link" && ! -L "$link" ]]; then
      echo "  [WARN] $link is a real folder, not a link to $skill; left as it is" >&2
      continue
    fi
    ln -sfn "$skill" "$link"
    echo "  Linked $link -> $skill"
  done
}

prune_dead_links() {
  local dir link
  for dir in "$CODEX_DIR/skills" "$HOME/.cursor/skills" "$HOME/.claude/skills" "$HOME/.agents/skills"; do
    for link in "$dir"/*; do
      [[ -L "$link" && ! -e "$link" ]] || continue
      [[ -d "$SKILLS/$(basename "$link")" || "$(readlink "$link")" == */plugins/zonemix-skills/skills/* ]] || continue
      rm -f "$link"
      echo "  Removed dead link $link"
    done
  done
}

drop_codex_plugin_copy() {
  [[ -d "$CODEX_DIR/plugins/cache/zonemix-dotfiles/zonemix-skills" ]] || return 0
  if ! command -v codex > /dev/null 2>&1; then
    echo "  [WARN] $CODEX_DIR holds a stale copy of $PLUGIN but codex is not on PATH; run: codex plugin remove $PLUGIN" >&2
    return 0
  fi
  if codex plugin remove "$PLUGIN" > /dev/null; then
    echo "  Removed Codex's cached copy of $PLUGIN; Codex reads the ~/.agents/skills links instead"
  else
    echo "  [WARN] codex plugin remove $PLUGIN failed, so Codex may still read a stale copy; rerun it by hand" >&2
  fi
}

[[ -d "$SKILLS" ]] || exit 0
link_agents_skills
prune_dead_links
drop_codex_plugin_copy
