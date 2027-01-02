#!/usr/bin/env bash
# survey.sh: show where a project stands before eng-mode joins it: what is in flight, the rules it
# has, the checks it can run, what is missing and where to start. It only reads: it takes no git
# lock, starts no hook, file monitor or signature check, and runs no script of the project. Git still
# applies a filter set up in the clone's own config, as any git status does.
# Usage: survey.sh [folder]
# Prints "area: fact" lines, then "start:" lines, most urgent first. It reads names and manifests at
# the project's root, so "none found" means not found there, never that the project has none.
set -euo pipefail
# shellcheck source=SCRIPTDIR/lib/eng-mode-lib.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")/lib/eng-mode-lib.sh"
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_PREFIX
ROOT="" GITDIR="" TARGET="" BRANCH="" CHECKS="" START="" SHALLOW=0
QUIET=(--no-optional-locks -c core.fsmonitor=false -c core.hooksPath=/dev/null -c log.showSignature=false)
CHECK_NAMES='(test|lint|check|type|fmt|format|verify|e2e|ci|build)'
RULE_PATHS="AGENTS.md AGENTS.local.md CLAUDE.md CLAUDE.local.md GEMINI.md .cursorrules .cursor/rules .claude/rules
  .claude/skills .agents/skills .github/copilot-instructions.md CONTRIBUTING.md CONTEXT.md docs/project-goals.md docs/adr
  docs/adrs docs/decisions docs/agents .scratch design-system docs/design-system"
HOOK_PATHS=".husky .githooks .pre-commit-config.yaml lefthook.yml lefthook.yaml"
CI_PATHS=".github/workflows .gitlab-ci.yml .circleci .buildkite azure-pipelines.yml Jenkinsfile"

g() {
  command git "${QUIET[@]}" -C "$ROOT" "$@"
}

say() {
  printf '%s: %s\n' "$1" "$2"
}

start() {
  START="$START$1"$'\n'
}

count() {
  wc -l | tr -d ' '
}

# newest <folder>: the time in UTC and the age in minutes of the newest uncommitted file in a worktree.
newest() {
  local dir="$1" at flags="-f %m"
  stat -c %Y / > /dev/null 2>&1 && flags="-c %Y"
  # shellcheck disable=SC2086 # flags is 2 words
  at="$(cd "$dir" && { command git "${QUIET[@]}" diff --name-only --relative -z HEAD 2> /dev/null || true
    command git "${QUIET[@]}" ls-files -z -o --exclude-standard; } |
    xargs -0 stat $flags 2> /dev/null | sort -n | tail -1 || true)"
  [[ -n "$at" ]] || return 0
  jq -rn --argjson at "$at" '"\($at | todate) \(((now - $at) / 60) | floor)"'
}

find_target() {
  local ref
  TARGET="$(em_config "$ROOT" '.target // empty' 2> /dev/null || true)"
  [[ -n "$TARGET" ]] && return 0
  ref="$(g symbolic-ref -q --short refs/remotes/origin/HEAD || true)"
  for TARGET in "$ref" main master trunk develop; do
    [[ -n "$TARGET" ]] && g rev-parse -q --verify "$TARGET^{commit}" > /dev/null && return 0
  done
  TARGET=""
}

operation() {
  local pair
  for pair in MERGE_HEAD:merge rebase-merge:rebase rebase-apply:rebase CHERRY_PICK_HEAD:cherry-pick REVERT_HEAD:revert BISECT_LOG:bisect; do
    [[ -e "$GITDIR/${pair%%:*}" ]] || continue
    say "in flight" "a ${pair#*:} is half done"
    start "a ${pair#*:} is half done. Find out whose it is, then finish it or back it out before anything else"
    return 0
  done
}

