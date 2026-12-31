# shellcheck shell=bash
# shellcheck disable=SC2016 # single-quoted strings here are awk programs and regexes, not shell
# Skill and markdown checks. Sourced by scripts/lint.sh, which defines fail, warn,
# repo_files and SKILLS.

# Prints the folder name of every skill under $SKILLS that git can see.
skill_names() {
  repo_files "^$SKILLS/[^/]+/" | cut -d/ -f4 | sort -u
}

# True when skill folder $1 holds an UPSTREAM.md, meaning it is vendored byte-for-byte from
# another repo. Its text keeps upstream's wording, so only the checks harnesses depend on apply.
is_vendored() {
  [[ -f "$SKILLS/$1/UPSTREAM.md" ]]
}

# Drops the paths on stdin that sit inside a vendored skill folder.
drop_vendored() {
  local f
  while IFS= read -r f; do
    case "$f" in "$SKILLS"/*) is_vendored "$(cut -d/ -f4 <<< "$f")" && continue ;; esac
    printf '%s\n' "$f"
  done
}

# Prints the value of frontmatter field $2 in file $1, without surrounding quotes.
frontmatter_field() {
  awk -v key="$2" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    NR > 1 && index($0, key ":") == 1 {
      v = substr($0, length(key) + 2); sub(/^[ \t]+/, "", v); gsub(/^"|"$/, "", v); print v; exit
    }' "$1"
}

check_skill_frontmatter() {
  local name file value
  while IFS= read -r name; do
    file="$SKILLS/$name/SKILL.md"
    if [[ ! -f "$file" ]]; then
      fail "$SKILLS/$name/ has no SKILL.md; every skill folder needs one, with name and description frontmatter"
      continue
    fi
    value="$(frontmatter_field "$file" name)"
    if [[ "$value" != "$name" ]]; then
      fail "$file has frontmatter name '$value'; set it to the folder name '$name', which harnesses use as the skill id"
    fi
    value="$(frontmatter_field "$file" description)"
    if is_vendored "$name"; then
      [[ -n "$value" ]] || fail "$file has no description; a vendored skill still needs one for harnesses to load it"
    elif [[ -z "$value" ]]; then
      fail "$file has no description; add one that says when to use the skill"
    elif [[ "$value" != "Use when"* ]]; then
      fail "$file description does not start with 'Use when'; harnesses load a skill from its description, so state the trigger first and the summary after"
    fi
  done < <(skill_names)
}

SIZE_BASELINE="scripts/lint/size-baseline.tsv"
SIZE_HELD=0

# The line count file $1 may keep while it is over its size limit, or empty when it has no baseline line.
size_baseline() {
  awk -F'\t' -v f="$1" '$1 == f { print $2 }' "$SIZE_BASELINE" 2>/dev/null || true
}

# Fails a file over its limit $3 unless the baseline holds it at exactly its count, which SIZE_HELD
# counts; a baseline may only shrink.
check_size_limit() {
  local f="$1" n="$2" limit="$3" fix="$4" base
  base="$(size_baseline "$f")"
  if [[ -n "$base" && "$n" -le "$limit" ]]; then
    fail "$f is within its size limit now; delete its line from $SIZE_BASELINE"
  elif [[ -n "$base" && "$n" -lt "$base" ]]; then
    fail "$f shrank to $n lines; lower its line in $SIZE_BASELINE to $n so it cannot grow back"
  elif [[ -n "$base" && "$n" -gt "$base" ]]; then
    fail "$f has $n lines, over the $base its baseline in $SIZE_BASELINE allows and the $limit-line limit; $fix"
  elif [[ -n "$base" ]]; then
    SIZE_HELD=$((SIZE_HELD + 1))
  elif [[ "$n" -gt "$limit" ]]; then
    fail "$f has $n lines; $fix"
  fi
}

# Prints the commit whose baseline this tree's may not exceed: HEAD on main or with no origin/main,
# else the merge base with origin/main.
size_baseline_base() {
  if [[ "$(git branch --show-current 2>/dev/null)" == main ]] || ! git merge-base HEAD origin/main 2>/dev/null; then
    git rev-parse HEAD 2>/dev/null || true
  fi
}

# Fails each baseline line higher than its file's line at the base, or naming a file the base had no
# line for, since a baseline may only shrink. A base with no lines passes, as the branch adds them.
check_size_baseline_rows() {
  local base rows f n was
  base="$(size_baseline_base)"
  [[ -n "$base" && -f "$SIZE_BASELINE" ]] || return 0
  rows="$(git show "$base:$SIZE_BASELINE" 2>/dev/null || true)"
  [[ -n "$rows" ]] || return 0
  while IFS=$'\t' read -r f n || [[ -n "$f" ]]; do
    was="$(awk -F'\t' -v f="$f" '$1 == f { print $2 }' <<< "$rows")"
    if [[ -z "$was" ]]; then
      fail "$SIZE_BASELINE adds a line for $f, which it had none for at ${base:0:7}; a baseline may only shrink, so bring $f within its size limit instead"
    elif [[ "$n" -gt "$was" ]]; then
      fail "$SIZE_BASELINE raises $f to $n lines from the $was it held at ${base:0:7}; a baseline may only shrink, so cut $f back to $was lines or fewer instead"
    fi
  done < "$SIZE_BASELINE"
}

# Every house skill carries the three sections agents read to decide whether and how to use it.
# Headings match case-insensitively, so "When to use it" and "When NOT to Use" both count.
check_skill_sections() {
  local name file label pattern
  while IFS= read -r name; do
    file="$SKILLS/$name/SKILL.md"
    if [[ ! -f "$file" ]] || is_vendored "$name"; then continue; fi
    for label in 'When to use' 'When not to use' 'Gotchas'; do
      pattern="^## $label"
      if ! grep -qiE "$pattern" "$file"; then
        fail "$file has no '## $label' section; every skill carries When to use, When not to use and Gotchas, so agents can tell when to load it and what goes wrong"
      fi
    done
  done < <(skill_names)
}

EVAL_RE='^(none|planned|(kept|pruned) [0-9]{4}-[0-9]{2}-[0-9]{2})$'

# Prints the value of key $2 nested under the frontmatter's metadata: map in file $1.
metadata_field() {
  awk -v key="$2" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    NR > 1 && /^metadata:[ \t]*$/ { meta = 1; next }
    meta && /^[^ \t]/ { meta = 0 }
    meta && $0 ~ "^[ \t]+" key ":" {
      v = $0; sub("^[ \t]+" key ":[ \t]*", "", v); gsub(/^"|"$/, "", v); print v; exit
    }' "$1"
}

# Every house skill declares its rung 7 eval state as metadata.eval in its frontmatter, since the
# Agent Skills spec keeps custom data under metadata:. Skills with no verdict yet are on
# probation, which one warning lists.
check_skill_eval() {
  local name file value dir probation=""
  while IFS= read -r name; do
    file="$SKILLS/$name/SKILL.md"
    if [[ ! -f "$file" ]] || is_vendored "$name"; then continue; fi
    dir="$SKILLS/$name/evals"
    if [[ -n "$(frontmatter_field "$file" eval)" ]]; then
      fail "$file has a top-level eval: key; move it under metadata: as '  eval: <state>', since harnesses that follow the Agent Skills spec may reject unknown top-level keys"
      continue
    fi
    value="$(metadata_field "$file" eval)"
    if [[ ! "$value" =~ $EVAL_RE ]]; then
      fail "$file has metadata.eval '${value:-missing}' in its frontmatter; add 'metadata:' with '  eval: none', '  eval: planned', '  eval: kept YYYY-MM-DD' or '  eval: pruned YYYY-MM-DD' under it (see eng-mode/references/evals.md)"
      continue
    fi
    case "$value" in
      planned) [[ -f "$dir/plan.md" ]] || fail "$file says eval: planned but $dir/plan.md is missing; commit the plan with its prune rule, or set eval: none" ;;
      kept* | pruned*) [[ -f "$dir/verdict.md" ]] || fail "$file says eval: $value but $dir/verdict.md is missing; record the verdict from scripts/eval/verdict.sh, or set the state the evidence supports" ;;
    esac
    case "$value" in none | planned) probation="$probation $name" ;; esac
  done < <(skill_names)
  if [[ -n "$probation" ]]; then
    warn "$(wc -w <<< "$probation" | tr -d ' ') skill(s) on probation with no eval verdict:$probation"
  fi
}

check_skill_sizes() {
  local f n
  check_size_baseline_rows
  while IFS= read -r f; do
    n="$(wc -l < "$f" | tr -d ' ')"
    check_size_limit "$f" "$n" 149 "keep SKILL.md under 150 and move detail into references/<topic>.md"
  done < <(repo_files "^$SKILLS/[^/]+/SKILL\.md$" | drop_vendored)
  while IFS= read -r f; do
    n="$(wc -l < "$f" | tr -d ' ')"
    if [[ "$n" -gt 200 || -n "$(size_baseline "$f")" ]]; then
      check_size_limit "$f" "$n" 200 "split it by topic into references of 80 to 200 lines, each linked once"
    elif [[ "$n" -lt 80 ]]; then
      warn "$f has $n lines; under 80, consider merging it into a sibling reference"
    fi
  done < <(repo_files "^$SKILLS/[^/]+/references/.*\.md$")
  while IFS= read -r f; do
    n="$(wc -l < "$f" | tr -d ' ')"
    check_size_limit "$f" "$n" 400 "split it by job into files of at most 400 lines, and promote shell past about 200 lines to a typed language (eng-mode references/toolchains.md)"
  done < <(repo_files "^$SKILLS/[^/]+/scripts/.*\.(sh|py|js|mjs|ts)$" | drop_vendored)
  if [[ "$SIZE_HELD" -gt 0 ]]; then
    warn "$SIZE_HELD file(s) over their size limit, each held at its count by $SIZE_BASELINE, which may only shrink; split them by job or topic to retire their lines"
  fi
}

# Prints "file<TAB>line<TAB>target" for each markdown link in the files on stdin,
# skipping fenced code and inline code spans.
md_links() {
  tr '\n' '\0' | xargs -0 awk '
    FNR == 1 { fence = 0 }
    /^[[:space:]]*(```|~~~)/ { fence = !fence; next }
    fence { next }
    {
      line = $0
      gsub(/`[^`]*`/, "", line)
      while (match(line, /\]\([^)]+\)/)) {
        print FILENAME "\t" FNR "\t" substr(line, RSTART + 2, RLENGTH - 3)
        line = substr(line, RSTART + RLENGTH)
      }
    }'
}

check_md_links() {
  local f n target path
  while IFS=$'\t' read -r f n target; do
    case "$target" in http://* | https://* | mailto:* | '#'* | '<'*) continue ;; esac
    path="${target%%#*}"
    path="${path%% *}"
    path="$(dirname "$f")/$path"
    if [[ ! -e "$path" ]]; then
      fail "$f:$n links to $target, which does not exist; fix the path relative to $(dirname "$f")/ or drop the link"
    fi
  done < <(repo_files '\.md$' | md_links)
}

# Awk function that collapses ./ and ../ segments and empty parts in a slash path.
AWK_NORM='
  function norm(path,   n, i, k, parts, out, res) {
    n = split(path, parts, "/"); k = 0
    for (i = 1; i <= n; i++) {
      if (parts[i] == "" || parts[i] == ".") continue
      if (parts[i] == "..") { if (k > 0) k--; continue }
      out[++k] = parts[i]
    }
    res = out[1]
    for (i = 2; i <= k; i++) res = res "/" out[i]
    return res
  }
  function dir_of(file) { if (file !~ /\//) return "."; sub(/\/[^\/]*$/, "", file); return file }'

# True when a markdown file in skill $1 other than $2 names $2 in a code span such as
# `references/x.md`, read relative to the naming file or to the skill folder.
mentioned_by_path() {
  repo_files "^$1/.*\.md$" | grep -vxF "$2" | tr '\n' '\0' | xargs -0 awk -v s="$1" -v r="$2" "$AWK_NORM"'
    {
      line = $0
      while (match(line, /`[^`]*\.md`/)) {
        t = substr(line, RSTART + 1, RLENGTH - 2); line = substr(line, RSTART + RLENGTH); sub(/.*[[:space:]]/, "", t)
        if (norm(dir_of(FILENAME) "/" t) == r || norm(s "/" t) == r) found = 1
      }
    }
    END { exit !found }' 2>/dev/null
}

check_reference_orphans() {
  local links ref skill
  links="$(repo_files "^$SKILLS/.*\.md$" | md_links)"
  while IFS= read -r ref; do
    skill="$(printf '%s' "$ref" | cut -d/ -f1-4)"
    # A link counts when its target, resolved from the linking file's folder, is this file.
    if printf '%s\n' "$links" | awk -F'\t' -v s="$skill/" -v r="$ref" "$AWK_NORM"'
      index($1, s) == 1 && $1 != r {
        t = $3; sub(/#.*/, "", t); sub(/ .*/, "", t)
        if (norm(dir_of($1) "/" t) == r) found = 1
      }
      END { exit !found }'; then
      continue
    fi
    if ! mentioned_by_path "$skill" "$ref"; then
      fail "$ref is not linked or named from any other file in $skill/; link it from SKILL.md or its folder's index.md, or delete it"
    fi
  done < <(repo_files "^$SKILLS/[^/]+/references/.*\.md$")
}

