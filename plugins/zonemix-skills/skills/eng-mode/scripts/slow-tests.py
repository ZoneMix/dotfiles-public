"""Read private JSONL test phases on stdin and rank slow passes. Not a suite verdict.

Each row: run (unique build attempt), suite, test (stable ID), phase
(setup/call/teardown), seconds, outcome (passed/failed/skipped). Supply all
phases from comparable runs, not just the slowest rows. Keep IDs free of secrets.

For comparisons, pass --expect PLAN with an independent JSON inventory such as
{"runs":["before-1","after-1"],"cases":[["unit","test_query"]]}. Every attempt
must report exactly those cases and 3 passing phases per case. Include platform
or build mode in the suite ID when it changes the work.

For worker comparisons add "workers":{"before-1":["local"],"after-1":["x"]}
to the plan. Pass --worker-results FILE with a JSON list of observed records:
{"run":"after-1","worker":"x","runner_exit":0,"process_exit":0,
 "cases":[["unit","test_query"]]}. List calls executed, not cases collected.
Freeze the worker list before running. Include idle workers and their exits.
An idle worker invalidates the comparison even if it exits 0. Keep the result
and plan a new run with fewer workers or a different split.

The caller verifies report provenance, freshness and parent exit. This check
does not establish test semantics, sampling, cache state or wall time.
"""
import argparse
import heapq
import json
import math
import statistics
import sys
from collections import defaultdict
from pathlib import Path

PHASES = ("setup", "call", "teardown")


def fields(pairs):
    row = dict(pairs)
    if len(row) != len(pairs):
        raise ValueError('duplicate field')
    return row


def valid_id(name):
    return isinstance(name, str) and name.isprintable() and bool(name.strip())


def document(path):
    if not path.is_file() or path.is_symlink():
        raise ValueError(f"expected a regular JSON file: {str(path)!r}")
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=fields)


def case_ids(cases, source):
    if not isinstance(cases, list) or not cases or not all(
            isinstance(pair, list) and len(pair) == 2 and all(map(valid_id, pair)) for pair in cases):
        raise ValueError("expected [suite, test] pairs")
    unique = set(map(tuple, cases))
    if len(unique) != len(cases):
        raise ValueError(f"duplicate case in {source}")
    return unique


def check_workers(workers, runs, cases, results):
    if not isinstance(workers, dict) or workers.keys() != runs:
        raise ValueError("worker plan must cover exactly the planned attempts")
    pending = set()
    for run, names in workers.items():
        if (not isinstance(names, list) or not names or not all(map(valid_id, names))
                or len(set(names)) != len(names)):
            raise ValueError("worker plan needs distinct worker IDs in each attempt")
        pending.update((run, name) for name in names)
    if not isinstance(results, list):
        raise ValueError("expected a list of worker results")
    calls = defaultdict(set)
    for row in results:
        if not isinstance(row, dict) or set(row) != {"run", "worker", "cases", "runner_exit", "process_exit"}:
            raise ValueError("expected run, worker, cases, runner_exit and process_exit")
        run, name = row["run"], row["worker"]
        if not valid_id(run) or not valid_id(name) or name not in workers.get(run, ()):
            raise ValueError("unexpected worker or attempt")
        if (run, name) not in pending:
            raise ValueError("duplicate worker result")
        pending.remove((run, name))
        for key in ("runner_exit", "process_exit"):
            if type(row[key]) is not int or row[key] != 0:
                raise ValueError(f"{key} must be 0 for {run} / {name}")
        if not row["cases"]:
            raise ValueError(f"worker ran no cases: {run} / {name}")
        group = case_ids(row["cases"], f"{run} / {name}")
        if not group <= cases:
            raise ValueError("unexpected case in worker results")
        if not calls[run].isdisjoint(group):
            raise ValueError(f"duplicate case across workers in {run} / {name}")
        calls[run].update(group)
    if pending:
        raise ValueError("missing worker result")
    if any(calls[run] != cases for run in runs):
        raise ValueError("missing case in worker results")
    return {run: len(names) for run, names in workers.items()}


def inventory(path, worker_results=None):
    plan = document(path)
    if not isinstance(plan, dict) or set(plan) not in ({"runs", "cases"}, {"runs", "cases", "workers"}):
        raise ValueError("plan needs runs, cases and optionally workers")
    runs = plan["runs"]
    if (not isinstance(runs, list) or len(runs) < 2 or not all(map(valid_id, runs))
            or len(set(runs)) != len(runs)):
        raise ValueError("plan needs at least 2 distinct attempt IDs")
    runs, cases = set(runs), case_ids(plan["cases"], f"plan {str(path)!r}")
    if ("workers" in plan) != (worker_results is not None):
        raise ValueError("supply both workers in the plan and --worker-results FILE")
    active = None
    if worker_results is not None:
        active = check_workers(plan["workers"], runs, cases, document(worker_results))
    return runs, cases, active


