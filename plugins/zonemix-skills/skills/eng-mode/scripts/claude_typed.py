"""Which entries of a Claude Code record a person typed, and their text. Shared by collect-prompts.

A user message is a `user` entry with string content, or with text blocks when its origin is a person, or a
`queued_command` attachment, which is how a message sent while the agent worked arrives. A user message is typed
only when its `origin.kind` is `human` and it is none of the kinds in NOT_TYPED, a closed list built from the
shapes in real records. 1 that is none of them and has another origin counts as `other origin`.
"""
from __future__ import annotations

import hashlib
import re

REMINDER = re.compile(r"<system-reminder>.*?</system-reminder>", re.S)
STDOUT = re.compile(r"<local-command-stdout>.*?</local-command-stdout>", re.S)
PASTE_TAG = re.compile(r"</?pasted_content[^>]*>")
COMMAND = re.compile(r"<command-name>(.*?)</command-name>", re.S)
COMMAND_ARGS = re.compile(r"<command-args>(.*?)</command-args>", re.S)
COMMAND_BLOCK = re.compile(r"<command-(message|name|args)>.*?</command-\1>", re.S)
TYPED = ("typed", "typed with image")
NOT_TYPED = (
    ("subagent prompt", lambda entry, meta, origin: entry.get("isSidechain")),
    ("compaction summary", lambda entry, meta, origin: entry.get("isCompactSummary")),
    ("task notification", lambda entry, meta, origin: origin == "task-notification"),
    ("cross-session message", lambda entry, meta, origin: origin == "peer"),
    ("loop or scheduled prompt", lambda entry, meta, origin: entry.get("scheduledTaskId") or entry.get("wakeupSource")),
    ("hook or system reminder", lambda entry, meta, origin: meta.get("isMeta")),
    ("command wrapper", lambda entry, meta, origin: origin is None),
)


def text_of(content: object) -> str:
    if isinstance(content, str):
        return content
    blocks = content if isinstance(content, list) else []
    return "\n".join(b.get("text", "") for b in blocks if isinstance(b, dict) and b.get("type") == "text")


def clean(raw: str) -> str:
    text = STDOUT.sub("", REMINDER.sub("", raw))
    name = COMMAND.search(text)
    if name:
        args = COMMAND_ARGS.search(text)
        head = " ".join(p for p in (name.group(1).strip(), args.group(1).strip() if args else "") if p)
        rest = COMMAND_BLOCK.sub("", text).strip()
        text = head + ("\n\n" + rest if rest else "")
    text = PASTE_TAG.sub("", text)
    return re.sub(r"\n{3,}", "\n\n", text).strip()


def part(entry: dict, key: str) -> dict:
    """The object at KEY, or {} when a record holds something else there."""
    found = entry.get(key)
    return found if isinstance(found, dict) else {}


def message(entry: dict) -> tuple[dict, object] | None:
    """(the dict that carries origin and isMeta, the raw content) of a user message, or None."""
    if entry.get("type") == "attachment":
        attachment = part(entry, "attachment")
        return (attachment, attachment.get("prompt")) if attachment.get("type") == "queued_command" else None
    content = part(entry, "message").get("content") if entry.get("type") == "user" else None
    by_person = part(entry, "origin").get("kind") == "human"
    return (entry, content) if isinstance(content, str) or by_person and isinstance(content, list) else None


def kind_of(entry: dict, loops: set | None = None) -> str | None:
    """None for an entry that is no user message, else 1 of TYPED or the name of the 1 kind it is. A typed
    message whose content holds an image is `typed with image`. With a set of the /loop prompts seen so far, a
    repeat of 1 of them is a `loop or scheduled prompt`."""
    found = message(entry)
    if found is None:
        return None
    meta, raw = found
    origin = part(meta, "origin").get("kind")
    kind = next((k for k, test in NOT_TYPED if test(entry, meta, origin)), None)
    if kind or origin != "human":
        return kind or "other origin"
    text = clean(text_of(raw))
    if loops is not None and text.startswith("/loop"):
        digest = hashlib.sha256(text.encode()).hexdigest()
        if digest in loops:
            return "loop or scheduled prompt"
        loops.add(digest)
    if not text:
        return "empty"
    pictured = isinstance(raw, list) and any(isinstance(b, dict) and b.get("type") == "image" for b in raw)
    return "typed with image" if pictured else "typed"


def typed_text(entry: dict) -> str:
    """The cleaned text a person typed in this entry, or "" when a person typed none of it."""
    return clean(text_of(message(entry)[1])) if kind_of(entry) in TYPED else ""
