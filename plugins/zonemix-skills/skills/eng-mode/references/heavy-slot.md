# Heavy work takes a slot

Run full test suites, mutation runs, image builds and container stacks through
[heavy-slot.sh](../scripts/heavy-slot.sh), in any clone, since it needs no enrolment. It runs
the command only while it holds W of the machine's N heavy slots and free memory and disk are
above their floors, so sessions queue instead of stacking or filling the machine. Pass
`--single browser` to every script that starts a headless browser, so only 1 runs at a time.

```
heavy-slot.sh run [--slots N] [--weight W] [--wait SECONDS|forever] [--max SECONDS]
                  [--label LABEL] [--single NAME] [--min-free-mem PCT]
                  [--min-free-disk GIB] [--keep-env] -- CMD...
heavy-slot.sh status [--label LABEL]
heavy-slot.sh stop --label LABEL [--grace SECONDS | --abandon]
```

The script runs [heavy_slot.py](../scripts/heavy_slot.py) and the modules beside it with
`/usr/bin/python3`, else `python3` on PATH. Its header is the full contract. In short:

- N is 3. `EM_SLOTS` overrides it and `--slots` overrides both. A run that counts a different N
  than a live run is refused with 64, naming that run.
- W is 1 by default and is fixed at the call. Give a job that needs more of the machine a larger
  `--weight`, such as 2 for a full gate.
- Slots go first come, first served. A run takes its place as it starts, and a waiter that waited
  2 hours stays ahead of a newer one. `--wait` defaults to 1800 s and exits 75 when it runs out,
  and `--wait forever` never does. `--max` stops the whole command tree after that many seconds
  and exits 124.
- The floors are 20 percent free memory (`EM_MIN_FREE_MEM_PCT`, `--min-free-mem`) and 20 GiB
  free disk on the caller's volume (`EM_MIN_FREE_DISK_GIB`, `--min-free-disk`). A floor of 0 is
  off, and a probe that cannot be read in 1 s counts as passing, saying so. `--single NAME` lets
  1 live run with that name run at a time, in queue order, and gives the command
  `EM_SINGLE_HELD=NAME`, which a run without `--single` clears, so a browser launcher can refuse
  to start outside one. A waiter that a floor or its name holds back keeps its place and says why,
  and later runs pass it. When its wait runs out it exits 75, naming what held it back.
- The command runs in its own process group, in the caller's folder and environment, with
  SIGINT and SIGQUIT at their default. `MAKEFLAGS`, `CARGO_BUILD_JOBS`,
  `PYTEST_XDIST_AUTO_NUM_WORKERS` and `GOMAXPROCS` are set to the cores its slots stand for,
  unless `--keep-env` leaves them as the caller set them.
- On the command's exit the wrapper stops what is left of its process group and frees the slots.
  When the wrapper is killed, even with KILL, the slot stays held while the command's group has a
  member or a process still holds the run's current run file. `status` marks such a holder STALE and
  says which of the 2 holds it, and `stop --label LABEL --abandon` frees it without a signal once
  a person has looked.
- A run inside a run (`EM_SLOTS_HELD` set) takes no slot and skips the floors. It starts at once
  unless it names a `--single` its parent does not hold, and then it waits for that name.
- `status` lists the free count, each holder and each waiter in queue order with its single name
  and what holds it back, then the free memory and disk beside the floors, and changes nothing.
  `status --label` prints the root PID of each run with that label, for a caller's own stop
  tool, and `stop --label` stops those runs, TERM deepest first and KILL after `--grace`.

Its exit code is the command's own, or 75 when no slot came free within the wait, 124 when
`--max` ran out, 64 for a usage error, a refused label or a run needing more slots than exist,
70 for a state file that is not a plain file or cannot be read, no place left while a live run
holds place 2^53, or an internal error, 143 on TERM and 130 on INT. On
75, retry later or pass a longer `--wait`. A command that itself exits 75 passes that through too.
The state is 1 JSON file in `${XDG_STATE_HOME:-$HOME/.local/state}/eng-mode/slots/state/`, beside
1 run file per run that holds its own record, and the limiter knows a run only through those 2
files. A state file that is lost, emptied or not a heavy-slot state is rebuilt from the run
files, so moving it aside is safe, and one that cannot be read, such as one at mode 000, makes
`run` and `status` exit 70 until a person moves it aside. While its wrapper lives, a run puts its own run file back within 0.25 seconds
when it goes. A STALE holder cannot, so deleting its run file and the state file makes the
limiter forget it until its command ends. Live runs of the older shell script, in their `slot-N`
folders, count with their weight, but its waiters do not see new runs, so at worst 2N slots are in
use while both kinds run. [test-heavy-slot.sh](../scripts/test-heavy-slot.sh) proves the limit, the
order and the codes.
