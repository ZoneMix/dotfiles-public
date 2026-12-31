#!/usr/bin/env bash
# test-harness-examples.sh: the examples in the harness references are what agents copy, so each must work as
# written. Every json fence parses with jq, every bash or sh fence passes shellcheck, and every docker command a
# settings example excludes from the sandbox also sits under an ask rule, as step 3 of playbooks/new-repo.md says.
# Usage: test-harness-examples.sh [FOLDER]. Prints 1 line per failure, naming the file and the fence's first line, and
# exits 1 on any. Snippets may name a variable the reader sets, so shellcheck's SC2154 is off.
set -euo pipefail
DIR="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../references/harness" && pwd)}"
T="$(mktemp -d "${TMPDIR:-/tmp}/hb-examples.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0
checked=0

bad() {
  printf '  [FAIL] %s\n' "$*"
  fails=$((fails + 1))
}

# Writes each fenced block of markdown file $1 under $T and prints "<block file><TAB><lang><TAB><first line>".
fences() {
  awk -v out="$T" -v base="$(basename "$1" .md)" '
    /^```/ && !open {
      open = 1; lang = substr($0, 4); n++; start = FNR + 1
      file = out "/" base "-" n "." (lang == "" ? "txt" : lang); printf "" > file; next
    }
    /^```/ && open { close(file); print file "\t" lang "\t" start; open = 0; next }
    open { print > file }' "$1"
}

# Fails each docker command that settings file $2 (from $1:$3) excludes from the sandbox but no ask rule matches.
check_docker_asks() {
  local where="$1:$3" entry rule matched
  while IFS= read -r entry; do
    matched=""
    while IFS= read -r rule; do
      # shellcheck disable=SC2053 # the ask rule is a glob, matched unquoted on purpose
      [[ "$entry" == $rule ]] && matched=1
    done < <(jq -r 'objects | .permissions.ask[]? | select(startswith("Bash(")) | .[5:-1]' "$2")
    [[ -n "$matched" ]] || bad "$where excludes '$entry' from the sandbox, and no ask rule covers it; add Bash($entry) to permissions.ask, since docker runs outside the sandbox"
  done < <(jq -r 'objects | .sandbox.excludedCommands[]? | select(startswith("docker"))' "$2")
}

check_file() {
  local md="$1" block lang line
  while IFS=$'\t' read -r block lang line; do
    case "$lang" in
      json)
        checked=$((checked + 1))
        if ! jq -e . "$block" > /dev/null 2>&1; then
          bad "$md:$line: this json fence does not parse; fix it so jq reads it"
        else
          check_docker_asks "$md" "$block" "$line"
        fi
        ;;
      bash | sh)
        checked=$((checked + 1))
        shellcheck -s "$lang" -e SC2154 "$block" > "$T/sc.out" 2>&1 ||
          bad "$md:$line: this $lang fence fails shellcheck: $(grep -m1 -oE 'SC[0-9]{4}[^.]*' "$T/sc.out" || head -1 "$T/sc.out")"
        ;;
    esac
  done < <(fences "$md")
}

if ! command -v jq > /dev/null || ! command -v shellcheck > /dev/null; then
  echo "test-harness-examples: needs jq and shellcheck on PATH" >&2
  exit 1
fi
while IFS= read -r md; do check_file "$md"; done < <(find "$DIR" -name '*.md' -not -path '*/evals/*' | sort)
printf 'test-harness-examples: %d fences checked, %d failed\n' "$checked" "$fails"
[[ "$checked" -gt 0 && "$fails" -eq 0 ]]
