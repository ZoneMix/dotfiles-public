"""The bridge to the previous heavy-slot.sh, which kept 1 slot-N folder per held slot beside the
state folder. Slice 2 deletes this module once no run of the previous limiter is left.
"""

import os
import re
import subprocess

from heavy_slot_proc import tree

SLOT_FOLDER = re.compile(r"slot-[0-9]+\Z")


def held_by_previous_limiter(d):
    """How many slots live runs of the previous limiter hold, by that limiter's own rule: an owner
    lives while its wrapper PID has the start time ps printed for it, or exists with a start time
    ps cannot print, or while its recorded command group has a member that is not a zombie. Each
    live owner counts its weight once, however many folders it holds. Nothing is changed."""
    parent = os.path.dirname(d)
    try:
        names = [n for n in os.listdir(parent) if SLOT_FOLDER.match(n)]
    except OSError:
        return 0
    owners = {}
    for name in names:
        try:
            with open(os.path.join(parent, name, "owner"), errors="surrogateescape") as f:
                lines = f.read(1 << 16).splitlines()
        except OSError:
            continue
        rec = {}
        for line in lines:
            k, _, v = line.partition("=")
            rec.setdefault(k, v)
        pid, started, group = rec.get("pid", ""), rec.get("started", ""), rec.get("group", "")
        if (pid, started) in owners:
            continue
        lstart = None
        if started and pid.isdigit() and int(pid) > 0:
            out = subprocess.run(
                ["ps", "-o", "lstart=", "-p", pid],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                env=dict(os.environ, LC_ALL="C", TZ="UTC"),
            )
            lstart = out.stdout.decode(errors="replace").strip() if out.returncode == 0 else None
        live = lstart == "" or lstart == started and started != ""
        live = live or group.isdigit() and int(group) > 0 and bool(tree([], int(group)))
        if live:
            weight = rec.get("weight", "")
            owners[(pid, started)] = min(int(weight), 1000) if weight.isdigit() else 1
    return sum(owners.values())