where() {
  local ahead behind up=""
  BRANCH="$(g symbolic-ref -q --short HEAD || true)"
  if ! g rev-parse -q --verify HEAD > /dev/null; then
    say branch "${BRANCH:-detached}, with no commits yet"
    return 0
  fi
  say branch "${BRANCH:-detached at $(g rev-parse --short HEAD)}, last commit $(TZ=UTC g log -1 --format=%cd --date=format-local:%Y-%m-%dT%H:%M:%SZ)"
  find_target
  if [[ -n "$TARGET" && "$(g rev-parse --is-shallow-repository)" == true ]]; then
    SHALLOW=1
    say target "$TARGET. The clone is shallow, so ahead and behind can't be counted"
  elif [[ -n "$TARGET" ]]; then
    ahead="$(g rev-list --count "$TARGET..HEAD")"
    behind="$(g rev-list --count "HEAD..$TARGET")"
    say target "$TARGET, $ahead ahead and $behind behind"
  fi
  [[ -z "$BRANCH" ]] || up="$(g for-each-ref --format='%(upstream:short)' "refs/heads/$BRANCH")"
  [[ -z "$BRANCH" || -n "$up" ]] || up="$(g for-each-ref --count=1 --format='%(refname:short)' "refs/remotes/*/$BRANCH")"
  if [[ -n "$up" ]] && g rev-parse -q --verify "$up" > /dev/null; then
    say pushed "$up, $(g rev-list --count "$up..HEAD") commits not pushed"
  else
    say pushed "no copy of this branch on a remote, as of the last fetch"
  fi
  say identity "$(command git -C "$ROOT" config user.email || printf 'none set')"
}

changes() {
  local all conflicts staged new age when
  all="$(g status --porcelain | count)"
  [[ "$all" -gt 0 ]] || { say changes "none uncommitted"; return 0; }
  conflicts="$(g diff --name-only --diff-filter=U | count)"
  staged="$(g diff --cached --name-only | count)"
  new="$(g status --porcelain | grep -c '^??' || true)"
  read -r when age <<< "$(newest "$ROOT")" || true
  say changes "$all uncommitted, $staged staged, $new untracked, $conflicts in conflict, newest ${when:-unknown}"
  start "$all uncommitted changes. Read them first and keep them. Continue them only if they are this task, or else work in a new worktree"
  [[ -n "${age:-}" && "$age" -lt 30 ]] &&
    start "a file changed $age minutes ago, so another session may be working here. Check before you edit"
  return 0
}

others() {
  local line path="" branch n stashes
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) path="${line#worktree }" branch=detached ;;
      "branch "*) branch="${line#branch refs/heads/}" ;;
      bare) path="" ;;
      "")
        if [[ "$path" != "$ROOT" && -d "$path" ]]; then
          n="$(command git "${QUIET[@]}" -C "$path" status --porcelain 2> /dev/null | count || true)"
          say worktree "$path on $branch, $n uncommitted"
        fi
        path=""
        ;;
    esac
  done < <(g worktree list --porcelain; printf '\n')
  if [[ -n "$TARGET" ]]; then
    g for-each-ref --sort=-committerdate --count=8 --no-merged="$TARGET" --format='%(refname:short)' refs/heads/ |
      while IFS= read -r line; do [[ "$line" == "$BRANCH" ]] || say "open branch" "$line"; done
  fi
  stashes="$(g stash list | count)"
  [[ "$stashes" -eq 0 ]] || say stash "$stashes entries, shared by every worktree"
}

handoff() {
  local f="$ROOT/.agents/SESSION.md"
  [[ -f "$f" ]] || return 0
  if [[ -n "$(find "$f" -mtime +7 2> /dev/null)" ]]; then
    say handoff ".agents/SESSION.md, over 7 days old"
    start "a handoff over 7 days old is in .agents/SESSION.md. Check it against the log before you follow its next exact step"
  else
    say handoff ".agents/SESSION.md"
    start "a handoff is in .agents/SESSION.md. Resume at its next exact step, unless the user asked for something else"
  fi
}

# nested: prints up to 10 projects under a folder that is not one itself, newest commit first, and
# fails when there are none.
nested() {
  local found
  found="$(find "$ROOT" -maxdepth 4 \( -name node_modules -o -name Library -o -name .Trash \) -prune -o -name .git -print -prune 2> /dev/null |
    while IFS= read -r line; do
      printf '%s\t%s\n' "$(command git "${QUIET[@]}" -C "${line%/.git}" log -1 --format=%cI 2> /dev/null || printf 'no commits')" "${line%/.git}"
    done | sort -r | sed -n 1,10p)"
  [[ -n "$found" ]] || return 1
  while IFS=$'\t' read -r _ line; do say "project inside" "$line"; done <<< "$found"
}

# present <area> <paths>: prints the paths that exist, and fails when none do.
present() {
  local p found=""
  for p in $2; do [[ -e "$ROOT/$p" ]] && found="$found, $p"; done
  [[ -n "$found" ]] || return 1
  say "$1" "${found#, }"
}

# add_checks <where> <names>: prints the names, 1 per line in, and keeps them for the gaps.
add_checks() {
  local names="${2//$'\n'/ }"
  [[ -n "$names" ]] || return 0
  say checks "$1 $names"
  CHECKS="$CHECKS $names"
}

checks() {
  local pm=npm f
  [[ -f "$ROOT/pnpm-lock.yaml" ]] && pm=pnpm
  [[ -f "$ROOT/yarn.lock" ]] && pm=yarn
  [[ -f "$ROOT/bun.lock" || -f "$ROOT/bun.lockb" ]] && pm=bun
  [[ -f "$ROOT/package.json" ]] &&
    add_checks "$pm run:" "$(jq -r '.scripts // {} | keys[]' "$ROOT/package.json" 2> /dev/null | grep -iE "$CHECK_NAMES" || true)"
  for f in Makefile makefile GNUmakefile justfile Justfile; do
    [[ -f "$ROOT/$f" ]] || continue
    add_checks "$f:" "$(grep -oE '^[A-Za-z0-9_-]+[^:=]*:($|[^=])' "$ROOT/$f" | sed 's/[ :].*//' | grep -iE "$CHECK_NAMES" | sort -u || true)"
    break
  done
  add_checks "scripts:" "$(cd "$ROOT" && find scripts bin -maxdepth 1 -type f 2> /dev/null | grep -iE "/${CHECK_NAMES}[^/]*$" | sort || true)"
  for f in go.mod Cargo.toml pyproject.toml Package.swift deno.json tsconfig.json; do
    [[ -f "$ROOT/$f" ]] && say manifest "$f"
  done
  return 0
}

