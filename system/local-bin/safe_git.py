"""Run git on a checkout a Bash command names without running a program that checkout's config names.

Shared by stash-guard, commit-guard and eng-mode-guard, since any agent can plant a repo. ARGS turns off every
such key with a fixed name, and the command line beats every config file and include. Filter, textconv and
merge drivers and hook.<name>.command take a name the repo picks, so no override reaches them: callers only
read refs, config and worktree lists, and never run status, diff, a commit or anything that touches the
worktree. safe_git.sh holds the same set for the shell guards.
"""
from __future__ import annotations

import os
import subprocess

ARGS = ("--no-pager", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "log.showSignature=false",
        "-c", "gpg.program=false", "-c", "gpg.ssh.program=false", "-c", "gpg.x509.program=false",
        "-c", "diff.external=", "-c", "core.sshCommand=false", "-c", "credential.helper=")
ENV = {"GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0"}


def run(path: str, *args: str, timeout: float = 3, env: dict | None = None) -> subprocess.CompletedProcess:
    """git -C path args, with ARGS and ENV laid over env (default: this process's environment)."""
    return subprocess.run(["git", *ARGS, "-C", path, *args], capture_output=True, text=True, timeout=timeout,
                          env={**(os.environ if env is None else env), **ENV})
