#!/usr/bin/env bash
# shellcheck shell=sh
# Sourced by git-identity-guard and push-guard. safe_git runs git on a checkout a Bash command names without
# running a program that checkout's config names, since any agent can plant a repo. The flags turn off every
# such key with a fixed name, and the command line beats every config file and include. Filter, textconv and
# merge drivers and hook.<name>.command take a name the repo picks, so no flag reaches them: callers only read
# refs, config and logs, and never run status, diff, a commit or anything that touches the worktree.
# safe_git.py holds the same set for the Python guards.
safe_git() {
  GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 git --no-pager -c core.fsmonitor=false -c core.hooksPath=/dev/null \
    -c log.showSignature=false -c gpg.program=false -c gpg.ssh.program=false -c gpg.x509.program=false \
    -c diff.external= -c core.sshCommand=false -c credential.helper= "$@"
}