gaps() {
  local missing="" files
  present ci "$CI_PATHS" || missing="$missing, CI"
  present hooks "$HOOK_PATHS" || [[ -n "$(command git -C "$ROOT" config core.hooksPath || true)" ]] || missing="$missing, git hooks"
  present rules "$RULE_PATHS" || missing="$missing, agent rules"
  files="$(g ls-files -co --exclude-standard)"
  grep -qiE '(^|/)(tests?|spec|__tests__)/|[._-](test|spec)\.|(^|/)test[_-]|_test\.' <<< "$files" || missing="$missing, tests"
  grep -qiE 'lint|check|vet|verify' <<< "$CHECKS" || missing="$missing, a lint or check command"
  if [[ -n "$missing" ]]; then
    say "none found" "${missing#, }"
    start "missing: ${missing#, }. Add only what this task needs, and offer the rest in 1 line (playbooks/new-repo.md)"
  fi
  local config
  config="$(em_config_path "$ROOT")" || em_die survey "cannot locate enrollment"
  if [[ -e "$config" || -L "$config" ]]; then
    em_config "$ROOT" . > /dev/null || em_die survey "invalid enrollment at $config; check the config before continuing"
    say enrolled "yes, so launches, reports, rounds and landings go through the gates"
  else
    say enrolled "no, and enrolling is the owner's decision"
  fi
}

position() {
  local ahead=0
  [[ -n "$TARGET" && -n "$BRANCH" ]] || return 0
  [[ "$SHALLOW" -eq 1 ]] || ahead="$(g rev-list --count "$TARGET..HEAD")"
  if [[ "$BRANCH" == "${TARGET#origin/}" ]]; then
    start "this is the target branch. Make a worktree and a branch before you edit"
  elif [[ "$ahead" -gt 0 ]]; then
    start "$BRANCH is $ahead ahead of $TARGET. Read that work as part of the task, and review what no one has reviewed"
  fi
}

# no_worktree <folder> <git's error>: what can still be said where git shows no working files.
no_worktree() {
  ROOT="$(cd "$1" && pwd -P)"
  if [[ "$(command git -C "$1" rev-parse --is-bare-repository 2> /dev/null || true)" == true ]]; then
    say project "$ROOT, a bare repo"
    start "this repo holds history and no files. Work in one of its worktrees, or add one"
    return 0
  elif [[ "$2" != *"(or any"* ]]; then
    say project "$ROOT, a repo git won't open: ${2%%$'\n'*}"
    start "git won't open this repo. Find out why before you touch a file, and leave a change of trust to the owner"
    return 0
  fi
  say project "$ROOT, not a git worktree"
  present rules "$RULE_PATHS" || true
  handoff
  checks
  if nested; then
    start "this folder holds other projects. Survey the one the task or the chat names, and ask which only if neither does"
  else
    start "no git here, so nothing can be undone. Copy each file before you change it, and offer git once"
  fi
}

main() {
  local folder="${1:-.}" top
  [[ $# -le 1 && -d "$folder" ]] || em_die survey "usage: survey.sh [folder], where the folder exists"
  command -v jq > /dev/null 2>&1 || em_die survey "needs jq on PATH"
  if ! top="$(LC_ALL=C command git -C "$folder" rev-parse --show-toplevel 2>&1)"; then
    no_worktree "$folder" "$top"
  else
    ROOT="$top"
    GITDIR="$(g rev-parse --absolute-git-dir)"
    say project "$ROOT"
    where
    operation
    handoff
    changes
    others
    position
    checks
    gaps
  fi
  while IFS= read -r line; do [[ -z "$line" ]] || say start "$line"; done <<< "${START:-nothing is in flight. Open the playbook for the task}"
}

main "$@"
