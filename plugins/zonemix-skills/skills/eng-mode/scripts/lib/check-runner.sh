#!/usr/bin/env bash
# check-runner.sh: the check runner's shape, its place outside every worktree, and the file that
# holds it. That file, check-runners.json in the ledger's folder, maps each clone's main worktree to
# its runner's argv. It sits outside every worktree, unlike the clone's config in the git folder
# every builder writes to as it commits. Any process of the same user can still write it, so it
# keeps accidents out, not a process that means to change it.
# Usage: . "<eng-mode>/scripts/lib/check-runner.sh" after eng-mode-lib.sh, then call the em_* functions.
set -euo pipefail

# True when JSON $1 is a check runner: a non-empty array of non-empty strings with no control
# characters, the first an absolute path.
em_runner_ok() {
  printf '%s' "${1:-}" | jq -e 'type == "array" and length > 0
    and all(.[]; type == "string" and length > 0 and (explode | all(. > 31 and . != 127)))
    and (.[0] | startswith("/"))' > /dev/null 2>&1
}

# Prints $1, cut to 120 characters with ... after, so a refusal never echoes a huge value back.
em__clip() {
  if [[ "${#1}" -le 120 ]]; then printf '%s' "$1"; else printf '%s...' "${1:0:120}"; fi
}

# em__path_in <path> <worktree>...: prints the worktree and succeeds when path, path with its folder
# made physical, or the file it resolves to through links lies in one of the worktrees.
em__path_in() {
  local path="$1" real wt root form
  shift
  real="$(perl -MCwd=abs_path -e 'print abs_path($ARGV[0]) // $ARGV[0]' -- "$path" 2> /dev/null)" || real="$path"
  for wt in "$@"; do
    for root in "$wt" "$(cd "$wt" 2> /dev/null && pwd -P || printf '%s' "$wt")"; do
      for form in "$path" "$(em__lock_path "$path")" "$real"; do
        if [[ "$form" == "$root" || "$form" == "$root/"* ]]; then
          printf '%s\n' "$root"
          return 0
        fi
      done
    done
  done
  return 1
}

# em_runner_outside <repo> <runner json> [folder...]: fails, naming the word, when a word of the
# runner that is an absolute path lies in a worktree of repo or a folder given, or a relative word
# names a file or folder in one, since the runner starts in the report's clean copy, which holds
# the files a builder wrote.
em_runner_outside() {
  local repo="$1" word wt hit wts=("${@:3}")
  while IFS= read -r wt; do wts+=("$wt"); done < <(em__git "$repo" worktree list --porcelain | sed -n 's/^worktree //p')
  while IFS= read -r -d '' word; do
    if [[ "$word" == /* ]]; then
      hit="$(em__path_in "$word" ${wts[@]+"${wts[@]}"})" || continue
      em__err "the check runner's word $word lies in the worktree $hit of $repo, where a builder could rewrite it; put it in a folder outside every worktree"
      return 1
    fi
    for wt in ${wts[@]+"${wts[@]}"}; do
      [[ ! -e "$wt/$word" && ! -L "$wt/$word" ]] ||
        { em__err "the check runner's word $word names $wt/$word in a worktree of $repo, which a builder can write and the runner would read from its clean copy; name files outside every worktree by their absolute path"; return 1; }
    done
  done < <(printf '%s' "$2" | jq -j '.[] | (., "\u0000")')
}

# em_runner_valid <repo> <json> <what holds it>: fails, saying why, unless json is a check runner
# with no word in a worktree of repo.
em_runner_valid() {
  em_runner_ok "$2" ||
    { em__err "$3 must be a JSON array of non-empty strings with no control characters, whose first is the runner's absolute path, such as '[\"/usr/local/bin/gate-host-check\",\"--host\",\"gate1\"]', not '$(em__clip "$2")'"; return 1; }
  em_runner_outside "$1" "$2"
}

# Prints the check runner file beside repo $1's ledger.
em_runner_file() {
  local ledger
  ledger="$(em_ledger "${1:-}")" || return 1
  printf '%s/check-runners.json\n' "$(dirname "$ledger")"
}

# Prints repo $1's main worktree as a physical path, the key its check runner is filed under.
em_main_worktree() {
  local wt
  wt="$(em__git "${1:-}" worktree list --porcelain | awk 'NR == 1 { sub(/^worktree /, ""); print }')"
  (cd "$wt" 2> /dev/null && pwd -P) || { em__err "can't open the main worktree '$wt' of ${1:-}"; return 1; }
}

# Prints repo $1's check runner from the check runner file as compact JSON, whatever its type, or
# nothing when the file names none for it.
em_runner_of() {
  local file key
  file="$(em_runner_file "${1:-}")" || return 1
  [[ -e "$file" ]] || return 0
  key="$(em_main_worktree "$1")" || return 1
  jq -c --arg k "$key" 'if type != "object" then error("not an object") elif has($k) then .[$k] else empty end' \
    "$file" 2> /dev/null ||
    { em__err "$file is not a JSON object of check runners by main worktree; fix it, or move it aside and enrol again"; return 1; }
}

# em_runner_set <repo> <runner json, or empty to remove it>: files repo's check runner, under the
# file's lock, leaving every other clone's entry as it was.
em_runner_set() {
  local file key tmp rc=0
  file="$(em_runner_file "${1:-}")" || return 1
  key="$(em_main_worktree "$1")" || return 1
  em_lock "$file" || return 1
  tmp="$file.tmp.$$"
  { if [[ -s "$file" ]]; then cat "$file"; else printf '{}'; fi; } |
    jq --arg k "$key" --arg r "${2:-}" 'if $r == "" then del(.[$k]) else .[$k] = ($r | fromjson) end' > "$tmp" &&
    mv "$tmp" "$file" || rc=1
  rm -f "$tmp"
  em_unlock "$file" || rc=1
  [[ "$rc" -eq 0 ]] || em__err "can't write the check runner of $1 to $file; read the error above"
  return "$rc"
}

# Fails, saying how to move it, when repo $1's config still holds check_runner, a key that moved
# beside the ledger since any builder can write the config.
em_no_config_runner() {
  local has
  has="$(em_config "${1:-}" 'has("check_runner")')" || return 1
  [[ "$has" == false ]] ||
    { em__err "$(em_config_path "$1") still holds check_runner, which moved to check-runners.json beside the ledger, since any builder can write the config; move it with enroll.sh $1 --ledger <ledger> --force --check-runner '<argv json>', or drop it with --no-check-runner"; return 1; }
}
