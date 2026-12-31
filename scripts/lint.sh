#!/usr/bin/env bash
# lint.sh: the single entry point for this repo's static checks.
# Usage: scripts/lint.sh
# Exits 1 when any check fails. Warnings never fail; they list work for the owner.
# Checks read tracked files plus untracked files git does not ignore, so a new
# file is linted before its first commit. Nothing here needs the network.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILLS="plugins/zonemix-skills/skills"
FAILS=0
WARNS=0
FILES=""

fail() {
  printf '  [FAIL] %s\n' "$*"
  FAILS=$((FAILS + 1))
}

warn() {
  printf '  [WARN] %s\n' "$*"
  WARNS=$((WARNS + 1))
}

# Prints the repo-relative path of every tracked or unignored file that exists on disk.
list_repo_files() {
  local f
  while IFS= read -r f; do
    if [[ -e "$f" ]]; then printf '%s\n' "$f"; fi
  done < <(git ls-files --cached --others --exclude-standard | sort -u)
}

# Prints the repo files whose path matches the extended regex $1.
repo_files() {
  printf '%s\n' "$FILES" | grep -E "$1" || true
}

# True when word $1 appears in the space-separated list $2.
in_list() {
  case " $2 " in *" $1 "*) return 0 ;; esac
  return 1
}

run_check() {
  local title="$1" before=$FAILS
  shift
  printf '%s\n' "$title"
  "$@"
  if [[ $FAILS -eq $before ]]; then printf '  [OK]\n'; fi
}

# shellcheck source=scripts/lint/repo.sh
source "$ROOT/scripts/lint/repo.sh"
# shellcheck source=scripts/lint/shell.sh
source "$ROOT/scripts/lint/shell.sh"
# shellcheck source=scripts/lint/skills.sh
source "$ROOT/scripts/lint/skills.sh"
# shellcheck source=scripts/lint/entry.sh
source "$ROOT/scripts/lint/entry.sh"
# shellcheck source=scripts/lint/browsers.sh
source "$ROOT/scripts/lint/browsers.sh"

main() {
  cd "$ROOT"
  FILES="$(list_repo_files)"
  run_check "CLAUDE.md shims" check_claude_shims
  run_check "Stow packages" check_stow_packages
  run_check "Ignored paths" check_ignored_paths
  run_check "Templates" check_templates
  run_check "Rex PATH order" check_rex_path_last
  run_check "Plugin manifests" check_manifests
  run_check "Shell syntax" check_shell_syntax
  run_check "Script headers" check_script_headers
  run_check "Heredocs" check_heredocs
  run_check "Values on env command lines" check_env_argv
  run_check "Skill frontmatter" check_skill_frontmatter
  run_check "Skill sections" check_skill_sections
  run_check "Skill evals" check_skill_eval
  run_check "Skill sizes" check_skill_sizes
  run_check "Markdown links" check_md_links
  run_check "Unlinked references" check_reference_orphans
  run_check "Skill names" check_skill_tokens
  run_check "eng-mode entry" check_eng_mode_entry
  run_check "Frontend gate names" check_frontend_gate_names
  run_check "Browser launches" check_browser_launches
  run_check "System clipboard" check_no_clipboard
  run_check "Prose punctuation" check_prose_punctuation
  run_check "Secrets" check_secrets
  printf '\nLint: %d failure(s), %d warning(s)\n' "$FAILS" "$WARNS"
  [[ $FAILS -eq 0 ]]
}

main "$@"
