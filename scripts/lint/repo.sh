# shellcheck shell=bash
# shellcheck disable=SC2016 # single-quoted strings here are awk programs and regexes, not shell
# Repo layout, config and secret checks. Sourced by scripts/lint.sh, which defines
# fail, warn, repo_files and in_list.

# Top-level folders that hold repo tooling or docs rather than files for $HOME.
NON_PACKAGES="docs plugins scripts system templates"

check_claude_shims() {
  local f
  while IFS= read -r f; do
    if ! cmp -s "$f" <(printf '@AGENTS.md\n'); then
      fail "$f must be exactly the line @AGENTS.md; put the instructions in the AGENTS.md beside it"
    fi
  done < <(repo_files '(^|/)CLAUDE\.md$')
}

# True when scripts/verify.sh has a check_symlink for some file of package $1.
verify_covers_package() {
  local pkg="$1" checks file p
  checks="$(sed -nE 's|^[[:space:]]*check_symlink "\$HOME/([^"]+)".*|\1|p' scripts/verify.sh)"
  while IFS= read -r file; do
    file="${file#"$pkg"/}"
    while IFS= read -r p; do
      case "$file" in "$p"*) return 0 ;; esac
    done < <(printf '%s\n' "$checks")
  done < <(repo_files "^$pkg/")
  return 1
}

check_stow_packages() {
  local packages dir
  packages="$(sed -nE 's/^PACKAGES=\((.*)\)$/\1/p' scripts/link.sh)"
  if [[ -z "$packages" ]]; then
    fail "scripts/link.sh has no one-line PACKAGES=(...) array; keep the package list on one line so this check can read it"
    return 0
  fi
  while IFS= read -r dir; do
    if in_list "$dir" "$packages"; then
      if ! verify_covers_package "$dir"; then
        fail "package $dir has no check_symlink in scripts/verify.sh; add one for a file it stows"
      fi
    elif ! in_list "$dir" "$NON_PACKAGES"; then
      fail "top-level $dir/ is unclassified; add it to PACKAGES in scripts/link.sh with a check_symlink in scripts/verify.sh, or to NON_PACKAGES in scripts/lint/repo.sh if it is not for \$HOME"
    fi
  done < <(printf '%s\n' "$FILES" | grep / | cut -d/ -f1 | grep -v '^\.' | sort -u)
}

# One sample path per pattern the owner requires .gitignore to keep: *.local, .env, .npmrc,
# *.bak* and the ssh keys. gitleaks cannot catch these, since none of them is a token.
MUST_IGNORE="x.local .env .npmrc a.bak a.bak.1 ssh/.ssh/id_x ssh/.ssh/x.pem"

check_ignored_paths() {
  local p
  for p in $MUST_IGNORE; do
    if ! git check-ignore -q --no-index "$p"; then
      fail "$p is not gitignored; restore its pattern in .gitignore, since these paths hold secrets or ssh keys"
    fi
  done
}

check_gitconfig_template() {
  local f="$1" n=0 line section="" key value
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    case "$line" in '' | '#'*) continue ;; '['*']') section="$line"; continue ;; esac
    key="$(printf '%s' "${line%%=*}" | tr -d '[:space:]')"
    value="$(printf '%s' "${line#*=}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    if [[ "$line" != *=* ]]; then
      fail "$f:$n is not a 'key = value' line; git templates hold sections, settings and comments"
    elif [[ "$section" == "[user]" && "$value" != "CHANGEME" ]]; then
      fail "$f:$n sets user.$key; identity values in a git template are CHANGEME, and the real ones go in the copied file under ~/.config/git"
    fi
  done < "$f"
}

check_templates() {
  local f n line value
  while IFS= read -r f; do
    # No install creates the push approvals file; it is seeded from the warn log.
    [[ "$f" == templates/push-approvals.local.example ]] && continue
    if ! grep -qF "\"${f#templates/}|" scripts/post-install.sh; then
      fail "$f is never copied; add a \"${f#templates/}|<path under HOME>\" line to TEMPLATE_TARGETS in scripts/post-install.sh"
    fi
    case "$f" in
      *.gitconfig.template) check_gitconfig_template "$f"; continue ;;
    esac
    n=0
    while IFS= read -r line || [[ -n "$line" ]]; do
      n=$((n + 1))
      case "$line" in '' | '#'* | 'alias '*) continue ;; esac
      if [[ "$line" != *=* ]]; then
        fail "$f:$n is not a KEY=VALUE line; templates hold only KEY=CHANGEME placeholders, comments and aliases"
        continue
      fi
      value="${line#*=}"
      value="${value#\"}"
      value="${value%\"}"
      if [[ "$value" != "CHANGEME" ]]; then
        fail "$f:$n sets a real value; templates use CHANGEME, and real values go in the copied file"
      fi
    done < "$f"
  done < <(repo_files '^templates/')
}

