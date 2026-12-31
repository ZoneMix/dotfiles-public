"""Processes for heavy-slot: start times, the process tree and group, signals tied to a start
time, the signals this process received, and stopping CMD's tree.
"""

import contextlib
import ctypes
import os
import shutil
import signal
import struct
import subprocess
import sys
import time

STOPS = []


def attempt(fn, *args, **kwargs):
    with contextlib.suppress(OSError):
        return fn(*args, **kwargs)


def darwin_proc(pid, libc=ctypes.CDLL(None) if sys.platform == "darwin" else None):
    buf, mib, size = (
        ctypes.create_string_buffer(648),
        (ctypes.c_int * 4)(1, 14, 1, pid),
        ctypes.c_size_t(648),
    )
    if libc.sysctl(mib, 4, buf, ctypes.byref(size), None, 0) or size.value != 648:
        return None
    sec, usec = struct.unpack_from("=qi", buf, 0)
    return (
        (sec * 1000000 + usec, buf.raw[36] == 5)
        if struct.unpack_from("=i", buf, 40)[0] == pid
        else None
    )


def linux_proc(pid):
    with contextlib.suppress(OSError, IndexError, ValueError):
        with open("/proc/%d/stat" % pid, "rb") as f:
            rest = f.read().rsplit(b")", 1)[1].split()
        return int(rest[19]), rest[0] == b"Z"


proc = darwin_proc if sys.platform == "darwin" else linux_proc


def started_at(pid):
    info = proc(pid) if pid else None
    return info[0] if info and not info[1] else None


def tied(pid, start):
    return bool(pid) and start is not None and started_at(pid) == start


def group_alive(pgid):
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        pass
    return True


def holders_of(path, timeout):
    """The PIDs lsof names as holding path open, None when lsof is not on PATH or failed, and
    "timed out" when it ran out of time."""
    if not shutil.which("lsof"):
        return None
    with contextlib.suppress(OSError, subprocess.SubprocessError):
        try:
            out = subprocess.run(
                ["lsof", "-t", "--", path],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                timeout=max(0.01, timeout),
            ).stdout
        except subprocess.TimeoutExpired:
            return "timed out"
        return [int(p) for p in out.split() if p.isdigit()]
    return None


def tree(roots, group=None):
    out = attempt(
        subprocess.run, ["ps", "-A", "-o", "pid=,ppid=,pgid=,stat="], stdout=subprocess.PIPE
    )
    rows = [r.split() for r in (out.stdout.decode() if out else "").splitlines()]
    rows = [tuple(map(int, r[:3])) for r in rows if len(r) == 4 and not r[3].startswith("Z")]
    kids, depth, level = {}, {}, [r[0] for r in rows if r[0] in roots]
    for pid, ppid, _ in rows:
        kids.setdefault(ppid, []).append(pid)
    for k in range(64):
        depth.update((p, k) for p in level if p not in depth)
        level = [c for p in level for c in kids.get(p, []) if c not in depth]
    depth.update((pid, 64) for pid, _, pgid in rows if group and pgid == group and pid not in depth)
    depth.pop(os.getpid(), None)
    return [
        (p, s)
        for p in sorted(depth, key=lambda p: -depth[p])
        for s in [started_at(p)]
        if s is not None
    ]


def send(victims, sig):
    """The one place the program signals a PID: each (PID, start time) gets sig only when that PID
    has that start time at this moment, so a PID a new process took is left alone."""
    for pid, start in victims:
        if pid and start is not None and started_at(pid) == start:
            attempt(os.kill, pid, sig)


def stop_tree(gather, done, grace):
    """Sends TERM to what gather gives, deepest first, then KILL to that and what gather gives
    then, once grace runs out or a 2nd signal comes, unless done says it has ended."""
    first, seen, end = gather(), len(STOPS), time.monotonic() + grace
    send(first, signal.SIGTERM)
    while not done() and time.monotonic() < end and len(STOPS) == seen:
        time.sleep(0.1)
    if not done():
        send(first + gather(), signal.SIGKILL)


def stop_own(pid, start, grace):
    """Stops CMD's tree, then KILLs what is left of its group and reaps CMD. CMD stays unreaped
    until then, so its PID, which is also its group's, cannot be another's. A CMD that exited and
    left nothing behind costs 1 look at the process table."""
    if tree([pid], pid):
        stop_tree(lambda: tree([pid], pid) + [(pid, start)], lambda: not tree([pid], pid), grace)
    attempt(os.killpg, pid, signal.SIGKILL)
    code = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
    return 128 - code if code < 0 else code
