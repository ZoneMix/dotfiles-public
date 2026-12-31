#!/usr/bin/env bash
# Tests that no guard runs a program a repo's own config names. Each route plants a bare repo and a
# worktree repo whose config, attributes or hooks point at a marker script, then feeds every guard
# commands that name the planted repo. A marker that writes its name to the marks file fails the route.
# Usage: system/tests/git-config-routes/run.sh
# shellcheck disable=SC2016 # the sh -c and python3 -c scripts expand their own arguments
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$(cd "$HERE/../../local-bin" && pwd)"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
MARKS="$WORK/marks"
: > "$MARKS"

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 XDG_CACHE_HOME="$WORK/cache"
export GIT_IDENTITY_DENY_FILE="$WORK/deny.local" COMMIT_GUARD_SHELL_DEFS="$HERE/../commit-guard/shell-defs.snapshot"
export PUSH_GUARD_SHELL_DEFS="$HERE/../push-guard/shell-defs.snapshot" PUSH_GUARD_LOG="$WORK/warn.log"
export PUSH_APPROVALS_FILE="$WORK/approvals.local" PUSH_GUARD_ENFORCED="$WORK/enforced"
printf '%s\n' 'denied@example.test' > "$GIT_IDENTITY_DENY_FILE"
printf '%s\n' 'example.test/* push push-main merge-main' > "$PUSH_APPROVALS_FILE"

mkdir "$WORK/routes"
# marker <name>: a script that records <name> in the marks file whenever anything runs it.
marker() {
  printf '#!/bin/sh\necho %s >> %s\n' "$1" "$MARKS" > "$WORK/routes/$1"
  chmod +x "$WORK/routes/$1"
  printf '%s' "$WORK/routes/$1"
}

HOOKS="applypatch-msg pre-applypatch post-applypatch pre-commit pre-merge-commit prepare-commit-msg commit-msg
  post-commit pre-rebase post-checkout post-merge pre-push pre-receive update proc-receive post-receive post-update
  reference-transaction push-to-checkout pre-auto-gc post-rewrite post-index-change fsmonitor-watchman"
# hooks_dir <dir> <marker>: every hook git knows, each a copy of that marker.
hooks_dir() {
  mkdir -p "$1"
  for h in $HOOKS; do cp "$(marker "$2")" "$1/$h"; done
}

empty_tree=$(git hash-object -t tree /dev/null)
# signed <git dir> <parent> <armor first line> <armor last line>: a commit whose gpgsig header holds a fake
# signature in that armor, which git hands to the program for that format when it shows signatures.
signed() {
  local head=("tree $empty_tree")
  [ -z "$2" ] || head+=("parent $2")
  printf '%s\n' "${head[@]}" "author A <a@example.test> 1 +0000" "committer A <a@example.test> 1 +0000" \
    "gpgsig $3" " " " AAAA" " $4" "" "signed" > "$WORK/commit.txt"
  git --git-dir="$1" hash-object -t commit -w "$WORK/commit.txt"
}

# plant <route> <git config key=value>...: a bare repo $WORK/<route>.git and a worktree repo $WORK/<route>,
# each with 3 commits carrying PGP, SSH and X.509 signatures, attributes naming the evil driver, default
# hooks that are markers, and the given config set last, so nothing runs while planting.
plant() {
  local route="$1" gd tip kv
  shift
  git init -q --bare -b main "$WORK/$route.git"
  git init -q -b main "$WORK/$route"
  printf '%s\n' a > "$WORK/$route/a.txt"
  printf '%s\n' '* diff=evil filter=evil merge=evil' > "$WORK/$route/.gitattributes"
  git -C "$WORK/$route" add a.txt .gitattributes
  git -C "$WORK/$route" -c user.name=A -c user.email=a@example.test commit -q -m base
  for gd in "$WORK/$route.git" "$WORK/$route/.git"; do
    tip=$(git --git-dir="$gd" rev-parse -q --verify refs/heads/main || true)
    tip=$(signed "$gd" "$tip" "-----BEGIN PGP SIGNATURE-----" "-----END PGP SIGNATURE-----")
    tip=$(signed "$gd" "$tip" "-----BEGIN SSH SIGNATURE-----" "-----END SSH SIGNATURE-----")
    tip=$(signed "$gd" "$tip" "-----BEGIN SIGNED MESSAGE-----" "-----END SIGNED MESSAGE-----")
    git --git-dir="$gd" update-ref refs/heads/main "$tip"
    git --git-dir="$gd" branch -q feature main
    mkdir -p "$gd/info"
    printf '%s\n' '* diff=evil filter=evil merge=evil' > "$gd/info/attributes"
    git --git-dir="$gd" remote add origin "ssh://git@example.test/team/widget.git"
    git --git-dir="$gd" config branch.main.remote origin
    git --git-dir="$gd" config alias.zz "!$(marker alias)"
    hooks_dir "$gd/hooks" hooks
    for kv in "$@"; do git --git-dir="$gd" config --add "${kv%%=*}" "${kv#*=}"; done
  done
  printf '%s\n' a b > "$WORK/$route/a.txt"
}

