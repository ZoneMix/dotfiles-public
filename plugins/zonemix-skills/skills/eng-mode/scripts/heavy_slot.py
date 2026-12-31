"""heavy-slot: the machine-wide limiter for heavy commands. heavy-slot.sh beside it holds the
contract. This entry file parses every command's arguments, runs the run command, and starts CMD.
"""

import contextlib
import errno
import os
import re
import signal
import sys
import time
from types import SimpleNamespace

from heavy_slot_proc import STOPS, proc, started_at, stop_own
from heavy_slot_queue import POLL, reassert, register, wait_turn
from heavy_slot_report import status, stop
from heavy_slot_record import LABEL, Exit, say, shown
from heavy_slot_store import keep, remove_own, state, state_dir

LABEL_RULE = (
    "%s must be 1 to 64 ASCII letters, digits and . _ - : @ +, starting with a letter or digit"
)
DIGITS = re.compile(r"[0-9]{1,10}\Z")
GRACE = 10
LEFTOVER_GRACE = 1
JOB_VARS = ("CARGO_BUILD_JOBS", "PYTEST_XDIST_AUTO_NUM_WORKERS", "GOMAXPROCS")
USAGE = (
    "usage: heavy-slot.sh run [--slots N] [--weight W] [--wait SECONDS|forever] [--max SECONDS]"
    " [--label LABEL] [--single NAME] [--min-free-mem PCT] [--min-free-disk GIB] [--keep-env]"
    " -- CMD...\n       heavy-slot.sh status [--label LABEL]\n"
    "       heavy-slot.sh stop --label LABEL [--grace SECONDS | --abandon]"
)


def usage(message):
    raise Exit(64, "%s\n%s" % (message, USAGE))


def number(name, text, low, high=10**9):
    ok = DIGITS.match(text or "") and low <= int(text) <= high
    return (
        int(text)
        if ok
        else usage("%s must be a whole number from %d to %d, not %r" % (name, low, high, text))
    )


def check_label(text, flag="--label"):
    return text if LABEL.match(text) else usage(LABEL_RULE % flag)


def floors(opts):
    """The memory floor in percent and the disk floor in GiB: the flag, else the variable, else
    the default."""
    return tuple(
        number(
            flag if flag in opts else var, opts.get(flag) or os.environ.get(var) or default, 0, high
        )
        for flag, var, default, high in (
            ("--min-free-mem", "EM_MIN_FREE_MEM_PCT", "20", 100),
            ("--min-free-disk", "EM_MIN_FREE_DISK_GIB", "20", 10**9),
        )
    )


def launch(argv, env, keep_fd=None):
    for sig in (signal.SIGINT, signal.SIGQUIT, signal.SIGPIPE, signal.SIGXFSZ):
        signal.signal(sig, signal.SIG_DFL)
    if keep_fd is not None:
        os.set_inheritable(keep_fd, True)
    try:
        os.execvpe(argv[0], argv, env)
    except OSError as e:
        say("cannot run %s: %s" % (shown(argv[0]), e.strerror))
        os._exit(127 if e.errno == errno.ENOENT else 126)


def spawn(run, argv):
    """Forks CMD into its own group and records it before CMD may exec, so no moment of it goes
    uncounted."""
    rd, go = os.pipe()
    pid = os.fork()
    if pid == 0:
        try:
            os.close(go)
            if os.isatty(0):
                os.dup2(os.open(os.devnull, os.O_RDONLY), 0)
            if os.read(rd, 1) == b"g":
                launch(argv, run.env, run.fd)
        finally:
            os._exit(126)
    os.close(rd)
    try:
        os.setpgid(pid, pid)
        with state(run.dir) as data:
            keep(run, dict(run.record, pgid=pid, cmd_start=started_at(pid)))
            others = [r for r in data["runs"] if (r["id"], r["wrapper"]) != (run.id, os.getpid())]
            data["runs"], data["dirty"] = others + [dict(run.record)], True
        os.write(go, b"g")
    finally:
        os.close(go)
    return pid


def hold(run, argv):
    """Waits for CMD, putting back this run's own run file at each poll, and stops CMD's tree on a
    signal or at --max."""
    pid, end, tick = spawn(run, argv), run.max and time.monotonic() + run.max, 0
    while not (STOPS or end and time.monotonic() >= end):
        if proc(pid) is None or proc(pid)[1]:
            return stop_own(pid, run.record["cmd_start"], LEFTOVER_GRACE)
        tick += 1
        if tick % 5 == 0:
            with contextlib.suppress(Exit, OSError):
                reassert(run)
        time.sleep(POLL / 5)
    stop_own(pid, run.record["cmd_start"], GRACE)
    return 128 + STOPS[0] if STOPS else 124


