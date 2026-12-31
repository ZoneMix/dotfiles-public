# shellcheck shell=bash
# shellcheck disable=SC2016 # single-quoted strings here are awk programs and regexes, not shell
# Shell script checks. Sourced by scripts/lint.sh, which defines fail, warn and repo_files.

# Bash scripts: every .sh file except the zsh config under zsh/, and the extensionless
# ~/.local/bin scripts in system/local-bin whose shebang names bash (the gh shim).
bash_files() {
  repo_files '\.sh$' | grep -v '^zsh/' || true
  local f
  while IFS= read -r f; do
    if [[ -n "$f" ]] && head -n 1 "$f" | grep -q bash; then printf '%s\n' "$f"; fi
  done < <(repo_files '^system/local-bin/[^./]+$')
}

# Bash 4 features that macOS /bin/bash 3.2 lacks and its bash -n does not catch: -A, -n or -g
# on declare, local or typeset; m[a]pfile, r[e]adarray and c[o]proc; w[a]it -n; [|]&; case
# modification on a name or an element; negative subscripts; and @Q-style operators. The
# bracketed letters keep this file from matching its own patterns.
BASH4_RE='(declare|local|typeset)[[:space:]]+-[A-Za-z]*[An]|(declare|typeset)[[:space:]]+-[A-Za-z]*g'
BASH4_RE="$BASH4_RE"'|(^|[^A-Za-z_])(m[a]pfile|r[e]adarray|c[o]proc)([^A-Za-z_]|$)|w[a]it[[:space:]]+-n|[|]&'
BASH4_RE="$BASH4_RE"'|\$\{[A-Za-z_][A-Za-z0-9_]*(,|\^)|\$\{[^}]*\](,|\^)|\[-[0-9]+\]\}|\$\{[^}]*@[QEPAa]\}'

zsh_files() {
  repo_files '(\.zsh$|^zsh/.*\.sh$|^shell/\.zsh(rc|env)$)'
}

check_shell_syntax() {
  local f out bash32="/bin/bash"
  if [[ ! -x "$bash32" ]]; then bash32="bash"; fi
  while IFS= read -r f; do
    if ! out="$("$bash32" -n "$f" 2>&1)"; then
      fail "$f does not parse under $bash32 (macOS ships bash 3.2): $out"
    fi
  done < <(bash_files)
  while IFS= read -r f; do
    fail "$f uses a bash 4 feature (an associative, nameref or global declare, local or typeset, m[a]pfile, r[e]adarray, c[o]proc, case modification, a negative subscript, an @Q-style operator, w[a]it with -n, or [|]&); macOS bash 3.2 cannot run it, so use an indexed array, a while-read loop, tr or 2>&1 |"
  done < <(bash_files | tr '\n' '\0' | xargs -0 grep -nE "$BASH4_RE" 2>/dev/null | cut -d: -f1-2 || true)
  # A post-increment arithmetic command returns status 1 when the old value is 0, which stops a set -e script. A trailing || guard is fine.
  while IFS= read -r f; do
    fail "$f uses a post-increment or post-decrement arithmetic command, which exits a set -e script when the old value is 0; write name=\$((name + 1))"
  done < <(bash_files | tr '\n' '\0' | xargs -0 grep -nE '\(\([[:space:]]*[A-Za-z_][A-Za-z0-9_]*(\+\+|--)[[:space:]]*\)\)' 2>/dev/null | grep -vE '\)\)[[:space:]]*\|\|' | cut -d: -f1-2 || true)
  if command -v zsh >/dev/null 2>&1; then
    while IFS= read -r f; do
      if ! out="$(zsh -n "$f" 2>&1)"; then fail "$f does not parse under zsh -n: $out"; fi
    done < <(zsh_files)
  else
    warn "zsh is not installed, so zsh files were not parsed"
  fi
  if command -v shellcheck >/dev/null 2>&1; then
    if ! out="$(bash_files | tr '\n' '\0' | xargs -0 shellcheck -x 2>&1)"; then
      printf '%s\n' "$out" | sed 's/^/    /'
      fail "shellcheck -x reported the problems above; fix them, or add '# shellcheck disable=SCnnnn # reason' when the code is intended"
    fi
  else
    warn "shellcheck is not installed, so scripts were not linted; brew install shellcheck"
  fi
}

# Bash files that skip 'set -euo pipefail' on purpose. The install phases are sourced by
# install.sh, which sets the options, and by a shell rerunning one phase, where set -e would
# outlive the script and close that shell on its next failing command.
STRICT_EXEMPT_PHASES="scripts/bootstrap.sh scripts/brew.sh scripts/post-install.sh scripts/link.sh scripts/verify.sh scripts/configure-claude-plugins.sh"
# lab_cleanup.sh is best-effort: it keeps removing containers after one docker call fails.
# eng-mode-lib.sh, the decisions.sh it sources and safe_git.sh are sourced by scripts that set their own options, so they must not change them.
STRICT_EXEMPT_OTHER="plugins/zonemix-skills/skills/local-emulation-validation/scripts/lab_cleanup.sh"
STRICT_EXEMPT_OTHER="$STRICT_EXEMPT_OTHER plugins/zonemix-skills/skills/eng-mode/scripts/lib/eng-mode-lib.sh"
STRICT_EXEMPT_OTHER="$STRICT_EXEMPT_OTHER plugins/zonemix-skills/skills/eng-mode/scripts/lib/decisions.sh"
STRICT_EXEMPT_OTHER="$STRICT_EXEMPT_OTHER system/local-bin/safe_git.sh"