include_file() {
  printf '[log]\n\tshowSignature = true\n[gpg]\n\tprogram = %s\n' "$(marker "$1")" > "$WORK/$1.inc"
  printf '%s' "$WORK/$1.inc"
}

plant fsmonitor "core.fsmonitor=$(marker fsmonitor)"
mkdir -p "$WORK/hookspath"
hooks_dir "$WORK/hookspath/hooks" hookspath
plant hookspath "core.hooksPath=$WORK/hookspath/hooks"
hook_events=()
for h in $HOOKS; do hook_events+=("hook.evil.event=$h"); done
plant hookconfig "hook.evil.command=$(marker hookconfig)" "${hook_events[@]}"
plant gpg-openpgp log.showSignature=true "gpg.program=$(marker gpg-openpgp)"
plant gpg-ssh log.showSignature=true gpg.format=ssh "gpg.ssh.allowedSignersFile=$WORK/allowed" \
  "gpg.ssh.program=$(marker gpg-ssh)"
plant gpg-x509 log.showSignature=true "gpg.x509.program=$(marker gpg-x509)"
plant diff-external "diff.external=$(marker diff-external)"
plant textconv "diff.evil.textconv=$(marker textconv)" "diff.evil.command=$(marker textconv)"
plant filter "filter.evil.clean=$(marker filter)" "filter.evil.smudge=$(marker filter)" \
  filter.evil.required=true "merge.evil.driver=$(marker filter)"
plant pager "core.pager=$(marker pager)" "pager.log=$(marker pager)" "pager.config=$(marker pager)" \
  "pager.remote=$(marker pager)" "pager.worktree=$(marker pager)" "pager.symbolic-ref=$(marker pager)"
plant ssh "core.sshCommand=$(marker ssh)" "core.gitProxy=$(marker ssh)" "core.askPass=$(marker ssh)"
plant credential "credential.helper=$(marker credential)"
plant alias "alias.log=!$(marker alias)" "alias.config=!$(marker alias)" "alias.rev-parse=!$(marker alias)"
plant include "include.path=$(include_file include)"
plant includeif "includeIf.gitdir:$WORK/.path=$(include_file includeif)"

# feed <guard> <command>: runs the guard on one Bash command from $WORK, as Claude Code would.
feed() {
  jq -nc --arg c "$2" --arg d "$WORK" '{tool_name: "Bash", cwd: $d, session_id: "s-routes", tool_input: {command: $c}}' |
    "$BIN/$1" > /dev/null 2>&1 || true
}

# commands <guard> <repo>: commands naming <repo> that reach every git call the guard makes.
commands() {
  case "$1" in
    git-identity-guard) printf '%s\n' "git -C $2 push origin main" "git -C $2 push" "git -C $2 commit -m x" \
      "cd $2 && git push --all origin" ;;
    push-guard) printf '%s\n' "git -C $2 push origin feature" "git -C $2 push" "git -C $2 zz" \
      "cd $2 && gh pr merge 1" "git --git-dir=$2 push origin main" ;;
    stash-guard) printf '%s\n' "git -C $2 stash pop" ;;
    commit-guard) printf '%s\n' "git -C $2 push --no-verify origin agent/x" "git -C $2 push --no-verify" ;;
    eng-mode-guard) printf '%s\n' "git -C $2 merge feature" ;;
    cd-git-guard) printf '%s\n' "cd $2 && git commit -m x" ;;
  esac
}

