"""Run with python3 -B test_retirement_guard.py. All input is synthetic."""

import json
import subprocess
import sys
import unittest
from pathlib import Path

GUARD = Path(__file__).with_name("test-retirement.py")
FULL = {"run": "run-7", "collection": "full", "before": ["old", "kept"], "after": ["kept", "new"]}
REVIEW = {"run": "run-7", "reviewer": "qa", "verdict": "PASS"}
TRANSFER = {
    "why": "The table covers the old boundary case.", "contract": "Zero is invalid.",
    "keeper": "new", "regression": "allow zero", "expected": "zero did not raise ValueError",
}
FAILURE = {
    "keeper": "new", "phase": "call", "outcome": "failed", "diagnostic": "zero did not raise ValueError",
}
RETIRED = {"why": "The option was removed.", "contract": "Accept CSV.", "product_retirement": "ADR-42"}


def comparison(case=TRANSFER):
    review = dict(REVIEW, cases={"old": case})
    return dict(FULL, passed=["new"], failures={"allow zero": FAILURE}, review=review)


class RetirementGuard(unittest.TestCase):
    def check(self, document, error=None, author="dev", run="run-7"):
        if not isinstance(document, bytes):
            document = json.dumps(document).encode()
        result = subprocess.run(
            [sys.executable, "-I", "-S", "-B", str(GUARD), author, run],
            input=document, capture_output=True, timeout=5,
        )
        diagnostic = result.stderr.decode()
        self.assertEqual(result.returncode, 1 if error else 0, diagnostic)
        if error:
            self.assertIn("test-retirement: ", diagnostic)
            self.assertIn(error, diagnostic)
            self.assertNotIn("Traceback", diagnostic)
        return result.stdout.decode()

    def test_counts_do_not_hide_removals(self):
        self.assertIn("0 removed", self.check(dict(FULL, after=["kept", "new", "old"])))
        self.check(FULL, "old")

    def test_keeper_and_product_retirement(self):
        self.assertIn("1 removed", self.check(comparison()))
        self.assertIn("1 removed", self.check(dict(FULL, review=dict(REVIEW, cases={"old": RETIRED}))))
        both = comparison()
        both["before"] = ["old", "legacy", "kept"]
        self.check(both, "legacy")
        both["review"]["cases"]["legacy"] = RETIRED
        self.assertIn("2 removed", self.check(both))

    def test_review_must_cover_exactly_the_missing_ids(self):
        for extra in ("kept", "new", "unknown"):
            with self.subTest(extra=extra):
                data = comparison()
                data["review"]["cases"][extra] = RETIRED
                self.check(data, extra)
        self.check(dict(comparison(), after=["kept", "old", "new"]), "stale")

    def test_review_is_independent_and_current(self):
        for key, value, error in [
            ("run", "run-6", "stale review"), ("verdict", "FAIL", "PASS"),
            ("reviewer", "DEV", "self-approval"), ("reviewer", "dev", "self-approval"),
            ("reviewer", "  ", "reviewer"), ("reviewer", False, "reviewer"),
        ]:
            with self.subTest(key=key, value=value):
                data = comparison()
                data["review"][key] = value
                self.check(data, error)
        self.check(comparison(), "stale input", run="run-8")

    def test_full_collection_and_unique_ids(self):
        self.check(dict(comparison(), collection="filtered"), "collection must be full")
        for key in ("before", "after", "passed"):
            for bad, error in [
                ([], "must be a nonempty array"), ({"new": True}, "must be a nonempty array"),
                (["new", "new"], "duplicate case ID"), (["new", 7], "case ID"),
                (["new", " "], "case ID"), (["new", "new "], "case ID"),
            ]:
                with self.subTest(key=key, bad=bad):
                    data = comparison()
                    data[key] = bad
                    self.check(data, f"{key} {error}")

    def test_duplicate_fields_cannot_overwrite_a_refusal(self):
        good = json.dumps(comparison())
        for key in ("after", "verdict", "old", "keeper", "diagnostic"):
            with self.subTest(key=key):
                field = json.dumps(key) + ":"
                bad = good.replace(field, field + "null," + field, 1)
                self.check(bad.encode(), f"duplicate key {key!r}")

    def test_keepers_must_survive_and_pass(self):
        self.check(comparison(dict(TRANSFER, keeper="old")), "own keeper")
        for keeper in ("also-removed", "unknown"):
            with self.subTest(keeper=keeper):
                data = comparison(dict(TRANSFER, keeper=keeper))
                data["before"] = ["old", "also-removed", "kept"]
                data["review"]["cases"]["also-removed"] = RETIRED
                self.check(data, f"keeper {keeper!r} is not in after")
        self.check(dict(comparison(), passed=["kept"]), "did not pass")
        self.check(dict(comparison(), passed=["new", "old"]), "not in after")
        no_results = comparison()
        del no_results["passed"]
        self.check(no_results, "did not pass")

    def test_only_the_intended_failure_counts(self):
        for change, error in [
            ({"keeper": "kept"}, "test failure by"), ({"outcome": "error"}, "test failure by"),
            ({"outcome": "passed"}, "test failure by"), ({"outcome": "skipped"}, "test failure by"),
            ({"diagnostic": "unrelated failure"}, "wrong diagnostic"),
            ({"diagnostic": "not zero did not raise ValueError"}, "wrong diagnostic"),
        ]:
            with self.subTest(change=change):
                data = comparison()
                data["failures"]["allow zero"] = dict(FAILURE, **change)
                self.check(data, error)
        self.check(dict(comparison(), failures={}), "missing failure")
        extra = comparison()
        extra["failures"]["unreviewed"] = FAILURE
        self.check(extra, "stale failures")

    def test_only_call_phase_counts(self):
        for phase in ("setup", "teardown", None):
            with self.subTest(phase=phase):
                data = comparison()
                failure = dict(FAILURE, phase=phase)
                if phase is None:
                    del failure["phase"]
                data["failures"]["allow zero"] = failure
                self.check(data, "phase must be call" if phase else "missing fields")

    def test_real_assertion_failure_matches_the_review(self):
        class Boundary(unittest.TestCase):
            minimum = 1

            def test_zero(self):
                if 0 >= self.minimum:
                    self.fail("zero was accepted")

        keeper = Boundary("test_zero")
        clean = keeper.run()
        self.assertTrue(clean.wasSuccessful())
        keeper.minimum = 0
        broken = keeper.run()
        self.assertEqual(len(broken.failures), 1)
        failed, trace = broken.failures[0]
        diagnostic = trace.splitlines()[-1]
        data = comparison(dict(TRANSFER, keeper=keeper.id(), expected="AssertionError: zero was accepted"))
        data["after"] = ["kept", keeper.id()]
        data["passed"] = [keeper.id()]
        data["failures"]["allow zero"] = dict(FAILURE, keeper=failed.id(), diagnostic=diagnostic)
        self.check(data)

    def test_retirements_are_exclusive_and_require_evidence(self):
        self.check(comparison(dict(TRANSFER, product_retirement="ADR-42")), "unknown fields")
        for key in ("why", "contract", "keeper", "regression", "expected", "product_retirement"):
            with self.subTest(key=key):
                case = dict(RETIRED if key == "product_retirement" else TRANSFER)
                case[key] = " "
                self.check(comparison(case), f"{key} must be")
        self.check(comparison({"why": "obsolete", "contract": "CSV"}), "missing fields")
        self.check(comparison(dict(RETIRED, product_retirement=True)), "product_retirement must be")

    def test_bad_inputs_fail_closed(self):
        self.check(b"{", "Expecting")
        self.check(b"\xff", "decode")
        self.check([], "input must be an object")
        self.check(dict(comparison(), approved=True), "unknown fields")
        self.check(dict(comparison(), review=False), "review must be an object")
        self.check(dict(comparison(), failures=[]), "failures must be an object")
        self.check(comparison(None), "must be an object")
        self.check(comparison(), "author must be", author="")


if __name__ == "__main__":
    unittest.main()