def parse(args, valued, flags=(), command=False):
    opts = {}
    while args and not (command and args[0] == "--"):
        a = args.pop(0)
        if a in valued and args or a in flags:
            opts[a] = args.pop(0) if a in valued else True
        else:
            usage(
                "unknown option or missing value %r%s"
                % (shown(a), "; put the command after --" if command else "")
            )
    if command and len(args) < 2:
        usage("no command given; put it after --")
    return opts, args[1:]


def slots(opts):
    text = opts.get("--slots") or os.environ.get("EM_SLOTS") or "3"
    return number("--slots" if "--slots" in opts else "EM_SLOTS", text, 1, 1000)


def settle(opts, argv, inner):
    """The run the call asks for. An inner run takes no slot, skips the floors and keeps the
    parent's environment but for EM_SINGLE_HELD."""
    run = SimpleNamespace(
        n=slots(opts),
        w=0 if inner else number("--weight", opts.get("--weight", "1"), 1, 1000),
        id=None,
        fd=None,
        record=None,
        cmd=" ".join(argv)[:200],
        wait=opts.get("--wait", "1800"),
    )
    if run.w > run.n:
        usage(
            "this run needs %d slots, but only %d exist (--slots, EM_SLOTS or 3); lower --weight"
            % (run.w, run.n)
        )
    run.wait = None if run.wait == "forever" else number("--wait", run.wait, 0)
    run.max = number("--max", opts["--max"], 1) if "--max" in opts else None
    run.label = check_label(opts["--label"]) if "--label" in opts else None
    run.single = check_label(opts["--single"], "--single") if "--single" in opts else None
    run.floors = (0, 0) if inner else floors(opts)
    run.env = dict(os.environ, EM_SINGLE_HELD=run.single or "")
    if inner:
        return run
    run.env["EM_SLOTS_HELD"] = str(run.w)
    if not run.single:
        del run.env["EM_SINGLE_HELD"]
    cores = str(max(1, run.w * (os.cpu_count() or 1) // run.n))
    run.env.update(
        {} if "--keep-env" in opts else dict(dict.fromkeys(JOB_VARS, cores), MAKEFLAGS="-j" + cores)
    )
    return run


def leave(run):
    """Removes this run's own record and, under the same lock, its own run file, so no writer can
    read the file back in between, and nothing a later run made. The file goes even when the state
    cannot be used."""
    with contextlib.suppress(Exit, OSError), state(run.dir) as data:
        data["runs"] = [
            r for r in data["runs"] if not (r["id"] == run.id and r["wrapper"] == os.getpid())
        ]
        data["dirty"] = True
        remove_own(run)
    remove_own(run)


def cmd_run(args):
    valued = ("--slots", "--weight", "--wait", "--max", "--label", "--single")
    opts, argv = parse(
        args, valued + ("--min-free-mem", "--min-free-disk"), ("--keep-env",), True
    )
    inner = bool(os.environ.get("EM_SLOTS_HELD"))
    if inner and opts.get("--single") in (None, os.environ.get("EM_SINGLE_HELD")):
        say(
            "already inside a run (EM_SLOTS_HELD is set), so this runs at once on its slot,"
            " with no new slot"
        )
        launch(argv, dict(os.environ))
    run = settle(opts, argv, inner)
    run.dir = state_dir(True)[0]
    try:
        register(run)
        wait_turn(run)
        return hold(run, argv)
    finally:
        if run.fd is not None:
            leave(run)


def cmd_status(args):
    label = parse(args, ("--label",))[0].get("--label")
    return status(lambda: slots({}), label, lambda: floors({}))


def cmd_stop(args):
    opts = parse(args, ("--label", "--grace"), ("--abandon",))[0]
    label = check_label(opts["--label"]) if "--label" in opts else usage("stop needs --label LABEL")
    if "--abandon" in opts and "--grace" in opts:
        usage("stop takes --grace or --abandon, not both")
    return stop(label, number("--grace", opts.get("--grace", str(GRACE)), 0), "--abandon" in opts)


def main(argv):
    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, lambda s, _: STOPS.append(s))
    signal.signal(signal.SIGCHLD, signal.SIG_DFL)
    try:
        verb = {"run": cmd_run, "status": cmd_status, "stop": cmd_stop}.get(argv[0] if argv else "")
        return verb(argv[1:]) if verb else usage("unknown verb %r" % shown(argv[0] if argv else ""))
    except Exit as e:
        say(e.args[1]) if e.args[1:] else None
        return e.args[0]
    except OSError as e:
        say("a system call failed: %s" % shown(str(e)))
        return 70
    except Exception as e:
        say("internal error, %s: %s" % (type(e).__name__, shown(str(e))))
        return 70


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
