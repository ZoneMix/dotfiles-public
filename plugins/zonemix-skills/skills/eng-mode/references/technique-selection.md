# Technique selection

Which technique to reach for, by the failure you are trying to stop. Name the failure first, find
its row, start with the cheapest step, and prove the check can fail before you trust it. The
rungs are the ones in [determinism.md](determinism.md), and the tool per language is in
[toolchains.md](toolchains.md).

## Failure to technique

Each row reads left to right from the strongest rung. Take the first cell that fits, and add a
lower cell only as a second owner. A dash means the rung adds nothing for this failure.

| Failure | 1 Shape | 2 Static | 3 Test | 4 Formal | 5 Runtime | Start here |
|---|---|---|---|---|---|---|
| Race on shared state (check then act, lost update) | one owner per resource, atomic claim such as `mkdir` or compare-and-swap | lint that bans the unguarded call | stress test under a seeded scheduler | TLA+ when several actors interleave | invariant monitor that fails loudly | make the state single-owner, then test the claim |
| Bad primitive value (port, ID, path, duration, unit) | typed primitive with one parser at the boundary | type checker, ban on the raw constructor | round-trip property `fmt(parse(s)) == s`, boundary values | - | parse once at entry, reject early | the typed primitive |
| Leaky redaction (secret or personal data in output) | a `Secret` type whose print and serialize methods redact | lint that bans logging the raw field | property over generated secrets asserting absence in every channel: logs, errors, files, network | - | output scanner on the real sink in staging | the type, then the property |
| Drifting implementations (two copies of one concept) | delete one and migrate its callers | dead-code ratchet, a ban on the old import | differential test while both exist | - | - | delete the copy |
| Cross-service contract (shape or meaning drifts) | one schema file both sides generate from | breaking-change check on the schema | contract test (Schemathesis against OpenAPI, Pact) | - | reject unknown versions at the edge | the shared schema |
| State machine misused in sequence | states as a closed set, transitions as functions that return the next state | exhaustive-switch lint | model-based test (Hypothesis `RuleBasedStateMachine`, `fc.commands`) | statechart, TLA+ when it is concurrent | assert legal transitions in production | the closed set |
| Parser or decoder accepts junk or crashes | a parsed type that only the parser can build | - | property test, then a fuzzer with a committed corpus | Kani for a bounded Rust parser | reject and count malformed input | the property, with the fuzzer nightly |
| Concurrency across processes (retry, at-most-once, deadlock, ordering) | idempotent operations keyed by request ID | - | deterministic simulation of the real code | TLA+ or P model with a Broken variant | trace invariants, timeouts on every wait | the model when the design is new, simulation when the code exists |
| Config drift (hosts, environments or files disagree) | one source file, generated copies | schema check on every config file | golden test of the rendered config | Z3 when two policies must be equivalent | invariant counts before and after a rollout | the single source |
| Copied workaround | remove the cause the workaround hides | lint with a message naming the fix, and a ratchet | - | - | - | trace it to the source example |
| Output format regression | a typed writer, never string assembly | - | golden or snapshot test, every diff reviewed | - | - | the golden test |
| Time-dependent flake | injected clock and seeded randomness | ban on `sleep` and wall-clock reads in tests | fake timers, a wait on a signal | - | - | the injected clock |
| A prompt or brief names a command or flag the code lacks | - | - | a test that maps each named command to its script and asserts every flag parses | - | - | the test |
| A judging pipeline drops known real cases | - | - | a corpus of known true positives that must survive every change | - | - | the corpus (see [integration.md](integration.md)) |

Rung 6 is the same for every row: the check runs in the tier its cost allows, through the path
map. Rung 7 text is for the judgment left after the row, and it needs an eval.

## Proving the check works

A check that never failed has not shown it can. Prove each one before you count it:

- **Type, lint or ban.** Plant the forbidden form in a scratch copy, see it fail with the cause in
  the message, remove it and see a clean pass.
- **Property or fuzz.** Plant the bug the property targets, and see the generator reach it and
  shrink it. A generator that never reaches the bug class is junk, however many cases it runs.
- **Golden or snapshot.** Change one output byte and see the diff. A snapshot updated without a
  reviewed diff is not a test.
- **Contract.** Rename a field on one side and see the contract fail on the other.
- **Formal model.** Keep a Broken variant with the bug, and require the checker to reject it.
- **Runtime assertion or monitor.** Feed it a recorded bad trace and see it fire.
- **Mutation.** A surviving mutant in safety code is an owner that does not own.

## When a formal method is worth it

Use one only when all four hold:

1. The bug lives in interleavings, retries, a protocol or a relation that tests reach rarely.
2. A miss costs data, money, security or a long outage.
3. The design is stable enough that the model will outlive the sprint.
4. The model fits a bounded run: small constants, nightly under 30 minutes, with a Broken variant.

Otherwise use a model-based property test or a deterministic simulation of the real code.

| Problem | Tool |
|---|---|
| Interleavings, retries, distributed protocols | TLA+ with TLC for small state spaces, Apalache for symbolic checks |
| Event-driven async state machines that should test the real code too | P |
| Permissions, ownership and data relations | Alloy |
| Finite policy, allowlist or firewall equivalence | Z3 through `z3-solver`, fed the real policy file |
| Bounded proof of a Rust function | Kani |
| Bounded proof of C | CBMC |
| A small critical implementation verified as it is written | Dafny or Verus |
| A theorem about an algorithm | Lean |

Render each model as a statechart and review it beside screenshots of the
feature it governs. Tie the model to its code by blob ID, and
reread it against the code whenever covered code changes.

## Runtime techniques

- **Crash or log.** An assertion crashes when continuing would corrupt stored data, cross a trust
  boundary or send something outward. Otherwise it logs, counts and alerts.
- **Simulation-ready code.** Put all I/O, time and randomness behind injected interfaces. Then a
  seeded scheduler can replay any failure from its seed.
- **Record and replay.** Record real responses once at the network edge, commit the cassette with
  secrets removed, and replay it in tests. Re-record on a schedule so it doesn't rot.
- **Invariant monitors.** A monitor reads traces or logs and fails loudly when an invariant
  breaks. It never repairs state silently.
- **Feature flags.** Each flag has an owner and an expiry date in its definition, and a lint fails
  on any flag past its date.
- **Evidence.** For a performance claim, capture a trace before and after the change, on the same
  machine and load.

## When a technique isn't worth it

- A one-off script that runs once and is deleted gets a dry run and a read of its output.
- A property with no invariant beyond "doesn't crash" belongs to a fuzzer, not a property suite.
- A snapshot of output that changes on every run tests nothing. Make the output deterministic
  first, or assert the fields that matter.
- A formal model of code that changes weekly costs more than it catches. Use simulation.
