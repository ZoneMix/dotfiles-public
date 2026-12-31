#!/usr/bin/env python3
"""Collect the prompts over a word limit that a person typed in 1 Claude Code session into 1 section of a note.

usage: collect_prompts.py --project NAME --label SESSION [--transcript FILE] [--min-words 50]
                          [--note FILE] [--omit TIME PASSAGE REASON]... [--dry-run]

The section is `## <project> (<label>)`. A rerun replaces only that section, and the write is refused when any other section
would change, when a prompt holds a credential-shaped value, when prose-lint fails the section, or when
git-identity-guard denies the note repo's commit identity or cannot check it. The note is committed by path in its git repo and never
pushed. Exit 0 on success or no change, 1 on any refusal.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
import shutil
import subprocess
import sys
from datetime import datetime

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)

from prompt_note import ZONE, NoteError, Section, bump_updated, merged, render, stored_omissions  # noqa: E402
from prompt_omit import OmitError, from_cli  # noqa: E402
from prompt_source import TranscriptError, current_transcript, read_prompts  # noqa: E402

DEFAULT_NOTE = os.environ.get("COLLECT_PROMPTS_NOTE") or "~/notes/prompts.md"
WRITE_TRIES = 3


class Refused(Exception):
    """A gate refused the write; the message names what and why."""


def parse_args(argv: list[str]) -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--project", required=True, help="project name for the heading, such as 'My Project'")
    p.add_argument("--label", required=True, help="session label for the heading, such as my-session")
    p.add_argument("--transcript", help="Claude Code transcript (.jsonl); default: this session's")
    p.add_argument("--min-words", type=int, default=50, help="keep prompts of more than this many words")
    p.add_argument("--note", default=DEFAULT_NOTE, help="note to write (default: %(default)s)")
    p.add_argument("--omit", nargs=3, action="append", default=[], metavar=("TIME", "PASSAGE", "REASON"),
                   help="leave out a passage of the prompt at TIME (as in its heading, with Z): line N, lines N-M, "
                        "or 'first words...last words'; kept in the note so a rerun leaves it out again")
    p.add_argument("--dry-run", action="store_true", help="print the section and write nothing")
    return p.parse_args(argv)


def find_secret_gate():
    """find_secret from outbox_shapes.py, the credential shapes prose-lint refuses."""
    lint = shutil.which("prose-lint")
    path = os.path.join(os.path.dirname(os.path.realpath(lint)), "outbox_shapes.py") if lint else ""
    if not os.path.isfile(path):
        raise Refused("outbox_shapes.py is not installed beside prose-lint, so no secret check can run; run "
                      "scripts/install-system.sh in the dotfiles repo")
    spec = importlib.util.spec_from_file_location("outbox_shapes", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.find_secret


def secret_gate(section: Section) -> None:
    find_secret = find_secret_gate()
    for prompt, text in section.shown:
        shape = find_secret(text)
        if not shape:
            continue
        line = next((i for i, raw in enumerate(text.split("\n"), 1) if find_secret(raw)), None)
        where = f"line {line}" if line else "a span of lines"
        raise Refused(f"the prompt at {prompt.key} holds a {shape} credential value on {where}, and the note "
                      f"takes no secrets; leave it out with --omit {prompt.key} {line or 'N-M'} \"<reason>\"")


def lint(section: Section) -> tuple[bool, str]:
    if not shutil.which("prose-lint"):
        raise Refused("prose-lint is not on PATH; run scripts/install-system.sh in the dotfiles repo")
    run = subprocess.run(["prose-lint", "--profile", "note", "--fragment"], input=section.text,
                         capture_output=True, text=True)
    report = run.stdout.replace("-:", "section line ").strip()
    return run.returncode == 0, report or "clean"


def read_note(path: str) -> str | None:
    try:
        with open(path, encoding="utf-8") as fh:
            return fh.read()
    except FileNotFoundError:
        return None


def new_note(path: str, today: str, limit: int) -> str:
    title = os.path.splitext(os.path.basename(path))[0].replace("-", " ").capitalize()
    return (f"---\ntype: resource\ntitle: {title}\nupdated: {today}\ntags:\n  - prompts\n---\n\n# {title}\n\n"
            f"The owner's prompts of more than {limit} words, collected from each project's agent sessions. Each "
            "project has its own section, and each prompt is quoted word for word.\n")


def git(root: str, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", root, *args], capture_output=True, text=True)


def note_repo(note: str) -> str:
    root = git(os.path.dirname(note), "rev-parse", "--show-toplevel")
    if root.returncode != 0:
        raise Refused(f"{note} is not inside a git repo, so the write could not be committed")
    top = root.stdout.strip()
    if not git(top, "config", "--local", "user.email").stdout.strip():
        raise Refused(f"{top} has no user.email in its own git config, so a commit would use the global default "
                      "identity; set the commit identity in that repo first")
    identity_gate(top)
    return top


def identity_gate(root: str) -> None:
    """Asks git-identity-guard, which holds the denied identities, about a commit in ROOT. Its Bash hook reads only
    command text, so it never sees the commit this script makes through subprocess."""
    guard = shutil.which("git-identity-guard")
    if not guard:
        raise Refused("git-identity-guard is not on PATH, so the note repo's commit identity cannot be checked; run "
                      "scripts/install-system.sh in the dotfiles repo")
    if not shutil.which("jq"):
        raise Refused("jq is not on PATH, and git-identity-guard passes every identity without it, so the note repo's "
                      "commit identity cannot be checked; install jq")
    for var in ("GIT_AUTHOR_EMAIL", "GIT_COMMITTER_EMAIL", "GIT_AUTHOR_NAME", "GIT_COMMITTER_NAME"):
        if var in os.environ:
            raise Refused(f"{var} is set in the environment, and git-identity-guard reads only git config, so it "
                          f"cannot check the identity this commit would carry; unset {var}")
    ask = json.dumps({"tool_input": {"command": "git commit -m collect-prompts"}, "cwd": root})
    run = subprocess.run([guard], input=ask, capture_output=True, text=True)
    if run.returncode == 0 and not run.stdout.strip():
        return
    try:
        why = json.loads(run.stdout)["hookSpecificOutput"]["permissionDecisionReason"]
    except (ValueError, TypeError, KeyError):
        why = f"it exited {run.returncode} with no decision it could parse"
    raise Refused(f"git-identity-guard refuses a commit in {root}, so nothing was written: {why}")


def write(path: str, section: Section, today: str, limit: int) -> bool:
    """Replace the section with the note read right before the write; False when nothing would change."""
    for _ in range(WRITE_TRIES):
        current = read_note(path)
        base = current if current is not None else new_note(path, today, limit)
        new = merged(base, section.text, section.heading, today)
        if current is not None and new == bump_updated(current, today):
            return False
        tmp = f"{path}.collect-prompts-{os.getpid()}"
        with open(tmp, "w", encoding="utf-8") as fh:
            fh.write(new)
        if read_note(path) == current:
            if current is not None:
                shutil.copymode(path, tmp)
            os.replace(tmp, path)
            return True
        os.remove(tmp)
    raise Refused(f"{path} changed under {WRITE_TRIES} tries in a row; another agent is writing it, so run again")


def commit(root: str, note: str, heading: str, limit: int) -> str:
    rel = os.path.relpath(os.path.realpath(note), os.path.realpath(root))
    message = f"docs: collect {heading[3:]} prompts over {limit} words"
    for step in (("add", "--", rel), ("commit", "-q", "-m", message, "--", rel)):
        run = git(root, *step)
        if run.returncode != 0:
            raise Refused(f"git {step[0]} failed, so the note is written but not committed: "
                          f"{(run.stderr or run.stdout).strip()}")
    return git(root, "rev-parse", "--short", "HEAD").stdout.strip()


def run(args: argparse.Namespace) -> int:
    note = os.path.abspath(os.path.expanduser(args.note))
    transcript = args.transcript or current_transcript(os.path.expanduser("~"), os.environ.get("CLAUDE_CODE_SESSION_ID"))
    every = read_prompts(transcript)
    heading = f"## {args.project.strip()} ({args.label.strip()})"
    session = os.path.splitext(os.path.basename(transcript))[0]
    stored = stored_omissions(read_note(note) or "", heading)
    fresh = [from_cli(*spec) for spec in args.omit]
    section = render(heading, args.label.strip(), session, every, args.min_words, stored, fresh)
    secret_gate(section)
    clean, report = lint(section)
    if args.dry_run:
        print(section.text, end="")
        print(f"prose-lint: {report}", file=sys.stderr)
        return 0 if clean else 1
    if not clean:
        raise Refused(f"prose-lint fails the section, so nothing was written:\n{report}")
    root = note_repo(note)
    today = datetime.now(ZONE).strftime("%Y-%m-%d")
    counts = f"{len(section.shown)} of {section.total} prompts over {args.min_words} words"
    if not write(note, section, today, args.min_words):
        print(f"{heading}: no change ({counts}); prose-lint: {report}")
        return 0
    sha = commit(root, note, heading, args.min_words)
    left_out = len(section.omissions)
    print(f"{heading}: {counts}, {left_out} passage{'' if left_out == 1 else 's'} left out, written to {note} and "
          f"committed as {sha}; prose-lint: {report}")
    return 0


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    try:
        return run(args)
    except (Refused, NoteError, OmitError, TranscriptError) as exc:
        print(f"REFUSED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
