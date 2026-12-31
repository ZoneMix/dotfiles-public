"""The heavy-slot status and stop commands: describe each run truthfully, print only PIDs tied to a
run, stop runs through the one send, and abandon a STALE holder on a person's word.
"""

import os
import time

from heavy_slot_floor import floor_line
from heavy_slot_previous import held_by_previous_limiter
from heavy_slot_proc import attempt, group_alive, holders_of, stop_tree, tied
from heavy_slot_queue import gather, iso, root_of, snapshot, who
from heavy_slot_record import HELD_BY, NO_PLACE, SANE_PLACE, key, say, shown
from heavy_slot_store import own_run_file, run_path, state

LSOF_SECONDS = 2
LSOF_UNTIL = []


def held_by(d, r):
    """Who holds the run file, as lsof says within what is left of the 2 seconds this call gives
    lsof in all, counted from lsof's first use. Once those are spent, lsof is not run."""
    if not LSOF_UNTIL:
        LSOF_UNTIL.append(time.monotonic() + LSOF_SECONDS)
    left = LSOF_UNTIL[0] - time.monotonic()
    pids = holders_of(run_path(d, r["id"]), left) if left > 0 else None
    if pids == "timed out":
        return " (lsof timed out)"
    return " by PIDs %s" % " ".join(map(str, pids)) if pids else ""


def stale_facts(d, r):
    """What is true of a holder whose wrapper is gone: its group, its own run file, and who holds
    it."""
    group = "has members" if r["pgid"] and group_alive(r["pgid"]) else "has no members"
    ours, held = own_run_file(d, r)
    if not ours:
        lock = "it has no run file of its own"
    elif not held:
        lock = "its run file is not held"
    else:
        lock = "its run file %s is still held%s" % (shown(run_path(d, r["id"])), held_by(d, r))
    return "its wrapper is gone, its command group %s %s, and %s" % (r["pgid"] or "-", group, lock)


def untied_note(d, r):
    return (
        "%s still holds its slots, but no live PID can be tied to it: %s. Once you have looked,"
        " free it with heavy-slot.sh stop --label %s --abandon"
        % (who(r), stale_facts(d, r), r["label"] or "LABEL")
    )


def pid_or_gone(pid, start):
    return str(pid) if tied(pid, start) else "gone" if pid else "-"


def describe(d, r):
    head = "place %d, label %s, weight %d%s%s" % (
        r["id"],
        r["label"] or "-",
        r["weight"],
        ", single " + r["single"] if r["single"] else "",
        ", held back by " + HELD_BY[r["held"]] if r["held"] and r["started"] is None else "",
    )
    wrapper = pid_or_gone(r["wrapper"], r["wrapper_start"])
    if r["started"] is None:
        return "%s, queued %s, wrapper pid %s, command pid -: %s" % (
            head,
            iso(r["queued"]),
            wrapper,
            shown(r["cmd"]),
        )
    stale = ""
    if wrapper == "gone" and tied(r["pgid"], r["cmd_start"]):
        how = "heavy-slot.sh stop --label %s" % r["label"] if r["label"] else "a TERM to its tree"
        stale = "; STALE: %s; command pid %s still runs, so stop it with %s" % (
            stale_facts(d, r),
            r["pgid"],
            how,
        )
    elif wrapper == "gone":
        stale = "; STALE: " + untied_note(d, r)
    return "holder %s, since %s, wrapper pid %s, command pid %s: %s%s" % (
        head,
        iso(r["started"]),
        wrapper,
        pid_or_gone(r["pgid"], r["cmd_start"]),
        shown(r["cmd"]),
        stale,
    )


def status(n_default, label, floors):
    d, runs, nxt = snapshot()
    if label is not None:
        roots = [(r, root_of(r)) for r in runs if r["label"] == label]
        for r, root in roots:
            print(root) if root else say(untied_note(d, r))
        return 3 if any(root is None for _, root in roots) else 0 if roots else 1
    n = runs[0]["n"] if runs else n_default()
    holders = sorted((r for r in runs if r["started"] is not None), key=lambda r: r["started"])
    waiters = sorted((r for r in runs if r["started"] is None), key=lambda r: r["id"])
    previous = held_by_previous_limiter(d)
    free = max(0, n - sum(r["weight"] for r in holders) - previous)
    print(
        "heavy-slot: %d of %d free in %s, %d holding, %d waiting"
        % (free, n, shown(d), len(holders), len(waiters))
    )
    lines = ["runs of the previous limiter hold %d of the slots" % previous] if previous else []
    lines += [describe(d, r) for r in holders]
    lines += ["waiter %d, %s" % (k, describe(d, r)) for k, r in enumerate(waiters, 1)]
    lines.append(floor_line(floors()))
    for line in lines:
        print(line)
    if nxt > SANE_PLACE:
        say(NO_PLACE)
        return 70
    return 0


def remaining(runs):
    keys = {key(r) for r in runs}
    return [r for r in snapshot()[1] if key(r) in keys]


def abandon(d, mine):
    """Frees the slots of STALE holders without a signal, refusing when a wrapper still lives."""
    live = [r for r in mine if tied(r["wrapper"], r["wrapper_start"]) or r["started"] is None]
    if live:
        for r in live:
            say(
                "refused to abandon %s, whose wrapper still runs; stop it without --abandon"
                % who(r)
            )
        return 2
    facts = [
        (r, "abandoned %s and signalled nothing: %s" % (who(r), stale_facts(d, r))) for r in mine
    ]
    with state(d) as data:
        keys = {key(r) for r in mine}
        data["runs"], data["dirty"] = [r for r in data["runs"] if key(r) not in keys], True
        for r, note in facts:
            say(note)
            if own_run_file(d, r)[0]:
                attempt(os.unlink, run_path(d, r["id"]))
    return 0


def stop(label, grace, give_up):
    d, runs, _ = snapshot()
    mine = [r for r in runs if r["label"] == label]
    if not mine:
        say("no live run has the label %s" % label)
        return 1
    if give_up:
        return abandon(d, mine)
    tied_runs = [r for r in mine if root_of(r)]
    stop_tree(lambda: gather(remaining(mine)), lambda: not remaining(mine), grace)
    end = time.monotonic() + 5
    while time.monotonic() < end and remaining(tied_runs):
        time.sleep(0.1)
    left = remaining(tied_runs)
    untied = [r for r in remaining(mine) if r not in left]
    for note in [untied_note(d, r) for r in untied] + [
        "%s still holds its slots after KILL" % who(r) for r in left
    ]:
        say(note)
    return 3 if untied or left else 0