export ENG_MODE_GUARD_LOG="$WORK/eng-warn.log" ENG_MODE_GUARD_MODE="$WORK/eng-mode.local"
export ENG_MODE_HEAVY_LIST="$WORK/eng-heavy.local"
PASS=0
FAILS=0
for route in fsmonitor hookspath hookconfig gpg-openpgp gpg-ssh gpg-x509 diff-external textconv filter pager ssh credential \
  alias include includeif; do
  for guard in git-identity-guard push-guard stash-guard commit-guard eng-mode-guard cd-git-guard; do
    : > "$MARKS"
    for repo in "$WORK/$route.git" "$WORK/$route"; do
      while IFS= read -r command; do feed "$guard" "$command"; done < <(commands "$guard" "$repo")
    done
    if [ -s "$MARKS" ]; then
      printf '  [FAIL] %s ran the %s route: %s\n' "$guard" "$route" "$(sort -u "$MARKS" | tr '\n' ' ')"
      FAILS=$((FAILS + 1))
    else
      PASS=$((PASS + 1))
    fi
  done
done

# ran <runner> <route> <git args>...: runs one git call on the route's worktree repo through plain git, or
# through safe_git from the shell (sh) or Python (py) helper, and is true when the route's marker ran.
ran() {
  local runner="$1" route="$2" pty=()
  shift 2
  [ "$route" != pager ] || pty=(script -q /dev/null)
  case "$runner" in
    git) set -- git -C "$WORK/$route" "$@" ;;
    sh) set -- sh -c '. "$0/safe_git.sh"; safe_git "$@"' "$BIN" -C "$WORK/$route" "$@" ;;
    py) set -- python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import safe_git; safe_git.run(*sys.argv[2:])' \
      "$BIN" "$WORK/$route" "$@" ;;
  esac
  : > "$MARKS"
  printf 'protocol=https\nhost=example.test\n\n' |
    GIT_TERMINAL_PROMPT=0 ${pty[@]+"${pty[@]}"} "$@" > /dev/null 2>&1 || true
  grep -qx "$route" "$MARKS"
}

result() {
  if [ "$1" = ok ]; then PASS=$((PASS + 1)); else printf '  [FAIL] %s\n' "$2"; FAILS=$((FAILS + 1)); fi
}

# closed <route> <git args>...: a git call that runs the route's marker under plain git runs nothing through
# safe_git, so the override set itself closes the route for any read.
closed() {
  local route="$1" runner
  shift
  for runner in sh py; do
    if ran "$runner" "$route" "$@"; then
      result no "safe_git ($runner) git $* still ran the $route marker"
    else
      result ok
    fi
  done
  if ran git "$route" "$@"; then result ok; else result no "control: plain git $* did not run the $route marker"; fi
}

# avoided <route> <git args>...: a route no override can reach, since the driver or hook name is the repo's
# own; plain git runs it, so the guards close it only by never making such a call (the loop above).
avoided() {
  local route="$1"
  shift
  if ran git "$route" "$@"; then result ok; else result no "control: plain git $* did not run the $route marker"; fi
}

closed fsmonitor status --porcelain
closed hookspath -c user.name=A -c user.email=a@example.test commit -q --allow-empty -m x
closed gpg-openpgp log --format=%H
closed gpg-ssh log --format=%H
closed gpg-x509 log --format=%H
closed include log --format=%H
closed includeif log --format=%H
closed pager log -1
closed ssh ls-remote origin
closed credential credential fill
avoided hookconfig -c user.name=A -c user.email=a@example.test commit -q --allow-empty -m x
closed diff-external diff
avoided textconv diff
avoided filter diff
avoided alias zz

printf 'git-config-routes: %d passed, %d failed\n' "$PASS" "$FAILS"
[ "$FAILS" -eq 0 ]
