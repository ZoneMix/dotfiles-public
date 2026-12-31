"""Passages the operator leaves out of a quoted prompt, such as a step to reproduce, and their records.

`--omit TIME PASSAGE REASON` names the prompt by the time in its heading. PASSAGE is a line or line range
(`3`, `3-5`) or `START...END`, the first and last words of the passage. A record keeps only the span and a
short digest of the cut text, never the text, so a rerun cuts the same span and refuses when it has moved.
"""
from __future__ import annotations

import hashlib
import re
from dataclasses import dataclass, replace

RECORD = re.compile(r"^<!-- collect-prompts omit (?P<key>\S+Z) (?P<unit>lines|chars) (?P<first>\d+)-(?P<last>\d+) "
                    r"sha256 (?P<digest>[0-9a-f]{12}): (?P<reason>.+) -->$")


class OmitError(Exception):
    """An omission does not fit its prompt."""


@dataclass(frozen=True)
class Omission:
    key: str
    unit: str
    first: int
    last: int
    reason: str
    digest: str = ""
    anchor: str = ""

    def record(self) -> str:
        return (f"<!-- collect-prompts omit {self.key} {self.unit} {self.first}-{self.last} sha256 {self.digest}: "
                f"{self.reason} -->")

    def marker(self) -> str:
        if self.unit == "chars":
            return f"[passage left out: {self.reason}]"
        span = f"line {self.first}" if self.first == self.last else f"lines {self.first} to {self.last}"
        return f"[{span} left out: {self.reason}]"


def from_cli(key: str, passage: str, reason: str) -> Omission:
    key = key if key.endswith("Z") else key + "Z"
    reason = " ".join(reason.split())
    lines = re.fullmatch(r"(\d+)(?:-(\d+))?", passage)
    if lines:
        first, last = int(lines.group(1)), int(lines.group(2) or lines.group(1))
        if first < 1 or last < first:
            raise OmitError(f"--omit lines '{passage}' must count up from 1 within the prompt")
        return Omission(key, "lines", first, last, reason)
    if "..." in passage and all(p.strip() for p in passage.split("...", 1)):
        return Omission(key, "chars", 0, 0, reason, anchor=passage)
    raise OmitError(f"--omit passage '{passage}' must be N, N-M or 'first words...last words'")


def parse_record(line: str) -> Omission | None:
    m = RECORD.match(line)
    if not m:
        return None
    return Omission(m["key"], m["unit"], int(m["first"]), int(m["last"]), m["reason"], m["digest"])


def digest(cut: str) -> str:
    return hashlib.sha256(cut.encode()).hexdigest()[:12]


def span(text: str, om: Omission) -> tuple[int, int]:
    """The character span the omission cuts from text."""
    if om.anchor:
        head, tail = (p.strip() for p in om.anchor.split("...", 1))
        spans = {(s, text.find(tail, s + len(head)) + len(tail)) for s in starts(text, head)
                 if text.find(tail, s + len(head)) >= 0}
        if len(spans) != 1:
            raise OmitError(f"--omit for {om.key} matches {len(spans)} passages; give first and last words that "
                            "match exactly 1")
        return spans.pop()
    if om.unit == "chars":
        if om.last > len(text) or om.first >= om.last:
            raise OmitError(f"omission for {om.key} chars {om.first}-{om.last} runs past the prompt")
        return om.first, om.last
    offsets = [0] + [m.end() for m in re.finditer("\n", text)]
    if om.last > len(offsets):
        raise OmitError(f"omission for {om.key} lines {om.first}-{om.last} runs past the prompt's {len(offsets)} lines")
    return offsets[om.first - 1], (offsets[om.last] - 1 if om.last < len(offsets) else len(text))


def starts(text: str, head: str) -> list[int]:
    return [m.start() for m in re.finditer(re.escape(head), text)]


def apply(text: str, stored: list[Omission], fresh: list[Omission]) -> tuple[str, list[Omission]]:
    """Text with each omission cut and marked, and the resolved omissions; a fresh one replaces an overlapping one."""
    resolved = []
    for om in fresh:
        start, end = span(text, om)
        unit_span = (start, end) if om.unit == "chars" else (om.first, om.last)
        resolved.append((start, end, replace(om, first=unit_span[0], last=unit_span[1], anchor="",
                                             digest=digest(text[start:end]))))
    for om in stored:
        start, end = span(text, om)
        if any(start < e and s < end for s, e, _ in resolved):
            continue
        if om.digest != digest(text[start:end]):
            raise OmitError(f"omission for {om.key} {om.unit} {om.first}-{om.last} no longer matches the prompt; pass "
                            "a fresh --omit for it")
        resolved.append((start, end, om))
    resolved.sort(key=lambda row: row[0])
    if any(a[1] > b[0] for a, b in zip(resolved, resolved[1:])):
        raise OmitError(f"2 omissions for {resolved[0][2].key} overlap; give each passage once")
    for start, end, om in reversed(resolved):
        text = text[:start] + om.marker() + text[end:]
    return text, [om for _, _, om in resolved]
