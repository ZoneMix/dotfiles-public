"""The heavy-slot queue: take a place, wait for it to come first and fit, claim the slots, prune
runs that are gone, and tell which PIDs are tied to a run.
"""

import fcntl
import os
import time

from heavy_slot_floor import short, single_holder
from heavy_slot_previous import held_by_previous_limiter
from heavy_slot_proc import STOPS, started_at, tied, tree
from heavy_slot_record import NO_PLACE, SANE_PLACE, Exit, key, say, shown
from heavy_slot_store import (
    alive,
    keep,
    known_alive,
    load,
    own_file,
    run_path,
    seen,
    state,
    state_dir,
)

POLL = 0.25
SAY_EVERY = 60
FLOORS = ("memory", "disk")
RETRY = ". Retry later, or pass a longer --wait"


def wrapper_pid(r):
    """The wrapper's PID while that PID is still the run's, else gone."""
    return r["wrapper"] if tied(r["wrapper"], r["wrapper_start"]) else "gone"


def who(r):
    return "place %d (pid %s, label %s: %s)" % (
        r["id"],
        wrapper_pid(r),
        r["label"] or "-",
        shown(r["cmd"]),
    )


def iso(t):
    return "%s (%ds)" % (
        time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t)),
        max(0, time.time() - t),
    )


def prune(d, data, me=None):
    """Drops the records of runs that are gone. Their run files went when the state was read."""
    gone = [r for r in data["runs"] if r["id"] != me and not known_alive(d, data, r)]
    for r in gone:
        say(
            "%s %s, whose run is gone"
            % ("took over the slots of" if r["started"] else "dropped", who(r))
        )
    data["runs"], data["dirty"] = (
        [r for r in data["runs"] if r not in gone],
        data["dirty"] or bool(gone),
    )


def snapshot():
    """The state folder, its live runs, and the place the next run would take, changing nothing."""
    d, exists = state_dir(False)
    if not exists:
        return d, [], 1
    data = seen(d)
    return d, [r for r in data["runs"] if known_alive(d, data, r)], data["next"]


