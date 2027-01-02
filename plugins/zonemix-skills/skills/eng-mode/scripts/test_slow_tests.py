import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class Timings(unittest.TestCase):
    def run_report(self, *records, plan=None, workers=None):
        command = [sys.executable, str(Path(__file__).with_name('slow-tests.py'))]
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        for option, data in (("--expect", plan), ("--worker-results", workers)):
            if data is not None:
                path = Path(directory.name) / (option + ".json")
                if isinstance(data, Path):
                    path = data
                else:
                    path.write_text(json.dumps(data), encoding="utf-8")
                command.extend([option, str(path)])
        return subprocess.run(command, input=''.join(json.dumps(x) + '\n' for x in records),
                              text=True, capture_output=True, timeout=10)

    def sample(self, run, phase='setup', seconds=12):
        return dict(run=run, suite='unit', test='test_db.py::test_query',
                    phase=phase, seconds=seconds, outcome='passed')

    def test_recurring_distinguishes_setup_from_calls(self):
        runs = [self.sample('first'), self.sample('second', seconds=16),
                self.sample('first', 'call', 30), self.sample('third', seconds=0.05)]
        p = self.run_report(*runs)
        self.assertEqual(p.returncode, 0, p.stderr)
        result = json.loads(p.stdout)
        self.assertEqual(result['samples'], 4)
        self.assertEqual(result['slowest'][0]['seconds'], 30)
        self.assertEqual(result['repeat'], [{'suite': 'unit', 'test': 'test_db.py::test_query',
                         'phase': 'setup', 'slow_runs': 2, 'runs': 3, 'median_seconds': 12}])

    def test_missing_or_ambiguous_input_never_yields_a_report(self):
        r = self.sample('first')
        for rows in [[], [r, r], [{}], [dict(r, seconds=-1)], [dict(r, seconds=True)],
                     [dict(r, phase='other')], [dict(r, seconds=float('nan'))],
                     [dict(r, outcome='skipped')], [dict(r, test='')]]:
            with self.subTest(rows=rows):
                p = self.run_report(*rows)
                self.assertEqual(p.returncode, 1, p.stderr)
                self.assertFalse(p.stdout)

    def test_compare_exact_attempts_and_complete_cases(self):
        plan = {"runs": ["first", "second"], "cases": [["unit", "test_db.py::test_query"]]}
        rows = [self.sample(run, phase) for run in plan["runs"]
                for phase in ("setup", "call", "teardown")]
        for name, data, reason in [
            ("missing run", rows[:3], "missing attempt"),
            ("same count, different work", rows[:3] + [dict(r, test="other") for r in rows[3:]], "unexpected case"),
            ("missing on both sides", [r for r in rows if r["phase"] != "call"], "missing call"),
            ("silent teardown", rows[:-1], "missing teardown"),
            ("error after pass", rows[:-1] + [dict(rows[-1], outcome="failed")], "failed teardown"),
            ("skipped body", rows[:4] + [dict(rows[4], outcome="skipped"), rows[5]], "skipped call"),
            ("extra retry", rows + [self.sample("retry")], "unexpected attempt"),
            ("duplicate evidence", rows + [rows[0]], "duplicate phase"),
        ]:
            with self.subTest(name):
                p = self.run_report(*data, plan=plan)
                self.assertEqual(p.returncode, 1, p.stderr)
                self.assertIn(reason, p.stderr)
                self.assertFalse(p.stdout)
        p = self.run_report(*reversed(rows), plan=plan)
        self.assertEqual(p.returncode, 0, p.stderr)
        result = json.loads(p.stdout)
        self.assertEqual(result["checked"], {"attempts": 2, "cases_per_attempt": 1})
        self.assertEqual(result["samples"], 6)

    def test_no_inference_from_invalid_or_incomplete_plan(self):
        case = ["unit", "test_db.py::test_query"]
        rows = [self.sample(run, phase) for run in ("a", "b") for phase in ("setup", "call", "teardown")]
        p = self.run_report(*rows[:3], plan={"runs": ["a"], "cases": [case]})
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertIn("at least 2 distinct attempt IDs", p.stderr)
        self.assertFalse(p.stdout)
        for runs, cases in [(["a", "a", "b"], [case]), (["a", "b"], []),
                            (["a", "b"], [case, case]), (["a", "b"], [case, ["unit", "unseen"]]),
                            ("ab", [case]), (["a", "b"], ["ab"]), (["a", "b"], [["", "test"]])]:
            with self.subTest(runs=runs, cases=cases):
                p = self.run_report(*rows, plan={"runs": runs, "cases": cases})
                self.assertEqual(p.returncode, 1, p.stderr)
                self.assertIn("slow-tests:", p.stderr)
                self.assertFalse(p.stdout)

    def test_failures_and_skips_are_not_performance_samples(self):
        r = self.sample('first')
        p = self.run_report(r, dict(r, run='second', outcome='failed'),
                            dict(r, run='third', outcome='skipped'))
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertEqual(json.loads(p.stdout)['repeat'], [])
        self.assertEqual(json.loads(p.stdout)['excluded'], 2)

    def test_worker_results_match_the_plan_and_partition_each_attempt(self):
        cases = [["unit", "query"], ["web", "query"]]
        plan = dict(runs=["a", "b"], cases=cases)
        rows = [dict(self.sample(run, phase), suite=suite, test=test)
                for run in plan["runs"] for suite, test in cases for phase in ("setup", "call", "teardown")]
        parallel = dict(plan, workers={"a": ["local"], "b": ["x", "y"]})
        serial = dict(run="a", worker="local", cases=cases, runner_exit=0, process_exit=0)
        x = dict(serial, run="b", worker="x", cases=cases[1:])
        y = dict(x, worker="y", cases=cases[:1])
        results = [y, serial, x]
        missing = Path(__file__).parent
        p = self.run_report(*reversed(rows), plan=parallel, workers=results)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertEqual(json.loads(p.stdout)["checked"]["active_workers"], {"a": 1, "b": 2})
        for label, spec, records, reason in [
            ("plan only", parallel, None, "--worker-results"),
            ("results only", plan, results, "supply both workers in the plan and --worker-results FILE"),
            ("bad plan path", missing, results, f"regular JSON file: {str(missing)!r}"),
            ("bad results path", parallel, missing, f"regular JSON file: {str(missing)!r}"),
            ("plan repeats case", dict(parallel, cases=cases * 2), results, "duplicate case in plan"),
            ("worker repeats case", parallel, [serial, x, dict(y, cases=y["cases"]*2)], "duplicate case in b / y"),
            ("no plan", None, results, "--expect"),
            ("wrong attempts", dict(plan, workers={"a": ["x"]}), results, "worker plan"),
            ("duplicate name", dict(plan, workers={"a":["local"], "b":["x", "x"]}), results, "worker plan"),
            ("missing", parallel, results[:-1], "missing worker"),
            ("duplicate", parallel, results + [x], "duplicate worker"),
            ("stale", parallel, [serial, x, dict(y, run="old")], "unexpected worker"),
            ("replacement", parallel, [serial, x, dict(y, worker="z")], "unexpected worker"),
            ("idle", parallel, [serial, dict(x, cases=cases), dict(y, cases=[])], "no cases"),
            ("overlap", parallel, [serial, x, dict(y, cases=x["cases"])], "duplicate case across workers in b / y"),
            ("missing case", parallel, [dict(serial, cases=cases[:1]), x, y], "missing case"),
            ("wrong suite", parallel, [serial, x, dict(y, cases=[["other", "query"]])], "unexpected case"),
            ("pytest failure", parallel, [serial, x, dict(y, runner_exit=1)], "runner_exit"),
            ("late failure", parallel, [serial, x, dict(y, process_exit=7)], "process_exit"),
            ("boolean exit", parallel, [serial, x, dict(y, process_exit=False)], "process_exit"),
        ]:
            with self.subTest(label=label):
                p = self.run_report(*rows, plan=spec, workers=records)
                self.assertEqual(p.returncode, 1, p.stderr)
                self.assertFalse(p.stdout)
                self.assertRegex(p.stderr, r"\Aslow-tests: [^\n]+\n\Z")
                self.assertIn(reason, p.stderr)


if __name__ == '__main__':
    unittest.main()