def parse(line):
    row = json.loads(line, object_pairs_hook=fields)
    if not isinstance(row, dict) or set(row) != {
            'run', 'suite', 'test', 'phase', 'seconds', 'outcome'}:
        raise ValueError('expected run, suite, test, phase, seconds and outcome')
    for key in ('run', 'suite', 'test'):
        name = row[key]
        if not valid_id(name):
            raise ValueError('invalid ' + key)
    if row['phase'] not in PHASES:
        raise ValueError('invalid phase')
    if row['outcome'] not in ('passed', 'failed', 'skipped'):
        raise ValueError('invalid outcome')
    elapsed = row['seconds']
    if type(elapsed) not in (float, int) or not 0 <= elapsed < math.inf:
        raise ValueError('invalid duration')
    return row


def check_attempts(plan, times):
    runs, cases, active = plan
    seen = {run for group in times.values() for run in group}
    if seen != runs:
        raise ValueError(f"missing attempt: {min(runs - seen)}")
    for suite, test in sorted(cases):
        for phase in PHASES:
            group = times.get((suite, test, phase), {})
            if len(group) != len(runs):
                missing = min(runs - group.keys())
                raise ValueError(f"missing {phase} in {missing}: {suite} / {test}")
    checked = {"attempts": len(runs), "cases_per_attempt": len(cases)}
    if active is not None:
        checked["active_workers"] = active
    return checked


def rank(stream, threshold, top, plan=None):
    times = defaultdict(dict)
    excluded = 0
    for n, line in enumerate(stream, 1):
        try:
            row = parse(line)
        except (ValueError, RecursionError) as err:
            raise ValueError(f'row {n}: {err}') from err
        key = row['suite'], row['test'], row['phase']
        if row['run'] in times[key]:
            raise ValueError(f'row {n}: duplicate phase in 1 run')
        passed = row['outcome'] == 'passed'
        if plan:
            if row["run"] not in plan[0]:
                raise ValueError(f"row {n}: unexpected attempt")
            if key[:2] not in plan[1]:
                raise ValueError(f"row {n}: unexpected case")
            if not passed:
                outcome, run = row["outcome"], row["run"]
                raise ValueError(f"row {n}: {outcome} {key[2]} in {run}: {key[0]} / {key[1]}")
        times[key][row['run']] = row['seconds'] if passed else None
        excluded += not passed

    checked = check_attempts(plan, times) if plan else None
    repeat = []
    samples = 0
    for (suite, test, phase), group in times.items():
        values = [v for v in group.values() if v is not None]
        samples += len(values)
        count = sum(v >= threshold for v in values)
        if count >= 2:
            repeat.append(dict(suite=suite, test=test, phase=phase, slow_runs=count,
                               runs=len(values), median_seconds=statistics.median(values)))
    if not samples:
        raise ValueError('no passing test phases')
    ranked = ((duration, suite, test, phase, run)
              for (suite, test, phase), group in times.items()
              for run, duration in group.items() if duration is not None)
    slowest = [dict(seconds=t, suite=s, test=i, phase=p, run=r)
               for t, s, i, p, r in heapq.nlargest(top, ranked)]
    repeat.sort(key=lambda r: (-r['median_seconds'], r['suite'], r['test'], r['phase']))
    result = dict(samples=samples, excluded=excluded, slowest=slowest, repeat=repeat)
    if checked:
        result["checked"] = checked
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seconds', type=float, default=10)
    parser.add_argument('--top', type=int, default=20)
    parser.add_argument("--expect", type=Path, metavar="PLAN", help="require all planned attempts, cases and phases")
    parser.add_argument("--worker-results", type=Path, metavar="FILE", help="verify worker calls and final exits")
    args = parser.parse_args()
    if not 0 < args.seconds < math.inf or args.top < 1:
        parser.error('use positive finite limits')
    try:
        if args.worker_results and not args.expect:
            raise ValueError("--worker-results requires --expect PLAN")
        plan = inventory(args.expect, args.worker_results) if args.expect else None
        print(json.dumps(rank(sys.stdin, args.seconds, args.top, plan), allow_nan=False))
    except (ValueError, OSError, OverflowError, RecursionError) as err:
        print(f'slow-tests: {err}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