def open_new(d, place):
    """A new run file at place, made and locked, or None when anything already has that name."""
    try:
        fd = os.open(run_path(d, place), os.O_RDWR | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    except FileExistsError:
        return None
    fcntl.flock(fd, fcntl.LOCK_EX)
    return fd


def take_place(d, first):
    """The first place from first on that has no file, with a new run file made and locked there.
    No place past 2^53 is ever handed out: a run that would need one exits 70 instead."""
    place = first
    while place <= SANE_PLACE:
        fd = open_new(d, place)
        if fd is not None:
            return place, fd
        place += 1
    raise Exit(70, NO_PLACE)


def register(run):
    with state(run.dir) as data:
        prune(run.dir, data)
        if not run.w:
            run.n = next((r["n"] for r in data["runs"] if r["weight"]), run.n)
        for r in (r for r in data["runs"] if r["n"] != run.n):
            raise Exit(
                64,
                "this run counts N=%d, but %s counts N=%d; use its --slots or EM_SLOTS"
                % (run.n, who(r), r["n"]),
            )
        run.id, run.fd = take_place(run.dir, data["next"])
        record = dict(
            id=run.id,
            n=run.n,
            weight=run.w,
            label=run.label,
            wrapper=os.getpid(),
            wrapper_start=started_at(os.getpid()),
            queued=time.time(),
            started=None,
            pgid=None,
            cmd_start=None,
            cmd=run.cmd,
            single=run.single,
            held=None,
        )
        keep(run, record)
        data["next"], data["dirty"] = run.id + 1, True
        data["runs"].append(record)


def passable(data, r):
    """Whether later runs pass waiter r, which keeps its place: it needs no slot, or its floor or a
    live holder of its --single name holds it back, so it could not use the slots."""
    by_name = r["held"] == "single" and single_holder(data, r) is not None
    return not r["weight"] or r["held"] in FLOORS or by_name


def can_claim(data, me, n):
    """Whether me needs no slot, or is first of the waiters not passed and fits."""
    if not me["weight"]:
        return True
    head = min(
        r["id"]
        for r in data["runs"]
        if r["started"] is None and (key(r) == key(me) or not passable(data, r))
    )
    used = sum(r["weight"] for r in data["runs"] if r["started"] is not None)
    used += data.get("previous", 0)
    return head == me["id"] and n - used >= me["weight"]


def name_ahead(data, me, n):
    """A waiter queued before me with me's --single name that could start now, or None."""
    return next(
        (
            r
            for r in data["runs"]
            if me["single"]
            and r["single"] == me["single"]
            and r["started"] is None
            and r["id"] < me["id"]
            and r["held"] not in FLOORS
            and can_claim(data, r, n)
        ),
        None,
    )


def crowd(data, me):
    held = "; ".join(
        "pid %s (%s) since %s" % (wrapper_pid(r), shown(r["cmd"]), iso(r["started"]))
        for r in data["runs"]
        if r["started"] is not None and r["weight"]
    )
    ahead = sum(
        1 for r in data["runs"] if r["started"] is None and r["weight"] and r["id"] < me["id"]
    )
    parts = ["held by " + held] if held else []
    if data.get("previous"):
        parts.append("runs of the previous limiter hold %d of the slots" % data["previous"])
    return "%s; %d runs are queued ahead" % ("; ".join(parts) or "held by no live run", ahead)


def mine(run, data):
    return next(
        (r for r in data["runs"] if r["id"] == run.id and r["wrapper"] == os.getpid()), None
    )


def put_back(run, data):
    """Puts this run's own record back in the state, with its place and times unchanged."""
    me = dict(run.record)
    data["runs"] = [r for r in data["runs"] if key(r) != key(me)] + [me]
    data["next"], data["dirty"] = max(data["next"], run.id + 1), True
    say("put back %s, which the state had lost" % who(me))
    return me


def reassert(run):
    """When this run's own run file is gone, makes a new one under the lock, at its own place while
    no file has that name and else at a new place, and records itself there as what it is."""
    if own_file(run):
        return
    with state(run.dir) as data:
        place, fd = run.id, open_new(run.dir, run.id)
        if fd is None:
            place, fd = take_place(run.dir, data["next"])
            say(
                "another file took place %d, so %s moves to place %d"
                % (run.id, who(run.record), place)
            )
        else:
            say("made a new run file for %s, whose own was removed" % who(run.record))
        data["runs"] = [r for r in data["runs"] if key(r) != key(run.record)]
        os.close(run.fd)
        run.id, run.fd = place, fd
        keep(run, dict(run.record, id=place))
        data["runs"].append(dict(run.record))
        data["next"], data["dirty"] = max(data["next"], place + 1), True


def held_back(data, me, floor, n):
    """The kind and reason that hold this run back though its slots may be free, or None."""
    if floor:
        return floor
    other = single_holder(data, me)
    if other:
        return "single", "%s still runs with --single %s" % (who(other), me["single"])
    ahead = name_ahead(data, me, n)
    return ahead and ("single", "%s waits ahead of it for --single %s" % (who(ahead), me["single"]))


def claim(run, floor):
    """Under the lock: prunes, records what holds this run back, and claims the slots when nothing
    does and this run is first in line and fits."""
    with state(run.dir) as data:
        prune(run.dir, data, run.id)
        me = mine(run, data) or put_back(run, data)
        data["previous"] = held_by_previous_limiter(run.dir)
        why = held_back(data, me, floor, run.n)
        if why is None and can_claim(data, me, run.n):
            me["started"], me["held"], data["dirty"] = time.time(), None, True
            keep(run, me)
        elif me["held"] != (why and why[0]):
            me["held"], data["dirty"] = why and why[0], True
            keep(run, me)
    return data, me, why


def wait_turn(run):
    """Peeks at the renamed-into-place state without the lock, and takes the lock only to claim,
    prune or change what holds this run back. The floors are read before each peek."""
    end = None if run.wait is None else time.monotonic() + run.wait
    told = {}
    while not STOPS:
        reassert(run)
        floor = short(run.floors)
        data = load(run.dir, rebuild=False)
        me = mine(run, data)
        why = me and held_back(data, me, floor, run.n)
        if (
            me is None
            or data["dirty"]
            or me["held"] != (why and why[0])
            or why is None and can_claim(data, me, run.n)
            or not all(alive(run.dir, r) for r in data["runs"] if r["id"] < run.id or r["started"])
        ):
            data, me, why = claim(run, floor)
            if me["started"]:
                return
        if end is not None and time.monotonic() >= end:
            raise Exit(75, timed_out(run, data, me, why))
        tell(run, data, me, why, told)
        time.sleep(POLL)
    raise Exit(128 + STOPS[0])


def timed_out(run, data, me, why):
    if why:
        return "waited %ds and was still held back, so nothing ran: %s%s" % (
            run.wait,
            why[1],
            RETRY,
        )
    return "%d of %d slots did not come free in %ds; %s%s" % (
        run.w,
        run.n,
        run.wait,
        crowd(data, me),
        RETRY,
    )


def tell(run, data, me, why, told):
    """Says the run's place once, then 1 line each time what holds it back changes: a new floor or
    holder at once, and the same floor with a new value at most once a minute."""
    now, topic = time.monotonic(), why and (why[0] if why[0] in FLOORS else why[1])
    if not told:
        limit = "with no limit" if run.wait is None else "up to %ds" % run.wait
        need = (
            "; held back: " + why[1]
            if why
            else " for %d of %d slots; %s" % (run.w, run.n, crowd(data, me))
        )
        say("place %d in the queue, waiting %s%s" % (run.id, limit, need))
    elif why and why[1] != told["last"] and now - told.get(topic, -SAY_EVERY) >= SAY_EVERY:
        say("place %d is held back: %s" % (run.id, why[1]))
    else:
        return
    told.update({"last": why and why[1], topic: now})


def root_of(r):
    return (
        r["wrapper"]
        if tied(r["wrapper"], r["wrapper_start"])
        else r["pgid"]
        if tied(r["pgid"], r["cmd_start"])
        else None
    )


def gather(runs):
    """Each run's tree from its tied roots, deepest first, then its recorded wrapper and command
    PIDs with their recorded start times, which the send checks."""
    victims = []
    for r in runs:
        roots = [(r["wrapper"], r["wrapper_start"]), (r["pgid"], r["cmd_start"])]
        group = r["pgid"] if tied(r["pgid"], r["cmd_start"]) else None
        walked = tree([p for p, s in roots if tied(p, s)], group)
        victims += walked + [(p, s) for p, s in roots if p and p not in dict(walked)]
    return victims
