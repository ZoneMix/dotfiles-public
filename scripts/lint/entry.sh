# shellcheck shell=bash
# eng-mode is the 1 entry for engineering work, so everything it opens must be reachable from it and
# its own. Sourced by scripts/lint.sh, which defines fail, repo_files and SKILLS.

PLAYBOOK_MAX=150
JUDGMENT_MAX=90
WORKER_MAX=100
# The 2 plugins eng-mode replaced, and their mode. A credit to a person, such as @poteto, is fine.
REPLACED_RE='(pstack|mattpocock|poteto-(mode|agent))'
# Files that may name them: the notices, which credit them.
REPLACED_OK='/NOTICE\.md$'

# Fails file $1 past $2 lines, with the fix $3.
entry_size() {
  local n
  n="$(wc -l < "$1" | tr -d ' ')"
  [[ "$n" -le "$2" ]] || fail "$1 has $n lines, over $2; $3"
}

# Fails each .md file in eng-mode's folder $1 that SKILL.md does not link, or that runs past $2 lines.
entry_folder() {
  local em="$SKILLS/eng-mode" f found=0
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    found=1
    grep -qF "](${f#"$em"/})" "$em/SKILL.md" ||
      fail "$f is not linked from $em/SKILL.md, so no agent will open it; add its row, or move it under references/ and link it from the playbook that uses it"
    entry_size "$f" "$2" "keep the steps and move the detail to a reference"
  done < <(repo_files "^$em/$1/.+\.md$")
  [[ "$found" -eq 1 ]] || fail "$em/$1/ holds no .md file, so this check read nothing; restore the folder or update scripts/lint/entry.sh"
}

check_eng_mode_entry() {
  local em="$SKILLS/eng-mode" loc
  if [[ ! -f "$em/SKILL.md" || ! -f "$em/worker.md" ]]; then
    fail "$em/ needs SKILL.md and worker.md; the first routes the work, and the second holds the rules every spawned agent reads"
    return
  fi
  entry_folder playbooks "$PLAYBOOK_MAX"
  entry_folder judgment "$JUDGMENT_MAX"
  entry_size "$em/worker.md" "$WORKER_MAX" "every agent reads it in full, so keep only rules that bind all of them"
  grep -qF '](worker.md)' "$em/SKILL.md" || fail "$em/SKILL.md does not link worker.md, so the lead session never reads the rules it hands to its agents"
  while IFS= read -r loc; do
    fail "$loc names a plugin eng-mode replaced; point to the playbook that holds it now, since the plugin may not be installed"
  done < <(repo_files "^$SKILLS/.*\.(md|jsonl)$" | grep -vE "$REPLACED_OK" | tr '\n' '\0' | xargs -0 grep -nHoiE "${REPLACED_RE}[a-z:-]*" 2> /dev/null || true)
}
