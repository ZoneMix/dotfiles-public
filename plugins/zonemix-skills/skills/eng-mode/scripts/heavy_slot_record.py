"""The heavy-slot record rule: what a run's record holds, what tells 2 runs apart, and how any text
is printed, plus the messages every module shares.
"""

import re
import sys

LABEL = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:@+-]{0,63}\Z")
ODD = re.compile(r"[\\\x00-\x1f\x7f\ud800-\udc7f\udd00-\udfff]")
MAX_PID = 2**31 - 1
SANE_PLACE = 2**53
NO_PLACE = "a live run holds place 2^53, the last place, so no new run can take one until it ends"
HELD_BY = {"memory": "its memory floor", "disk": "its disk floor", "single": "its --single name"}
FIELDS = {
    "id": (int, 1, SANE_PLACE, False),
    "n": (int, 1, 1000, False),
    "weight": (int, 1, 1000, False),
    "wrapper": (int, 1, MAX_PID, False),
    "wrapper_start": (int, 0, 2**63, True),
    "queued": (float, 0, 1e10, False),
    "started": (float, 0, 1e10, True),
    "pgid": (int, 1, MAX_PID, True),
    "cmd_start": (int, 0, 2**63, True),
}


class Exit(Exception):
    """args: the exit code, then a message for stderr, if any."""


def say(message):
    print("heavy-slot: " + message, file=sys.stderr, flush=True)


def broken(message):
    return Exit(70, message + ", so heavy-slot cannot count the slots safely; move it aside")


def shown(text):
    """text as printable ASCII: a backslash, a control character, an odd surrogate and every byte
    past ASCII become escapes, so any command or state survives being printed."""
    text = ODD.sub(
        lambda m: "\\x%02x" % ord(m.group()) if m.group() < "\x80" else "\\u%04x" % ord(m.group()),
        text,
    )
    return text.encode("utf-8", "surrogateescape").decode("ascii", "backslashreplace")


def fits(value, kind, low, high, nullable):
    if value is None:
        return nullable
    number = type(value) is int or kind is float and type(value) is float
    return number and low <= value <= high


def clean(r):
    """The record with only its known fields when every field has its exact type and range, else
    None. Unknown fields are left out, so a later version can add some."""
    if not isinstance(r, dict) or not all(fits(r.get(k), *rule) for k, rule in FIELDS.items()):
        return None
    label, cmd, single, held = r.get("label"), r.get("cmd"), r.get("single"), r.get("held")
    if not all(name is None or type(name) is str and LABEL.match(name) for name in (label, single)):
        return None
    if type(cmd) is not str or len(cmd) > 4096 or r["weight"] > r["n"]:
        return None
    held = held if type(held) is str and held in HELD_BY else None
    weight = 0 if r.get("inner") is True else r["weight"]
    return dict(
        {k: r.get(k) for k in FIELDS}, weight=weight, label=label, cmd=cmd, single=single, held=held
    )


def stored(r):
    """The record as written. An inner run, which takes no slot, is written as weight 1 and marked
    inner, so a wrapper of the version before, which drops a record of weight 0, keeps it."""
    return dict(r, weight=1, inner=True) if not r["weight"] else r


def key(r):
    """What tells runs apart, even 2 that a lost state left holding the same place number."""
    return r["id"], r["wrapper"], r["wrapper_start"]