# Every bash file starts with #!/usr/bin/env bash and sets -euo pipefail, except the files
# above and the scripts/lint/ fragments, which lint.sh sources after setting the options.
check_script_headers() {
  local f exempt="$STRICT_EXEMPT_PHASES $STRICT_EXEMPT_OTHER"
  for f in $exempt; do
    if ! in_list "$f" "$(printf '%s\n' "$FILES" | tr '\n' ' ')"; then
      fail "$f is listed as exempt from set -euo pipefail in scripts/lint/shell.sh but does not exist; drop it from the list"
    fi
  done
  while IFS= read -r f; do
    case "$f" in
      scripts/lint/*.sh)
        if [[ "$(head -n 1 "$f")" != '# shellcheck shell=bash' ]]; then
          fail "$f: line 1 must be '# shellcheck shell=bash'; lint fragments are sourced by scripts/lint.sh, not run"
        fi
        continue
        ;;
    esac
    if [[ "$(head -n 1 "$f")" != '#!/usr/bin/env bash' ]]; then
      fail "$f: line 1 must be #!/usr/bin/env bash so it runs whichever bash is on PATH"
    fi
    if in_list "$f" "$exempt"; then continue; fi
    if ! grep -qE '^set -euo pipefail' "$f"; then
      fail "$f has no 'set -euo pipefail' line; add it after the shebang so errors, unset variables and failed pipes stop the script, or list it with a reason in scripts/lint/shell.sh"
    fi
  done < <(bash_files)
}

# A here-document operator: << or <<-, an optional backslash or quote, then a delimiter word
# that ends the line or is followed by a redirect or pipe. Requiring that end keeps arithmetic
# shifts such as a<<b inside $(( )) from matching.
HEREDOC_RE='<<-?[[:space:]]*[\\"'"'"']?[A-Za-z_][A-Za-z0-9_]*[\\"'"'"']?[[:space:]]*($|[>&|])'

# Prints file:line for here-documents inside the shell fences (bash, sh, zsh, shell, console or
# untagged) of the markdown files on stdin.
md_fence_heredocs() {
  tr '\n' '\0' | HEREDOC_RE="$HEREDOC_RE" xargs -0 awk '
    FNR == 1 { fence = 0; lang = "" }
    /^[[:space:]]*(```|~~~)/ {
      if (!fence) { fence = 1; lang = $0; sub(/^[[:space:]]*(```|~~~)/, "", lang) } else { fence = 0 }
      next
    }
    fence && lang ~ /^((bash|sh|zsh|shell|console)([^A-Za-z]|$)|[[:space:]]*$)/ && $0 ~ ENVIRON["HEREDOC_RE"] && !/<<</ && !/git commit.*\$\(cat <</ {
      print FILENAME ":" FNR
    }'
}

# The opsec-heredoc rules file shows the form it forbids, so its fences are not read.
check_heredocs() {
  local loc
  while IFS= read -r loc; do
    fail "$loc uses a here-document, which lands whole scripts in shell history; write the file with the editor tool or printf, and use git commit -F <file> for messages"
  done < <(
    { bash_files; zsh_files; } | tr '\n' '\0' |
      xargs -0 grep -nE "$HEREDOC_RE" 2>/dev/null | grep -v '<<<' | cut -d: -f1-2 || true
    repo_files '\.md$' | grep -vxF claude/.claude/rules/common/opsec-heredoc.md | md_fence_heredocs || true
  )
}

# Prints file:line for each env call that takes arguments but not "${reply[@]}" first, or takes a NAME=value
# after it. It splits shell words, keeping quotes, continuation lines and comments apart, so a quoted or
# flagged assignment can't hide.
env_calls_off_spec() {
  LC_ALL=C awk '
    function endword() {
      if (wd == "" && !wq) return
      if (pend == -1) { if (wd ~ /=/) print FILENAME ":" envline; pend = 0 }
      else if (pend) { if (wd == "\"${reply[@]}\"") pend = -1; else { print FILENAME ":" pend; pend = 0 } }
      else if (!wq && wd ~ /^\\?((\/usr)?\/bin\/)?env$/) { pend = FNR; envline = FNR }
      wd = ""; wq = 0
    }
    function sep() { endword(); pend = 0 }
    FNR == 1 { st = ""; wd = ""; wq = 0; pend = 0 }
    {
      s = $0; n = length(s); cont = 0
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (st == "s") { wd = wd c; if (c == "\047") st = ""; continue }
        if (st == "d") {
          wd = wd c
          if (c == "\\") { i++; wd = wd substr(s, i, 1) } else if (c == "\"") st = ""
          continue
        }
        if (c == "\\") { if (i == n) { cont = 1; break }; wd = wd c substr(s, i + 1, 1); i++; continue }
        if (c == "\047") { st = "s"; wq = 1; wd = wd c; continue }
        if (c == "\"") { st = "d"; wq = 1; wd = wd c; continue }
        if (c == "#" && wd == "") break
        if (c ~ /[[:space:]]/) { endword(); continue }
        if (c ~ /[;&|()`<>]/) { sep(); continue }
        wd = wd c
      }
      if (st != "") { wd = wd "\n"; next }
      if (cont) { endword(); next }
      sep()
    }' "$@"
}

check_env_argv() {
  local loc f
  while IFS= read -r loc; do
    fail "$loc runs env with arguments other than \"\${reply[@]}\" first. A NAME=value there shows its value to every process on the Mac through ps; put it in an env spec array and launch with _launch_with, which exports values and leaves only -u names on the command line"
  done < <(zsh_files | grep -v "^system/tests/" | while IFS= read -r f; do env_calls_off_spec "$f"; done)
}
