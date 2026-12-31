# Whole-suite pruning campaign

Prunes one subsystem's whole test surface in one change set. The authoring gate,
retention bar, candidate evidence and validation in the tests playbook and `audit.md`
apply to every lane. Each step ends on its completion criterion; do not start
the next step early.

## 1. Baseline

Record test and support line counts and every test file's pass/fail state at a
pinned commit. Keep baseline failures in their own list: they are often real
product bugs, not stale tests.

Done when every in-scope test file has a recorded result.

## 2. Lanes and inventory

Split the surface into lanes along production owner boundaries, not file names
(for example: CLI parsing, vSphere calls, guest SSH, rendering, output/UI,
cleanup, harness). Include the harness and stub tests.

Done when every test file belongs to exactly one lane.

## 3. Read-only ledger per lane

One read-only agent per lane reads every assigned test in full, including
tables, plus the production owners, callers and history. Each test declaration
(or table row when rows deserve different marks) gets one mark:

- `R` retain: name the contract and the bug it catches.
- `F` fix: keep the contract, repair the assertion (for example a negative
  that passes when only one of several items is missing).
- `C` consolidate: name the owner that absorbs it (a sibling table case or a
  stronger boundary test).
- `D` delete: name the proof that remains, or why no contract exists.

Judge a test by its assertions, not its name.

Done when every declaration has a mark and an evidence line.

## 4. Layer plan per lane

A second read-only pass looks for a redundant layer: suites replaying the same
helper through a mock around a stronger real-boundary suite. Name the keeper
suite per contract. Prefer the real boundary with a fake network or stub binary
over a mocked collaborator.

Done when each lane names retired files, keepers, assertions to carry over, and
the test-only production seams that removal unlocks.

## 5. Cutover

Edit lane by lane. Serialize changes to shared harness and stub files through
one owner. Remove the test-only seams each lane unlocks. Put durable test
ownership rules, drawn from mistakes actually found, in the project's
`AGENTS.md`.

Done when every lane plan is applied and its keepers pass.

## 6. Preservation review

Independent reviewers compare deleted coverage against the keepers, looking for
contracts that lost their only proof and for new assertions that cannot fail.
For each restored contract, make one deliberate mutation of the production owner
and confirm the keeper goes red, then restore the source byte for byte.

Done when every gap is restored or rejected with evidence, and every restored
contract has a caught mutation.

## 7. Product defects

A baseline failure that survives into a keeper is a bug. Fix it at its owner in
a separate commit, with a control run that reverts the fix and shows the old
behavior. Record unrelated discrepancies as follow-ups.

## 8. Hand off

Report as the tests playbook says, plus baseline and final test/support line counts
(production counted separately), lanes and keepers, preservation gaps with
their mutations, and product defects with control and candidate proof.
