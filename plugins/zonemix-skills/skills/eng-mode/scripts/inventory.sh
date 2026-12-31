#!/usr/bin/env bash
# inventory.sh: list agent-facing text in a git repo, with size, so the audit starts from data.
# Usage: inventory.sh [--summary] <repo-dir>, with --summary before or after the repo
#   default    one row per file: kind, lines, bytes, path (tab-separated), largest first
#   --summary  one row per repo: repo, agent files, agent lines, agent bytes, code files, test files
# Exits 2 on an unknown option, a second repo or no repo.
# Bash 3.2 compatible. Read-only. Only tracked files count (git ls-files).
set -euo pipefail

usage="usage: inventory.sh [--summary] <repo-dir>"
summary=0
dir=""
for arg in "$@"; do
  case "$arg" in
    --summary) summary=1 ;;
    -*) echo "unknown option '$arg'; $usage" >&2; exit 2 ;;
    *)
      if [ -n "$dir" ]; then echo "1 repo per run, got '$dir' and '$arg'; $usage" >&2; exit 2; fi
      dir="$arg"
      ;;
  esac
done
[ -n "$dir" ] || { echo "$usage" >&2; exit 2; }
git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || { echo "not a git repo: $dir" >&2; exit 2; }

kind_of() {
  case "$1" in
    AGENTS.md|*/AGENTS.md|CLAUDE.md|*/CLAUDE.md|GEMINI.md|*/GEMINI.md) echo root; return ;;
    .cursorrules|*/.cursorrules|.cursor/rules/*|*/.cursor/rules/*|*.mdc) echo rule; return ;;
    .github/copilot-instructions.md|.github/instructions/*|rules/*.md|*/rules/*.md) echo rule; return ;;
    *SKILL.md|skills/*.md|*/skills/*.md|.claude/*.md|*/.claude/*.md|.agents/*.md|*/.agents/*.md) echo skill; return ;;
    docs/agents/*.md|*/docs/agents/*.md|docs/adr/*.md|*/docs/adr/*.md) echo spec; return ;;
  esac
  shopt -s nocasematch
  case "$1" in
    *architecture*.md|*spec*.md|*design*.md|*conventions*.md|*contributing*.md) echo spec ;;
    *) echo "" ;;
  esac
  shopt -u nocasematch
}

is_test() {
  case "$1" in
    test/*|tests/*|*/test/*|*/tests/*|*__tests__*|*_test.*|*.test.*|*.spec.*|test_*|*/test_*|*-test.sh|*/test-*.sh) return 0 ;;
  esac
  return 1
}

is_code() {
  case "$1" in
    *.py|*.ts|*.tsx|*.js|*.jsx|*.mjs|*.go|*.rs|*.sh|*.bash|*.php|*.rb|*.swift|*.java|*.kt|*.c|*.h|*.cpp|*.lua|*.sql|*.tf|*.nix) return 0 ;;
  esac
  return 1
}

rows=""; files=0; lines=0; bytes=0; code=0; tests=0
while IFS= read -r f; do
  [ -f "$dir/$f" ] || continue
  if is_code "$f"; then
    code=$((code + 1))
    if is_test "$f"; then tests=$((tests + 1)); fi
  fi
  k="$(kind_of "$f")"
  [ -n "$k" ] || continue
  l=$(wc -l < "$dir/$f" | tr -d ' ')
  b=$(wc -c < "$dir/$f" | tr -d ' ')
  files=$((files + 1)); lines=$((lines + l)); bytes=$((bytes + b))
  rows="${rows}${k}	${l}	${b}	${f}
"
done < <(git -C "$dir" ls-files)

if [ "$summary" -eq 1 ]; then
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$dir" "$files" "$lines" "$bytes" "$code" "$tests"
else
  printf 'kind\tlines\tbytes\tpath\n'
  printf '%s' "$rows" | sort -t '	' -k3,3nr
  printf 'total\t%s\t%s\t%s files (code files %s, test files %s)\n' "$lines" "$bytes" "$files" "$code" "$tests"
fi
