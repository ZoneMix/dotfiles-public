"""Test helpers for test-heavy-slot.sh, which drive heavy-slot only through its entry point.

plant STATE_DIR RECORD_JSON...   append records, as given, to the state file under its lock
storm --seed S --runs R --slots N --out DIR [--lose SECONDS:KIND,...] -- HS...
                                 start R runs of mixed weight at once and check the cap, the queue
                                 order and how long a run takes to claim its slots once its turn
                                 came, while the state file or run files are lost on the plan
cmd LOG TAG SECONDS              the command each storm run holds its slot with
lock PATH RECORD READY           put a locked run file holding RECORD at PATH, and hold it
fingerprint ROOT                 print every entry under ROOT with its mode, size, ctime and hash
"""

import contextlib
import fcntl
import hashlib
import json
import os
import random
import re
import subprocess
import sys
import threading
import time

PLACE = re.compile(
    r"^(holder|waiter \d+,) place (\d+), label (\S+), weight (\d+),.*wrapper pid (\d+)"
)


def plant(state_dir, records):
    os.makedirs(state_dir, exist_ok=True)
    with open(state_dir + "/lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            with open(state_dir + "/state.json") as f:
                data = json.load(f)
        except FileNotFoundError:
            data = {"next": 1, "runs": []}
        for text in records:
            record = json.loads(text)
            if isinstance(record, dict) and "id" not in record:
                record["id"], data["next"] = data["next"], data["next"] + 1
            data["runs"].append(record)
        with open(state_dir + "/state.json.plant", "w") as f:
            json.dump(data, f)
        os.replace(state_dir + "/state.json.plant", state_dir + "/state.json")


def snapshot_lines(hs):
    out = subprocess.run(
        hs + ["status"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, universal_newlines=True
    ).stdout
    return [m.groups() for m in map(PLACE.match, out.splitlines()) if m]


def own_record():
    """This run's record, read through the run file its wrapper handed down, which holds the moment
    the run claimed its slots even when a storm has since deleted the file."""
    for fd in range(3, 64):
        with contextlib.suppress(OSError, ValueError):
            r = json.loads(os.pread(fd, 1 << 16, 0).decode())
            if isinstance(r, dict) and r.get("wrapper") == os.getppid():
                return r
    return {}


def append(log, line):
    fd = os.open(log, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    os.write(fd, (line + "\n").encode())
    os.close(fd)


def cmd(log, tag, seconds):
    began, r = time.time(), own_record()
    append(log, "s %s %.6f" % (tag, r.get("started") or began))
    append(log, "q %s %.6f" % (tag, r.get("queued") or began))
    append(log, "p %s %d" % (tag, r.get("id") or 0))
    time.sleep(max(0.0, began + float(seconds) - time.time()))
    append(log, "e %s %.6f" % (tag, time.time()))


def sample(hs, done, out):
    while not done.is_set():
        out.append((time.time(), snapshot_lines(hs)))


def launch(hs, args, seed, out):
    rng = random.Random(seed)
    log, procs, weights = out + "/events", [], {}
    for k in range(args["runs"]):
        tag = "s%d-%d" % (seed, k)
        weights[tag] = rng.choice([1, 1, 1, 2, 2, 3])
        argv = hs + [
            "run",
            "--slots",
            str(args["slots"]),
            "--weight",
            str(weights[tag]),
            "--wait",
            "600",
            "--label",
            tag,
            "--",
            sys.executable,
            __file__,
            "cmd",
            log,
            tag,
            "%.2f" % rng.uniform(0.4, 1.0),
        ]
        with open("%s/%s.out" % (out, tag), "w") as f:
            procs.append(subprocess.Popen(argv, stdout=f, stderr=subprocess.STDOUT))
    return procs, weights


def read_events(out):
    """When each run claimed its slots, when its command ended, when it took its place in the
    queue, and the place."""
    starts, ends, queued, places = {}, {}, {}, {}
    with open(out + "/events") as f:
        for kind, tag, value in (line.split() for line in f):
            {"s": starts, "e": ends, "q": queued, "p": places}[kind][tag] = float(value)
    return starts, ends, queued, {t: int(p) for t, p in places.items()}


def peak_weight(starts, ends, weights):
    points = sorted(
        [(t, weights[g]) for g, t in starts.items()] + [(t, -weights[g]) for g, t in ends.items()],
        key=lambda p: (p[0], p[1]),
    )
    level = peak = 0
    for _, delta in points:
        level += delta
        peak = max(peak, level)
    return peak


def order_breaks(snaps):
    breaks = 0
    for _, lines in snaps:
        holders = [int(p) for kind, p, _, _, _ in lines if kind == "holder"]
        waiters = [int(p) for kind, p, _, _, _ in lines if kind != "holder"]
        breaks += bool(holders and waiters and min(waiters) < max(holders))
    return breaks


def head_waits(starts, ends, queued, places, weights, slots):
    """For each run, how long it took to claim its slots once its turn came: from the latest of
    the moment the last run of the storm took its place, the claims of every run ahead of it, and
    the end that made room for its weight."""
    waits, registered = {}, max(queued.values(), default=0.0)
    for tag, place in places.items():
        ahead = [starts[g] for g, p in places.items() if p < place]
        base = max([registered] + ahead)
        others = [g for g in starts if g != tag]
        for t in sorted([base] + [ends[g] for g in others if base < ends[g] < starts[tag]]):
            used = sum(weights[g] for g in others if starts[g] <= t < ends[g])
            if slots - used >= weights[tag]:
                waits[tag] = max(0.0, starts[tag] - t)
                break
    return waits


def lose(plan):
    """Loses files as a person might, at each "seconds:KIND" step: delete, truncate or object for
    the state file, and runfile for 1 run file picked at random."""
    folder = os.environ["XDG_STATE_HOME"] + "/eng-mode/slots/state"
    path = folder + "/state.json"
    t0 = time.time()
    for step in filter(None, plan.split(",")):
        at, kind = step.split(":")
        time.sleep(max(0.0, t0 + float(at) - time.time()))
        runs = [n for n in os.listdir(folder) if n.endswith(".run")]
        if kind == "runfile" and runs:
            os.unlink(os.path.join(folder, random.choice(runs)))
        elif kind == "delete":
            os.unlink(path)
        elif kind != "runfile":
            with open(path, "w") as f:
                f.write("{}" if kind == "object" else "")


def storm(args, hs):
    out, seed = args["out"], args["seed"]
    os.makedirs(out, exist_ok=True)
    done, snaps = threading.Event(), []
    sampler = threading.Thread(target=sample, args=(hs, done, snaps))
    sampler.start()
    procs, weights = launch(hs, args, seed, out)
    loser = threading.Thread(target=lose, args=(args["lose"],))
    loser.start()
    codes = [p.wait() for p in procs]
    loser.join()
    done.set()
    sampler.join()
    starts, ends, queued, places = read_events(out)
    waits = head_waits(starts, ends, queued, places, weights, args["slots"])
    peak, breaks = peak_weight(starts, ends, weights), order_breaks(snaps)
    worst = max(waits.items(), key=lambda kv: kv[1]) if waits else ("none", 0.0)
    unplaced = [t for t in weights if not places.get(t)]
    print(
        "seed %d: %d runs, %d failed, %d unplaced, peak weight %d of %d,"
        " %d of %d snapshots out of order, longest wait once its turn came %.2f s (%s)"
        % (
            seed,
            len(procs),
            sum(c != 0 for c in codes),
            len(unplaced),
            peak,
            args["slots"],
            breaks,
            len(snaps),
            worst[1],
            worst[0],
        )
    )
    return int(
        bool(
            any(codes)
            or unplaced
            or peak > args["slots"]
            or breaks
            or worst[1] > 2
            or len(snaps) < 20
        )
    )


def parse_storm(argv):
    split = argv.index("--")
    opts = dict(zip(argv[:split:2], argv[1:split:2]))
    args = {
        "seed": int(opts["--seed"]),
        "runs": int(opts["--runs"]),
        "slots": int(opts["--slots"]),
        "out": opts["--out"],
        "lose": opts.get("--lose", ""),
    }
    return args, argv[split + 1 :]


def lock(path, record, ready):
    """Puts a run file holding record at path, locked, in 1 rename, then holds it until killed."""
    with open(path + ".tmp", "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.write(record)
        f.flush()
        os.rename(path + ".tmp", path)
        open(ready, "w").close()
        time.sleep(600)


def fingerprint(root):
    """Every entry under root with its mode, size, change time and, when readable, a hash of its
    bytes, so a test can show a folder was left exactly as it was."""
    for folder, dirs, files in sorted(os.walk(root)):
        for name in sorted(dirs + files):
            path = os.path.join(folder, name)
            st = os.lstat(path)
            digest = "-"
            with contextlib.suppress(OSError):
                with open(path, "rb") as f:
                    digest = hashlib.sha256(f.read()).hexdigest()
            print(path, oct(st.st_mode), st.st_size, st.st_ctime_ns, digest)


def main(argv):
    if argv[0] == "fingerprint":
        fingerprint(argv[1])
        return 0
    if argv[0] == "plant":
        plant(argv[1], argv[2:])
        return 0
    if argv[0] == "lock":
        lock(*argv[1:4])
        return 0
    if argv[0] == "cmd":
        cmd(argv[1], argv[2], argv[3])
        return 0
    return storm(*parse_storm(argv[1:]))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