check_skill_tokens() {
  local f n token
  while IFS=: read -r f n token; do
    if [[ ! -f "$SKILLS/${token#zonemix-skills:}/SKILL.md" ]]; then
      fail "$f:$n names $token, but $SKILLS/${token#zonemix-skills:}/ is not a skill; use an existing folder name"
    fi
  done < <(repo_files '\.md$' | tr '\n' '\0' | xargs -0 grep -HnoE 'zonemix-skills:[a-z0-9][a-z0-9-]*' 2>/dev/null || true)
}

# Prints "file<TAB>line<TAB>kind<TAB>token" for the markdown files on stdin. Kind script is every
# scripts/<path>.mjs or .js token anywhere, fences included, that is not part of a URL. Kind eng-script
# is every scripts/<path> file token under $E/, eng-mode's folder. Kind rules is every comma-separated
# part of a --rules argument in a fence, which only a marker like the one that opened it closes. Kind
# span is every part of a code span on every line, inside a fence or not, split on white space,
# commas, =, quotes, round brackets and colons, that has a dot and does not end in a file extension.
# Known limits: an id in a fence outside a --rules argument or a code span, a family written with
# capitals such as Colour.fake, a script named without its scripts/ folder, and a code span split
# over 2 lines are not judged. A part 2 ids share after their first dot is named by the first id only.
# A word that holds :// hides a script in the same word. An eng-mode script is known only by $E/ or
# ${E}/ before it. A line inside a fence that holds backticks is still read for code spans, so the
# fenced way out needs a line with no backtick. An id behind a square bracket, a brace, an angle
# bracket, ;, /, ! or | in a code span is not judged.
gate_name_tokens() {
  tr '\n' '\0' | xargs -0 awk '
    FNR == 1 { fence = "" }
    {
      k = split($0, words, /[[:space:]`"\047()<>]+/)
      for (w = 1; w <= k; w++) {
        if (index(words[w], "://") || !match(words[w], /scripts\/[A-Za-z0-9_.\/-]+/)) continue
        t = substr(words[w], RSTART, RLENGTH); sub(/\.+$/, "", t)
        if (substr(words[w], 1, RSTART - 1) ~ /\$\{?E\}?\/$/) { if (t ~ /\.[a-z]+$/) print FILENAME "\t" FNR "\teng-script\t" t }
        else if (t ~ /\.m?js$/) print FILENAME "\t" FNR "\tscript\t" t
      }
      if (match($0, /^[[:space:]]*(```+|~~~+)/)) {
        run = substr($0, RSTART, RLENGTH); sub(/^[[:space:]]*/, "", run)
        if (fence == "") { fence = run; next }
        if (substr(run, 1, 1) == substr(fence, 1, 1) && length(run) >= length(fence) && substr($0, RSTART + RLENGTH) ~ /^[[:space:]]*$/) { fence = ""; next }
      }
      line = $0
      while (fence != "" && match(line, /--rules[=[:space:]]+[^[:space:]]+/)) {
        arg = substr(line, RSTART, RLENGTH); line = substr(line, RSTART + RLENGTH); sub(/^--rules[=[:space:]]+/, "", arg)
        k = split(arg, parts, /[],"\047]+/)
        for (i = 1; i <= k; i++) if (parts[i] != "") print FILENAME "\t" FNR "\trules\t" parts[i]
      }
      line = $0
      while (match(line, /`[^`]+`/)) {
        k = split(substr(line, RSTART + 1, RLENGTH - 2), parts, /[[:space:],="\047():]+/); line = substr(line, RSTART + RLENGTH)
        for (i = 1; i <= k; i++)
          if (parts[i] ~ /^[a-z0-9]+\.[A-Za-z0-9_.-]+$/ && parts[i] !~ /\.(md|mjs|js|json|jsonl|css|ts|tsx|svelte|html|sh)$/)
            print FILENAME "\t" FNR "\tspan\t" parts[i]
      }
    }'
}

# frontend-craft's text, its audit method first, runs its gates and cites its registry rows, so every
# script and rule id it names must exist, or a rename leaves the audit commands and Contract rows stale.
check_frontend_gate_names() {
  local fc="$SKILLS/frontend-craft" em="$SKILLS/eng-mode" text ids families f n kind token what way real
  text="^$fc/(SKILL|references/[^/]+)\.md$"
  if ! repo_files "$text" | grep -qxF "$fc/references/audit.md"; then
    fail "$fc/references/audit.md is missing, so the audit commands and Contract rows cannot be checked; restore it, or point this check at the file that holds the audit method now"
    return
  fi
  if ! command -v jq > /dev/null; then
    fail "jq is missing, so the rule ids in $fc/ cannot be checked against $fc/rules.jsonl; install jq, which the Brewfile lists"
    return
  fi
  if ! ids="$(jq -r 'select(.id) | .id' "$fc/rules.jsonl")"; then
    fail "jq could not read $fc/rules.jsonl, so the rule ids in $fc/ cannot be checked; fix the line jq names above"
    return
  fi
  families="$(cut -d. -f1 <<< "$ids" | sort -u)"
  while IFS=$'\t' read -r f n kind token; do
    if [[ "$kind" == script ]]; then
      repo_files "^$fc/scripts/" | grep -qxF "$fc/$token" ||
        fail "$f:$n names $token, not a frontend-craft script; name a file under $fc/scripts/, or follow its rename, or if it is the audited project's own, write it without its scripts/ folder"
      continue
    elif [[ "$kind" == eng-script ]]; then
      repo_files "^$em/scripts/" | grep -qxF "$em/$token" ||
        fail "$f:$n names \$E/$token, not an eng-mode script; name a file under $em/scripts/, or follow its rename"
      continue
    fi
    what=" after --rules" way=""
    if [[ "$kind" == span ]]; then
      what=", a part of a code span that starts with the rule family ${token%%.*} and a dot, so it is read as a rule id"
      way=", or if it is not a rule id, put it in a fenced block or write it another way"
    fi
    if grep -qxF -- "$token" <<< "$ids"; then
      continue
    elif grep -qxF -- "${token%%.*}" <<< "$families"; then
      fail "$f:$n names $token$what, but rules.jsonl has no such id; use an id from $fc/rules.jsonl, or follow its rename$way"
    elif [[ "$token" == *.* ]] && real="$(awk -v r="${token#*.}" 'index($0, ".") && substr($0, index($0, ".") + 1) == r { print; exit }' <<< "$ids")" && [[ -n "$real" ]]; then
      fail "$f:$n names $token, which is read as the rule id $real with its family misspelt; write $real$way"
    fi
  done < <(repo_files "$text" | gate_name_tokens)
}

check_prose_punctuation() {
  local loc
  while IFS= read -r loc; do
    fail "$loc uses an em dash, en dash or middot in prose; use a comma, 2 sentences or 'to' for a range, and a colon only before a list"
  done < <(repo_files '^plugins/.*\.md$' | drop_vendored | tr '\n' '\0' | LC_ALL=C xargs -0 awk '
    BEGIN { em = "\342\200\224"; en = "\342\200\223"; mid = "\302\267" }
    FNR == 1 { fence = 0 }
    /^[[:space:]]*(```|~~~)/ { fence = !fence; next }
    fence || /^(        |\t)/ { next }
    {
      line = $0
      gsub(/`[^`]*`/, "", line)
      if (index(line, em) || index(line, en) || index(line, mid)) print FILENAME ":" FNR
    }')
}

CLIP_SH='^[^#]*((^|[;&|({`'\''"]|\$\(|(then|do|else|exec|command|xargs)[[:space:]])[[:space:]]*(/usr/bin/)?pb(copy|paste)([[:space:]]|$|[;&|)`'\''"])|clipboard[[:space:]]+(read|write|copy|paste)([[:space:]]|$))'
CLIP_PY='^[[:space:]]*[^#[:space:]].*((\w\([[:space:]]*\[?|=[[:space:]]*\[)[[:space:]]*["'\''](/usr/bin/)?pb(copy|paste)["'\'']|["'\''][^"'\'']*([|;&]|\$\()[[:space:]]*pb(copy|paste)\b|\b(system|popen|Popen|run|call|check_call|check_output|getoutput)\([[:space:]]*["'\''](/usr/bin/)?pb(copy|paste)\b|["'\'']clipboard["'\''][[:space:]]*,[[:space:]]*["'\''](read|write|copy|paste)["'\''])'

# Prints file:line for each skill script line that runs pbcopy or pbpaste, or hands `clipboard
# read|write|copy|paste` to ardia browse or a wrapper.
clipboard_calls() {
  local f
  while IFS= read -r f; do
    case "$f" in
      *.md | *.json | *.txt | *.tsv | *.csv) continue ;;
      *.py) grep -HnE "$CLIP_PY" "$f" ;;
      *) if [[ "$f" == *.sh ]] || head -1 "$f" | grep -qE '^#!.*(ba|z)?sh'; then grep -HnE "$CLIP_SH" "$f"; fi ;;
    esac
  done < <(repo_files "^$SKILLS/") | cut -d: -f1-2 || true
}

check_no_clipboard() {
  local loc
  while IFS= read -r loc; do
    fail "$loc reads or writes the system clipboard the owner pastes from, which replaces their pastes with old text; type with ardia browse keyboard inserttext and read back with eval or get text"
  done < <(clipboard_calls)
}
