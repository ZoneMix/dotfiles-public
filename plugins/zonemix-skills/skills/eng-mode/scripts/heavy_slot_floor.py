"""The heavy-slot floors: free memory and free disk read from the real probes, and what holds a
waiter back from starting even when its slots are free.
"""

import os
import re
import subprocess
import sys
import time

from heavy_slot_record import say, shown

MEM_LINE = re.compile(r"System-wide memory free percentage: *([0-9]{1,3})%")
PROBE_SECONDS = 1
REUSE_SECONDS = 2
TOLD = set()
READINGS = {}
MEM_WHY = (
    "free memory is %d%%, under the floor of %d%% (--min-free-mem or EM_MIN_FREE_MEM_PCT)"
)
DISK_WHY = (
    "free disk is %.1f GiB, under the floor of %d GiB (--min-free-disk or EM_MIN_FREE_DISK_GIB)"
)


def unread(probe, why):
    """A probe that cannot be read counts as passing, said once."""
    if probe not in TOLD:
        TOLD.add(probe)
        say("cannot read %s (%s), so its floor counts as met" % (probe, shown(why)))


def free_mem_pct():
    if sys.platform == "darwin":
        try:
            out = subprocess.run(
                ["/usr/bin/memory_pressure"],
                capture_output=True,
                text=True,
                timeout=PROBE_SECONDS,
                check=False,
            ).stdout
        except (OSError, subprocess.SubprocessError) as e:
            return unread("memory_pressure", str(e))
        found = MEM_LINE.search(out)
        return int(found.group(1)) if found else unread("memory_pressure", "no free percentage")
    try:
        with open("/proc/meminfo") as f:
            info = {w[0]: int(w[1]) for w in map(str.split, f) if len(w) > 1}
        return 100 * info["MemAvailable:"] // info["MemTotal:"]
    except (OSError, KeyError, ValueError, ZeroDivisionError) as e:
        return unread("/proc/meminfo", "%s %s" % (type(e).__name__, e))


def free_disk_gib():
    try:
        st = os.statvfs(".")
    except OSError as e:
        return unread("free disk of the current folder", e.strerror)
    return st.f_bavail * st.f_frsize / 2**30


def reading(probe):
    """probe's value, probed again only once its last probe started REUSE_SECONDS ago."""
    now = time.monotonic()
    if probe not in READINGS or now - READINGS[probe][0] >= REUSE_SECONDS:
        READINGS[probe] = now, probe()
    return READINGS[probe][1]


def short(floors):
    """The kind and the reason of the first floor that fails now, or None. A floor of 0 is off."""
    mem_floor, disk_floor = floors
    mem = reading(free_mem_pct) if mem_floor else None
    if mem is not None and mem < mem_floor:
        return "memory", MEM_WHY % (mem, mem_floor)
    disk = reading(free_disk_gib) if disk_floor else None
    if disk is not None and disk < disk_floor:
        return "disk", DISK_WHY % (disk, disk_floor)
    return None


def single_holder(data, me):
    """The run that already holds slots under me's --single name, or None."""
    return next(
        (
            r
            for r in data["runs"]
            if me["single"] and r["started"] is not None and r["single"] == me["single"]
        ),
        None,
    )


def floor_line(floors):
    mem, disk = free_mem_pct(), free_disk_gib()
    return "floors: free memory %s (floor %d%%), free disk here %s (floor %d GiB)" % (
        "unreadable" if mem is None else "%d%%" % mem,
        floors[0],
        "unreadable" if disk is None else "%.1f GiB" % disk,
        floors[1],
    )
