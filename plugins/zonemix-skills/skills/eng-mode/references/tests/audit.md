# Audit workflow

Use after the authoring gate in [the tests playbook](../../playbooks/tests.md). Whole-suite campaigns also follow
`campaign.md` in this folder.

## Junk patterns (full checklist)

Reject new matches unless the retention bar below names an independent contract.
Audit existing matches:

- Assertion-free probes, self-comparisons, identity copiers, expected values
  computed by the subject under test.
- Copied inventories, manifests or export lists; exact source, import or string
  greps of the project's own code.
- Private predicate or call-shape tests that duplicate a boundary proof;
  repeated invocations or per-caller replays of one shared helper.
- Test-only exports, globals, wrappers, env switches; production paths that only
  tests call.
- Mocks or stubs that implement the asserted behavior, or pretend two distinct
  APIs behave the same.
- Fixtures supplying results, ordering or callbacks the owner should produce;
  persistence asserted against a path the code never writes.
- Capability flags asserted instead of the promised effect.
- Negative controls passing on an unrelated guard, or on a rejection branch the
  input never reaches.
- Test names promising behavior that inputs and assertions never exercise.
- Real sleeps, timers or retry loops that order events or wait for state. Each
  one is flaky under load and becomes an example the next agent copies. Wait on
  what a real caller sees (output, a file, a row, an exit status), or use a fake
  clock (Go's `testing/synctest`, a framework's fake timers), and fix every copy
  in the suite in the same change, ideally behind a lint that rejects new ones.
  Polling another process at a real boundary is fine once it goes through one
  helper with a deadline. Add a completion event only when production code uses
  it too.
- Stub harnesses (fake `ssh`, `govc`, `security`, `curl` first on `PATH`) that
  still run when a real binary would resolve. The harness refuses to run then,
  since a broken stub once let a test reach a real host.

## Proof rules

- Prove a guard or a planted failure by the exit code of a child run, never by its printed
  report. A plant counts as killed only on the runner's test-failure code, since any other
  non-zero code means a broken run.
- Before a read that can block, assert the kind of thing about to be read, and beside a
  comparison of 2 runs pin 1 absolute fact, such as the exit code.
- A stub that quiets a guard answers only for the names its tests are about, and sends every
  other call on to the guard.
- Run a program through the entry its artifact ships, in a child process with stdout a pipe, and
  keep 1 test that fails when that entry changes.
- A recording made to prove 1 change names that change and the commit that retires it, and is
  deleted once each behaviour it alone holds has an owner test.
- A lookup that a test asserts on, or code decides on, raises on a miss and names the key.
- A test double carries the shapes the real tool leaves and stores, measured once from the real
  tool.

## Retention bar

- Keep independent public API, CLI flag and exit-code, config, protocol,
  storage, security, platform, default, byte-exact output, cross-language
  (for example bash and Go producing the same file), package, release and
  architecture contracts. Keep observable ordering with a credible regression.
- Source inspection is valid only when it is the cheapest independent guard of a
  user-facing key, byte or path, and survives identifier-only refactors.
- Static or slow is not a deletion reason. A baseline failure may be a product
  bug: reproduce it and repair the owner; never delete the test for it.

## Candidate evidence (record before any deletion)

Before editing, read the full test, the production owner, its entry point,
callers, callees, siblings, overlapping proof, CI wiring and history. For each
candidate record:

- Exact name and location, and the failure it can detect.
- Non-test callers of the production or support seam it covers.
- The stronger remaining proof of the same contract, or why none is needed.
- Why it exists (history) and what deleting it unlocks.
- Risk, and the focused command that validates the change.

Missing evidence means no deletion. Prefer a few high-confidence candidates.
Parallel discovery may split along independent owners.

- Delete obsolete seams and dead paths; move retained regressions to the owner;
  consolidate generic contracts into one table-driven test.
- Prefer net-negative production lines. Never add replacement
  implementation-coupled tests, or turn uncertainty into cleanup.

## Validation and handoff

- Run the owner and sibling tests, then the project's full check
  (for example `scripts/check.sh`, `tests/run.sh`, `go vet ./...`,
  `go test -race ./...`, `shellcheck`).
- When removing a source grep or plan assertion, exercise the owning executable
  or its dry-run instead.
- Run `git diff --check` and read `git diff --numstat`.
- Look for support files, stubs and helpers orphaned by removed tests.
- Report causes, removed categories and seams, retained false positives, proof
  and cost, production versus test lines, follow-ups.
- Commit or push only with the user's authority.
