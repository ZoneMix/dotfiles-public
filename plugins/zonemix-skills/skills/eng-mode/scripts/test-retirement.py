"""Check a trusted JSON comparison of 2 full test collections. Never run or delete tests.

Supply the change author and a unique run ID for the exact before/after pair.
Read a UTF-8 JSON object from FILE or stdin. Required keys:
  run: the same run ID as on the command line
  collection: "full" (never send filtered collections)
  before, after: nonempty arrays of unique, exact case IDs

For removals, add review with run, reviewer (not author), verdict "PASS" and
cases keyed by exactly the missing IDs. Each case has why, contract and either:
  product_retirement: reference to the decision retiring the contract, or
  keeper: surviving ID, regression: named plant, expected: failure diagnostic.
For keepers, also supply trusted results outside review:
  passed: nonempty array of unique after IDs that passed on the clean run
  failures: object keyed by referenced plant, each with keeper, phase "call",
            outcome "failed" and diagnostic matching expected exactly.
Omit review and failures when unused. All strings are nonempty, printable and
trimmed. The caller authenticates the inputs, identities and run. The reviewer
judges contract equivalence, the diagnostic and product retirement references.
Exit 0 on success, 1 on invalid or insufficient evidence, 2 on CLI misuse.
"""

import argparse
import json
import sys
from pathlib import Path


def unique_object(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj:
            raise ValueError(f"duplicate key {key!r}")
        obj[key] = value
    return obj


def fields(obj, label, required, optional=()):
    if not isinstance(obj, dict):
        raise ValueError(f"{label} must be an object")
    missing = required - obj.keys()
    unknown = obj.keys() - required - set(optional)
    if missing:
        raise ValueError(f"{label} missing fields: {sorted(missing)}")
    if unknown:
        raise ValueError(f"{label} unknown fields: {sorted(unknown)}")


def text(value, label):
    if not isinstance(value, str) or not value or not value.isprintable() or value != value.strip():
        raise ValueError(f"{label} must be a nonempty printable string without outer spaces")
    return value


def ids(values, label):
    if not isinstance(values, list) or not values:
        raise ValueError(f"{label} must be a nonempty array of case IDs")
    seen = set()
    for value in values:
        case = text(value, f"{label} case ID")
        if case in seen:
            raise ValueError(f"{label} duplicate case ID {case!r}")
        seen.add(case)
    return seen


def check_case(case, evidence, after, passed, failures):
    label = f"case {case!r}"
    common = {"why", "contract"}
    retired = isinstance(evidence, dict) and "product_retirement" in evidence
    required = common | ({"product_retirement"} if retired else {"keeper", "regression", "expected"})
    fields(evidence, label, required)
    for key, value in evidence.items():
        text(value, f"{label} {key}")
    if retired:
        return None
    keeper = evidence["keeper"]
    if keeper == case:
        raise ValueError(f"{label} cannot be its own keeper")
    if keeper not in after:
        raise ValueError(f"{label} keeper {keeper!r} is not in after")
    if keeper not in passed:
        raise ValueError(f"{label} keeper {keeper!r} did not pass")
    plant = evidence["regression"]
    if plant not in failures:
        raise ValueError(f"{label} missing failure for {plant!r}")
    failure = failures[plant]
    fields(failure, f"failure {plant!r}", {"keeper", "phase", "outcome", "diagnostic"})
    if failure["phase"] != "call":
        raise ValueError(f"{label} failure phase must be call on {plant!r}")
    if failure["keeper"] != keeper or failure["outcome"] != "failed":
        raise ValueError(f"{label} needs a test failure by {keeper!r} on {plant!r}")
    if failure["diagnostic"] != evidence["expected"]:
        raise ValueError(f"{label} wrong diagnostic on {plant!r}")
    return plant


def check_review(review, author, run, removed):
    fields(review, "review", {"run", "reviewer", "verdict", "cases"})
    if review["run"] != run:
        raise ValueError("stale review: supply a review for the current run")
    if text(review["reviewer"], "reviewer").casefold() == author.casefold():
        raise ValueError("self-approval: the reviewer must differ from the author")
    if review["verdict"] != "PASS":
        raise ValueError("review verdict must be PASS")
    fields(review["cases"], "review cases", removed)
    return review["cases"]


def check(data, author, run):
    text(author, "author")
    text(run, "run")
    fields(data, "input", {"run", "collection", "before", "after"}, {"passed", "failures", "review"})
    if data["run"] != run:
        raise ValueError("stale input: supply results for the current run")
    if data["collection"] != "full":
        raise ValueError("collection must be full, not a subset")
    before = ids(data["before"], "before")
    after = ids(data["after"], "after")
    removed = before - after
    passed = ids(data["passed"], "passed") if "passed" in data else set()
    if passed - after:
        raise ValueError(f"passed IDs not in after: {sorted(passed - after)}")
    failures = data.get("failures", {})
    if not isinstance(failures, dict):
        raise ValueError("failures must be an object")
    used = set()
    if removed:
        if "review" not in data:
            raise ValueError(f"missing review for {sorted(removed)}")
        cases = check_review(data["review"], author, run, removed)
        for case, evidence in cases.items():
            plant = check_case(case, evidence, after, passed, failures)
            if plant is not None:
                used.add(plant)
    elif "review" in data:
        raise ValueError("stale review: no cases were removed")
    if failures.keys() - used:
        raise ValueError(f"stale failures: {sorted(failures.keys() - used)}")
    return f"{len(before)} before, {len(after)} after, {len(removed)} removed"


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("author")
    parser.add_argument("run")
    parser.add_argument("file", nargs="?", type=Path)
    args = parser.parse_args()
    try:
        raw = args.file.read_bytes() if args.file else sys.stdin.buffer.read()
        data = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_object)
        summary = check(data, args.author, args.run)
    except (ValueError, OSError, RecursionError) as error:
        print(f"test-retirement: {error}", file=sys.stderr)
        return 1
    print(f"test-retirement: {summary}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