check_rex_path_last() {
  local rc="shell/.zshrc" start n
  start="$(grep -nE '^if .*REX_BIN_DIR' "$rc" | head -n 1 | cut -d: -f1 || true)"
  if [[ -z "$start" ]]; then
    fail "$rc has no 'if [[ -n \"\${REX_BIN_DIR:-}\" ]]' block; keep the Rex PATH prepend as the last PATH change"
    return 0
  fi
  # Any statement after the block can change PATH, directly or through eval or source, so only
  # blank and comment lines may follow its closing fi.
  while IFS= read -r n; do
    fail "$rc:$n runs after the REX_BIN_DIR block (line $start); move it above, so the block stays the last statement and Rex's own CLI stays first on PATH inside Rex"
  done < <(awk -v s="$start" 'NR > s && !closed && /^fi([[:space:];]|$)/ { closed = 1; next } closed && !/^[[:space:]]*(#|$)/ { print NR }' "$rc")
}

# Prints "<file> <value>" for jq filter $1 over the files that follow.
manifest_values() {
  local filter="$1" f
  shift
  for f in "$@"; do
    printf '%s %s\n' "$f" "$(jq -r "$filter" "$f")"
  done
}

check_manifests() {
  local plugin_files market_files f values src
  plugin_files="plugins/zonemix-skills/.claude-plugin/plugin.json plugins/zonemix-skills/.codex-plugin/plugin.json plugins/zonemix-skills/.cursor-plugin/plugin.json"
  market_files="plugins/.claude-plugin/marketplace.json plugins/.cursor-plugin/marketplace.json plugins/.agents/plugins/marketplace.json"
  if ! command -v jq >/dev/null 2>&1; then
    warn "jq is not installed, so the plugin manifests were not checked; brew install jq"
    return 0
  fi
  for f in $plugin_files $market_files; do
    if [[ ! -f "$f" ]]; then fail "$f is missing; each harness needs its manifest"; return 0; fi
    if ! jq -e 'type == "object"' "$f" >/dev/null 2>&1; then
      fail "$f is not a valid JSON object; fix it before the manifests can be compared"
      return 0
    fi
  done
  # shellcheck disable=SC2086 # the lists are space-separated paths without spaces
  values="$(manifest_values '.name + " " + .version' $plugin_files)"
  if [[ "$(printf '%s\n' "$values" | cut -d' ' -f2- | sort -u | wc -l | tr -d ' ')" != 1 ]]; then
    fail "the three plugin.json files disagree on name or version ($(printf '%s\n' "$values" | tr '\n' ';')); bump all three together"
  fi
  # shellcheck disable=SC2086
  values="$(manifest_values '.name' $market_files)"
  if [[ "$(printf '%s\n' "$values" | cut -d' ' -f2- | sort -u | wc -l | tr -d ' ')" != 1 ]]; then
    fail "the three marketplace.json files disagree on name ($(printf '%s\n' "$values" | tr '\n' ';')); keep one marketplace name"
  fi
  for f in $market_files; do
    if ! src="$(jq -r '.plugins[] | select(.name == "zonemix-skills") | .source | if type == "object" then .path else . end' "$f" 2>&1)"; then
      fail "$f has no plugins array ($src); list zonemix-skills under plugins"
      continue
    fi
    if [[ -z "$src" || ! -d "plugins/${src#./}" ]]; then
      fail "$f has no zonemix-skills entry whose source resolves under plugins/; point it at ./zonemix-skills"
    fi
  done
}

# Runs gitleaks with the remaining arguments; fails naming $1 when it finds a leak.
# $2 is the fix to print after the finding.
run_gitleaks() {
  local what="$1" fix="$2" out
  shift 2
  if ! out="$(gitleaks "$@" --no-banner --redact -v -l warn 2>&1)"; then
    printf '%s\n' "$out" | sed 's/^/    /'
    fail "gitleaks found a likely secret in $what (redacted above); $fix"
  fi
}

check_secrets() {
  local f new_fix="remove it and rotate it if it was ever pushed"
  if ! command -v gitleaks >/dev/null 2>&1; then
    fail "gitleaks is not installed, so secrets were not scanned; brew install gitleaks (the Brewfile lists it)"
    return 0
  fi
  # A later commit that deletes a secret does not clear it from history, and pushed history is
  # never rewritten, so the history scan's way out is a reviewed .gitleaksignore entry.
  run_gitleaks "the commit history" "rotate it if it is real, then add its Fingerprint line from above to .gitleaksignore (a false positive goes there too); deleting it in a new commit does not clear history" git .
  run_gitleaks "unstaged changes" "$new_fix" git --pre-commit .
  run_gitleaks "staged changes" "$new_fix" git --pre-commit --staged .
  while IFS= read -r f; do
    run_gitleaks "$f" "$new_fix" dir "$f"
  done < <(git ls-files --others --exclude-standard)
}
