"""1 session's section of the shared prompts note: rendering, omissions and the guarded replace.

A section runs from its `## ` heading to the next `## ` heading outside a code fence. Omission records live in
the section as HTML comments right under the heading, so a rerun applies them again.
"""
from __future__ import annotations

import os
import re
from dataclasses import dataclass
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

from prompt_omit import Omission, apply, parse_record
from prompt_source import Prompt

ZONE = ZoneInfo(os.environ.get("COLLECT_PROMPTS_TZ") or "UTC")
OPEN_FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})(.*)$")
UPDATED = re.compile(r"^updated: .*$", re.M)


class NoteError(Exception):
    """The section cannot be built or written without changing text that is not this section's."""


def fence_for(text: str) -> str:
    longest = max((len(m.group(0)) for m in re.finditer(r"`{3,}", text)), default=0)
    return "`" * max(4, longest + 1)


def when(stamp: str) -> str:
    utc = datetime.strptime(stamp, "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)
    if ZONE.key == "UTC":
        return f"{stamp}Z"
    return f"{stamp}Z ({utc.astimezone(ZONE):%Y-%m-%d %H:%M %Z})"


@dataclass(frozen=True)
class Section:
    heading: str
    text: str
    shown: list[tuple[Prompt, str]]
    total: int
    omissions: list[Omission]


def render(heading: str, label: str, session: str, every: list[Prompt], limit: int,
           stored: list[Omission], fresh: list[Omission]) -> Section:
    long = [p for p in every if p.words > limit]
    stray = sorted({o.key for o in stored + fresh} - {p.key for p in long})
    if stray:
        raise NoteError(f"an omission names {', '.join(stray)}, which is not a prompt of more than {limit} words "
                        "in this transcript")
    shown, kept, parts = [], [], []
    for p in long:
        text, done = apply(p.text, [o for o in stored if o.key == p.key], [o for o in fresh if o.key == p.key])
        kept += done
        shown.append((p, text))
        fence = fence_for(text)
        parts.append(f"### {when(p.stamp)}, {p.words} words\n\n{fence}text\n{text}\n{fence}\n")
    span = f"{every[0].stamp[:10]} to {every[-1].stamp[:10]}" if every else "with no prompts"
    intro = (f"From the {label} session (`{session[:8]}`), {span}. {len(long)} of its {len(every)} prompts run over "
             f"{limit} words, oldest first. Each is quoted word for word, including messages sent while the agent "
             "was working.\n\nImages are not copied, so each shows only as its numbered placeholder.")
    if kept:
        intro += (" 1 passage is left out, marked where it was cut." if len(kept) == 1 else
                  f" {len(kept)} passages are left out, each marked where it was cut.")
    records = "".join(o.record() + "\n" for o in kept)
    head = f"{heading}\n\n" + (records + "\n" if records else "")
    return Section(heading, head + intro + "\n\n" + "\n".join(parts), shown, len(every), kept)


def top_headings(lines: list[str]) -> list[int]:
    """Indexes of the `## ` lines outside code fences."""
    out, fence = [], None
    for i, line in enumerate(lines):
        if fence:
            if re.fullmatch(r" {0,3}" + re.escape(fence[0]) + "{" + str(len(fence)) + r",}\s*", line):
                fence = None
            continue
        m = OPEN_FENCE.match(line)
        if m and not (m.group(1)[0] == "`" and "`" in m.group(2)):
            fence = m.group(1)
        elif line.startswith("## "):
            out.append(i)
    return out


def split(note: str) -> tuple[list[str], list[tuple[str, list[str]]]]:
    lines = note.split("\n")
    tops = top_headings(lines)
    bounds = list(zip(tops, tops[1:] + [len(lines)]))
    return lines[:tops[0] if tops else len(lines)], [(lines[a], lines[a + 1:b]) for a, b in bounds]


def stored_omissions(note: str, heading: str) -> list[Omission]:
    """The omission records above the first quoted prompt of this heading's section."""
    sections = [body for head, body in split(note)[1] if head == heading]
    found = []
    for line in sections[0] if sections else []:
        if line.startswith("### ") or OPEN_FENCE.match(line):
            break
        record = parse_record(line)
        if record:
            found.append(record)
    return found


def merged(note: str, section: str, heading: str, today: str) -> str:
    """The note with this section added or replaced, refused when anything outside it would change."""
    preamble, sections = split(note)
    if sum(head == heading for head, _ in sections) > 1:
        raise NoteError(f"'{heading}' heads more than 1 section; merge them by hand first")
    block = section.rstrip("\n").split("\n")
    lines, tops = note.split("\n"), top_headings(note.split("\n"))
    mine = [i for i in tops if lines[i] == heading]
    if mine:
        later = [i for i in tops if i > mine[0]]
        out = lines[:mine[0]] + block + ([""] + lines[later[0]:] if later else [""])
    else:
        out = note.rstrip("\n").split("\n") + [""] + block + [""]
    new = bump_updated("\n".join(out), today)
    check(note, new, heading, block, today)
    return new


def bump_updated(note: str, today: str) -> str:
    """The note with its front matter's `updated:` set to today."""
    end = note.find("\n---\n", 4) if note.startswith("---\n") else -1
    if end < 0:
        return note
    return UPDATED.sub(f"updated: {today}", note[:end], count=1) + note[end:]


def check(old: str, new: str, heading: str, block: list[str], today: str) -> None:
    old_pre, old_secs = split(old)
    new_pre, new_secs = split(new)
    same_pre = bump_updated("\n".join(old_pre), today) == "\n".join(new_pre)
    if not same_pre or [s for s in old_secs if s[0] != heading] != [s for s in new_secs if s[0] != heading]:
        raise NoteError("another section's heading or body, or the text above the sections, would change")
    mine = [body for head, body in new_secs if head == heading]
    if len(mine) != 1 or [heading] + mine[0][:len(block) - 1] != block:
        raise NoteError(f"'{heading}' would not stand as its own section, likely because a code fence above it "
                        "is never closed")
