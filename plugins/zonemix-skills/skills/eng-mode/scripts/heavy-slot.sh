#!/usr/bin/env bash
# heavy-slot.sh: run a heavy command only while it holds W of the machine's N heavy slots, so the
# sessions sharing one machine queue their test suites, builds and containers instead of stacking.
# Usage: heavy-slot.sh run [--slots N] [--weight W] [--wait SECONDS|forever] [--max SECONDS]
#                          [--label LABEL] [--single NAME] [--min-free-mem PCT]
#                          [--min-free-disk GIB] [--keep-env] -- CMD...
#        heavy-slot.sh status [--label LABEL]
#        heavy-slot.sh stop --label LABEL [--grace SECONDS | --abandon]
# N is 1 machine-wide number, 3 unless EM_SLOTS or --slots (which wins) says otherwise. A run whose N
# differs from a live run's is refused, naming that run. W defaults to 1 and is fixed at the call.
# Slots go first come, first served: a run takes its place in the queue as it starts, and starts CMD
# only when every earlier live waiter has started or gone and W fits in the free slots, so a waiter
# that waited 2 hours stays ahead of a newer one. --wait defaults to 1800 seconds and exits 75 when it
# runs out, and --wait forever never does. --max stops CMD's tree once it has run that long and exits
# 124. --label records LABEL with the run: 1 to 64 ASCII letters, digits and . _ - : @ +, starting
# with a letter or digit.
# --single NAME, which follows the label rule, lets at most 1 live run with that NAME run on the
# machine: a second run with it waits until the first ends, whatever slots are free, and the runs
# waiting for 1 NAME get it in the order they queued. Every script that starts a headless browser
# passes --single browser. CMD gets EM_SINGLE_HELD=NAME, and a run without --single takes
# EM_SINGLE_HELD out of CMD's environment, so a launcher can refuse to start outside its --single
# run.
# A run also starts CMD only while both floors pass. Free memory, as a percent of the machine's, is
# memory_pressure's System-wide memory free percentage on macOS and MemAvailable over MemTotal on
# Linux, and must be at least --min-free-mem PCT, else EM_MIN_FREE_MEM_PCT, else 20, and at most
# 100. Free disk, in GiB on the volume that holds the caller's folder, must be at least
# --min-free-disk GIB, else EM_MIN_FREE_DISK_GIB, else 20. A floor of 0 turns its check off, and
# its probe is not read. A probe that cannot be read, or a memory_pressure that has not answered in
# 1 second, says so once on stderr, naming the probe, and counts as passing. A waiter reuses each
# reading for 2 seconds from the start of its probe, so a hung memory_pressure costs a waiting run
# at most 1 second in every 2.
# A waiter that a floor or its --single name holds back keeps its place and its --wait clock, and is
# marked held back in the state. Later runs pass it while a floor holds it back or a live run holds
# its name, since it could not use the slots, so it holds no run behind it for more than 2 seconds,
# and it is first in line again once nothing holds it back. A run never starts before an earlier
# waiter with its --single name that no floor holds back and whose slots are free for it now.
# A waiter writes 1 line on stderr when it first waits and each time what holds it back changes,
# naming the floor with the value read and the floor's number, or the run that holds the name or
# waits ahead for it, and says the same floor again with a new value at most once a minute.
# When its wait runs out while held back it exits 75, naming what held it back at the end, and says
# nothing ran.
# CMD runs in its own process group, in the caller's folder, with the caller's environment plus
# EM_SLOTS_HELD=W, and with SIGINT and SIGQUIT at their default even when the caller ignores them.
# Unless --keep-env is given, MAKEFLAGS=-j<cores>, CARGO_BUILD_JOBS, PYTEST_XDIST_AUTO_NUM_WORKERS and
# GOMAXPROCS are set to W/N of the CPU count, at least 1. When stdin is a terminal CMD reads /dev/null.
# CMD's exit status passes through, and a CMD killed by signal S gives 128+S.
# EM_SLOTS_HELD is how a run marks its inner runs. An inner run takes no slot and skips the floors.
# Without --single, or with the NAME its parent's EM_SINGLE_HELD holds, it runs CMD at once on the
# parent's slot, in place of the wrapper and so with its PID and the caller's stdin, never queues,
# and ignores --wait, --max and --label. With any other --single NAME it is a run of weight 0: it
# waits for NAME like any other run, on the --wait clock, holds NAME while CMD runs and frees it
# when CMD ends, so a browser script started inside another heavy run cannot get round the cap. Its
# CMD gets the caller's environment with EM_SINGLE_HELD=NAME. 2 runs that each hold a name and each
# start an inner run asking for the other's name wait on each other until an inner --wait runs out,
# and never end under --wait forever, so give every inner --single run a finite --wait.
# While the wrapper lives, the slot is held until CMD exits. Then the wrapper stops what is left of
# CMD's group, with KILL 1 second after TERM, and frees the slots, so a descendant that left the
# group keeps running outside the count. If the wrapper dies, even by KILL, the slot stays held while
# any process still holds the run's current run file, which CMD inherits as it starts, or while CMD's
# process group has a member, and it frees within 2 seconds of the last one ending. A group whose leader is gone counts
# as live whatever its members are, so a group ID strangers took over keeps the slot held. A
# descendant that both leaves the group and closes its inherited files is not counted. TERM or INT to
# the wrapper, or --max running out, stops the tree as stop does, with a 10 second grace that a second
# TERM or INT cuts short, frees the slots and exits 128+signal, or 124 for --max. A waiter that ends,
# times out or is killed loses its place at once, and holds no run behind it for more than 2 seconds.
# status changes nothing. It prints the free count, then each holder and each waiter in queue order
# with its place, label, weight, single name, what holds a waiter back, start or queue time in UTC,
# how long, and wrapper and command PID, each printed only while its start time matches the run's
# record, as gone otherwise and as a hyphen before CMD has started. It marks STALE a holder whose
# wrapper is gone, and says whether its command group has members and whether it has a run file of
# its own and that file is held, naming the PIDs that hold it when lsof is on PATH and answers
# within 2 seconds in all, counted from lsof's first use, and saying lsof timed out only when lsof
# ran out of that time. Every text it prints is printable ASCII, with other bytes escaped. Its last
# line gives the free memory and the free disk of its own folder as read now, beside the floors
# EM_MIN_FREE_MEM_PCT and EM_MIN_FREE_DISK_GIB give, or the defaults. status --label LABEL prints,
# 1 per line, the root PID of each live run with exactly that label: the wrapper while it lives,
# else CMD's root.
# stop --label LABEL stops every run with that label: a waiter gives up its place, and a holder's tree
# gets TERM, deepest first, then KILL after --grace seconds (default 10) to what is tied to the run
# then, so a child born during the grace gets it too. It signals a PID only when its start time,
# checked at the moment of each signal, still ties it to the run, and never a whole process group.
# stop --label LABEL --abandon frees the slots of each STALE holder with that label and removes its
# run file only when that file holds its own record, and signals nothing, for a person who has
# looked at it. It refuses, and frees nothing, when any of those runs still has its wrapper.
# State is 1 JSON file under ${XDG_STATE_HOME:-$HOME/.local/state}/eng-mode/slots/state, changed only
# under a file lock, and each run also keeps its own record in its own run file there.
# The limiter knows a run only through its run file and the state file. A run's own file decides its
# phase when the state file disagrees, and a state file that is missing, empty or not a heavy-slot
# state is rebuilt from the records in the live runs' files, so moving the state file aside is safe.
# No command here deletes a live run's file. While its wrapper lives, a run checks its run file every
# 0.25 seconds, or every 1.25 for a waiter whose memory_pressure hangs, and when the file is gone it
# makes it again and puts its record back in the state: at its own place while no file has that
# name, else at a new place at the end of the queue. So when a live run's file and the state file
# are both deleted between 2 of its checks, a run that starts before the next check may run beside
# it until 1 of them ends, and every run that starts after that check sees it.
# A STALE holder has no wrapper left to do that, so deleting its run file and the state file makes
# the limiter forget it until its command ends. Once a wrapper has made a new run file, CMD holds
# only the old one, so if that wrapper then dies, its slot rests on CMD's process group alone. A run
# file with no live run or no valid record is removed, saying so, and anything else named like a run
# file is left alone, saying so once. A record with any field of the wrong type or range is dropped,
# saying so, but a held-back kind it does not know reads as none, so a later version can add kinds.
# An inner run's record is written with weight 1 and marked inner, which counts as no slot, so the
# version before, which drops a weight of 0, keeps it and counts it as 1 slot.
# Places run from 1 to 2^53 and no place past 2^53 is ever handed out: a counter past it is rebuilt
# from the live runs, and while a live run holds place 2^53, run and status exit 70, saying so.
# A state file, lock file or folder that is not a plain file or folder, or that cannot be read,
# stops every run and status with 70 until a person moves it aside.
# Runs of the previous heavy-slot.sh, which keep slot-N folders beside that folder, count with their
# weight while they live by that limiter's own rule: the wrapper PID with the start time ps printed
# for it, or a member of the recorded command group. A folder with no live owner is not counted, and
# nothing of theirs is changed or signalled. status shows them in 1 line. A waiting run of the
# previous limiter does not see the new runs, so while both kinds run, at worst 2N slots are in use.
# Exit codes of run: CMD's own, so a CMD that itself exits 75 passes 75 through. 75 when no slot came
# free in time or a floor or --single name held the run back until its wait ran out, and 124 when
# --max ran out. 64 for a usage error, a refused label or single name, a floor that is not a whole
# number or a memory floor above 100, a weight of 0 or above N, or an N that differs from a live
# run's. 70 for an unusable state file, no place left while a live run holds place 2^53, or an
# internal error, and status exits 70 for the same state. 126 or 127 when CMD cannot run, and
# 128+signal on TERM or INT. status --label and stop exit 1 when no live run has the label, and 3
# when a run still holds its slot but no PID can be tied to it, which is then named on stderr and
# never signalled, and which stop --abandon can free. stop --abandon exits 0 once it freed the
# runs, and 2 when it refused.
# Runs heavy_slot.py beside it with /usr/bin/python3, else python3 on PATH, else exits 1.
set -euo pipefail
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2> /dev/null || printf '%s' "${BASH_SOURCE[0]}")")"
py=/usr/bin/python3
[[ -x "$py" ]] || py="$(command -v python3 || true)"
if [[ -z "$py" ]]; then
  printf 'heavy-slot: no /usr/bin/python3 and no python3 on PATH, so nothing ran; install Python 3.9 or later\n' >&2
  exit 1
fi
exec "$py" "$here/heavy_slot.py" "$@"
