"""The prompts a person typed into 1 Claude Code session, read from its transcript.

Which entries a person typed is decided in eng-mode's `scripts/claude_typed.py`.
"""
from __future__ import annotations

import glob
import json
import os
import sys
from dataclasses import dataclass

sys.path.append(os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "..", "eng-mode", "scripts"))

from claude_typed import typed_text  # noqa: E402

UNSUPPORTED = ("not a Claude Code transcript, and only Claude Code is supported: Codex and Pi sessions do not mark "
               "which messages a person typed, so they are not supported yet")


class TranscriptError(Exception):
    """The transcript is missing or from a harness this tool does not read."""


@dataclass(frozen=True)
class Prompt:
    stamp: str
    text: str

    @property
    def words(self) -> int:
        return len(self.text.split())

    @property
    def key(self) -> str:
        return self.stamp + "Z"


def current_transcript(home: str, session_id: str | None) -> str:
    """The transcript of the Claude Code session named by CLAUDE_CODE_SESSION_ID."""
    if not session_id:
        raise TranscriptError("no CLAUDE_CODE_SESSION_ID in the environment, so pass --transcript <file.jsonl>")
    found = glob.glob(os.path.join(home, ".claude", "projects", "*", session_id + ".jsonl"))
    if len(found) != 1:
        raise TranscriptError(f"found {len(found)} transcripts for session {session_id}; pass --transcript")
    return found[0]


def entries(path: str):
    try:
        fh = open(path, encoding="utf-8", errors="replace")
    except OSError as exc:
        raise TranscriptError(f"cannot read {path}: {exc.strerror}") from exc
    with fh:
        for line in fh:
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if isinstance(entry, dict):
                yield entry


def read_prompts(path: str) -> list[Prompt]:
    """Every typed prompt in the transcript, oldest first, each entry counted once."""
    found: dict[str, tuple[str, int, Prompt]] = {}
    claude = False
    for order, entry in enumerate(entries(path)):
        claude = claude or "sessionId" in entry
        text = typed_text(entry)
        stamp = str(entry.get("timestamp", ""))[:19]
        if text and stamp:
            found.setdefault(str(entry.get("uuid") or (stamp, text)), (stamp, order, Prompt(stamp, text)))
    if not claude:
        raise TranscriptError(f"{path} is {UNSUPPORTED}")
    return [p for _, _, p in sorted(found.values(), key=lambda row: row[:2])]
