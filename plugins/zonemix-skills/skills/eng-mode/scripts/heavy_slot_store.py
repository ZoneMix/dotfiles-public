"""The heavy-slot store: the state file and its lock, each run's own run file, and rebuilding the
state from the run files when the state file is lost.
"""

import contextlib
import errno
import fcntl
import json
import os
import re
import stat

from heavy_slot_proc import attempt, group_alive, proc, tied
from heavy_slot_record import SANE_PLACE, broken, clean, fits, key, say, shown, stored

RUN_FILE = re.compile(r"([0-9]{1,16})\.run\Z")
MISSING = "the state file was missing"
NOTED = set()


def open_plain(path, flags):
    fd = os.open(path, flags | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    if stat.S_ISREG(os.fstat(fd).st_mode):
        return fd
    os.close(fd)
    raise OSError(errno.EINVAL, "not a plain file")


def state_dir(create):
    d = os.path.join(
        os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
        "eng-mode/slots/state",
    )
    attempt(os.makedirs, d, 0o700) if create else None
    st = attempt(os.lstat, d)
    if st is not None and not stat.S_ISDIR(st.st_mode) or st is None and create:
        raise broken("the state folder %s is not a plain folder" % d)
    return d, st is not None


def run_path(d, place):
    return "%s/%d.run" % (d, place)


def read_json(path, limit):
    """The JSON in the plain file at path, None when it is missing or not JSON, and 70 when it is
    not a plain file."""
    try:
        fd = open_plain(path, os.O_RDONLY)
    except FileNotFoundError:
        return None
    except OSError as e:
        raise broken("%s cannot be read as a plain file (%s)" % (shown(path), e.strerror))
    with os.fdopen(fd, "rb") as f:
        raw = f.read(limit)
    with contextlib.suppress(ValueError, RecursionError):
        return json.loads(raw.decode("utf-8"))
    return None


def run_file(d, place):
    """The valid record in the plain run file at place, or None, and whether its lock is held."""
    try:
        fd = open_plain(run_path(d, place), os.O_RDONLY)
    except OSError:
        return None, False
    with os.fdopen(fd, "rb") as f:
        try:
            fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
            held = False
        except BlockingIOError:
            held = True
        raw = f.read(1 << 16)
    with contextlib.suppress(ValueError, RecursionError):
        return clean(json.loads(raw.decode("utf-8"))), held
    return None, held


def own_run_file(d, r):
    """Whether the run file at the run's place holds this very run's record, and whether that
    file's lock is held. A file another run made at the same place is not this run's."""
    record, held = run_file(d, r["id"])
    ours = record is not None and key(record) == key(r)
    return ours, ours and held


def alive(d, r, held=None):
    """A run lives while its wrapper lives or its own run file's lock is held, or, for a holder,
    while its command group has a member and the group leader's PID has no other start time."""
    if tied(r["wrapper"], r["wrapper_start"]):
        return True
    if held is None:
        held = own_run_file(d, r)[1]
    if held:
        return True
    if r["started"] is None or r["pgid"] is None or not group_alive(r["pgid"]):
        return False
    leader = proc(r["pgid"])
    return leader is None or leader[0] == r["cmd_start"]


def not_ours(name):
    """Something named like a run file that is not a plain file: left alone, and said once."""
    if name not in NOTED:
        NOTED.add(name)
        say("left alone %s, which is named like a run file but is not a plain file" % shown(name))


def live_run_files(d, tidy):
    """The record of every live run file by its place. When tidy is set, under the exclusive lock,
    every other run file, dead or holding no valid record, is removed, saying so."""
    live, dead = {}, []
    for name in sorted(os.listdir(d)):
        match = RUN_FILE.match(name)
        place = int(match.group(1)) if match else 0
        st = attempt(os.lstat, "%s/%s" % (d, name)) if 0 < place <= SANE_PLACE else None
        if st is None:
            continue
        if not stat.S_ISREG(st.st_mode):
            not_ours(name)
            continue
        r, held = run_file(d, place)
        if r is not None and r["id"] == place and alive(d, r, held):
            live[place] = r
        else:
            dead.append(name)
    if tidy and dead:
        for name in dead:
            attempt(os.unlink, "%s/%s" % (d, name))
        say(
            "removed %d run files with no live run or no valid record: %s"
            % (len(dead), " ".join(dead))
        )
    return live


def parsed(d):
    """The state file's content with its broken records dropped, or None and why it is unusable."""
    data = read_json(d + "/state.json", 1 << 22)
    if data is None:
        return None, "the state file was empty or not JSON" if os.path.lexists(
            d + "/state.json"
        ) else MISSING
    if not (isinstance(data, dict) and isinstance(data.get("runs"), list)):
        return None, "the state file did not hold a heavy-slot state"
    if not fits(data.get("next"), int, 1, SANE_PLACE + 1, False):
        return None, "the state file's place counter was not a whole number from 1 to 2^53+1"
    runs = [r for r in map(clean, data["runs"]) if r is not None and r["id"] < data["next"]]
    runs = list({key(r): r for r in runs[::-1]}.values())
    if len(runs) < len(data["runs"]):
        say("dropped %d broken records from the state" % (len(data["runs"]) - len(runs)))
    return {"next": data["next"], "runs": runs, "dirty": len(runs) < len(data["runs"])}, ""


def merged(data, live):
    """The state's runs, with each live run file's record in place of the state's own for the same
    run, and each live run the state lacks added. A run's own file decides its phase."""
    runs, added = {}, 0
    for r in data["runs"]:
        f = live.get(r["id"])
        runs[key(r)] = f if f is not None and key(f) == key(r) else r
    for r in live.values():
        if key(r) not in runs:
            runs[key(r)], added = r, added + 1
    return list(runs.values()), added


def load(d, rebuild=True, tidy=False):
    """The state, read against the run files when rebuild is set. Without it, the run files are not
    read and a lost state reads as empty."""
    data, why = parsed(d)
    return reconciled(d, data, why, tidy) if rebuild else data or empty()


def empty():
    return {"next": 1, "runs": [], "dirty": True, "live": set()}


def reconciled(d, data, why, tidy):
    """The state read against the run files, so a lost, emptied or older state file never hides a
    live run. Its live field holds the keys of the runs whose live run file was just read."""
    live = live_run_files(d, tidy)
    if data is None and (live or why != MISSING):
        say("rebuilt the state in %s from %d live run files, since %s" % (shown(d), len(live), why))
    data = data or empty()
    runs, added = merged(data, live)
    if added:
        say("put back %d live runs that the state file lacked" % added)
    top = max(live, default=0) + 1
    nxt = top if data["next"] > SANE_PLACE else max(data["next"], top)
    changed = added or runs != data["runs"] or nxt != data["next"]
    return {
        "next": nxt,
        "runs": runs,
        "dirty": bool(data["dirty"] or changed),
        "live": {key(r) for r in live.values()},
    }


def known_alive(d, data, r):
    return key(r) in data["live"] or alive(d, r)


@contextlib.contextmanager
def locked(d, write):
    """The state lock, exclusive when write is set. A missing state folder or lock file, which only
    a reader can meet, is no lock."""
    try:
        fd = open_plain(d + "/lock", os.O_RDWR | os.O_CREAT if write else os.O_RDONLY)
    except FileNotFoundError:
        fd = None
    except OSError as e:
        raise broken("the lock file %s/lock cannot be used (%s)" % (shown(d), e.strerror))
    try:
        if fd is not None:
            fcntl.flock(fd, fcntl.LOCK_EX if write else fcntl.LOCK_SH)
        yield
    finally:
        attempt(os.close, fd) if fd is not None else None


@contextlib.contextmanager
def state(d):
    """The state under the exclusive lock, with dead and stray run files removed, and saved by temp
    file and rename on leaving when it changed."""
    with locked(d, True):
        data = load(d, tidy=True)
        yield data
        if data["dirty"]:
            tmp = "%s/state.json.%d" % (d, os.getpid())
            with os.fdopen(open_plain(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC), "w") as f:
                json.dump({"next": data["next"], "runs": list(map(stored, data["runs"]))}, f)
            os.replace(tmp, d + "/state.json")


def seen(d):
    """The state as a reader sees it: the state file read under the shared lock, then read against
    the run files after the lock is let go, so a reader never holds up a writer for long."""
    with locked(d, False):
        data, why = parsed(d)
    return reconciled(d, data, why, False)


def keep(run, record):
    """Writes the run's own record into its run file, under the state lock, and remembers it."""
    run.record = dict(record)
    os.ftruncate(run.fd, 0)
    os.pwrite(run.fd, json.dumps(stored(record)).encode(), 0)


def own_file(run):
    """True while the run file at this run's place is the very file this run made and holds open."""
    mine, now = os.fstat(run.fd), attempt(os.lstat, run_path(run.dir, run.id))
    return now is not None and (now.st_dev, now.st_ino) == (mine.st_dev, mine.st_ino)


def remove_own(run):
    """Removes the run file only while it is the very file this run made and holds open."""
    if own_file(run):
        attempt(os.unlink, run_path(run.dir, run.id))
