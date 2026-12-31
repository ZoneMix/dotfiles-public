# Toolchains

The default tool per rung and language, for a repo that has none. Use the repo's own tools where
it has them. The rungs are the ones in [determinism.md](determinism.md). Rungs 7 (agent judgment)
and 8 (review) take no language tools.

A cell marked **weak** names a tool that exists but rarely carries a gate alone. A cell marked
**unverified** names a tool whose current state nobody here has checked, so check its releases
before you rely on it. No cell claims a version.

## Rung 1: codebase shape

| Need | Python | TypeScript | Go | Rust | Swift | Shell |
|---|---|---|---|---|---|---|
| Typed primitive | `NewType`, frozen dataclass with a parsing constructor | branded type with one parse function | named type with unexported fields and a constructor | newtype with a private field and a smart constructor | struct with a failable `init` | none, so promote the script |
| Refinement at the boundary | Pydantic constrained types | Zod or Valibot schema | constructor that returns an error | `TryFrom` impl | failable `init` or a throwing parser | none |
| Closed set | `Enum`, `Literal` | discriminated union | typed constants plus the `exhaustive` linter | `enum`, with `#[non_exhaustive]` on public ones | `enum` with associated values | `case` with a failing default branch |
| Codemod | `libcst` | `ts-morph`, `jscodeshift` | `gofmt -r`, `go/analysis` suggested fixes | `ast-grep` | `ast-grep` | `ast-grep` |

`ast-grep` works across all six languages, so it is the default when the language has nothing
better. Prefer a memory-safe language, such as Rust, Go or Swift, for any new parser or decoder
of untrusted input.

## Rung 2: static analysis

| Need | Python | TypeScript | Go | Rust | Swift | Shell |
|---|---|---|---|---|---|---|
| Formatter | `ruff format` | Prettier or Biome | `gofmt` | `rustfmt` | `swift-format` or SwiftFormat | `shfmt` |
| Type checker | `pyright --strict` | `tsc --strict` with `noUncheckedIndexedAccess` | the compiler, `go vet` | the compiler, `clippy` | the compiler, strict concurrency checking | `bash -n` |
| General lint | `ruff` | ESLint with `@typescript-eslint/switch-exhaustiveness-check`, or Biome | `staticcheck`, `golangci-lint` | `clippy` | SwiftLint | `shellcheck` |
| Custom lint | `semgrep` or `ast-grep` rule, or a small `ast` script | local ESLint flat-config plugin | `go/analysis` analyzer | `clippy.toml` `disallowed_methods` and `disallowed_types`, or a `dylint` lint | SwiftLint `custom_rules` | grep check in the lint entry point |
| Import boundaries | `import-linter` | `dependency-cruiser` | `depguard`, internal packages | workspace crates | SPM targets | none |
| Dead code | `vulture` | `knip` | `deadcode` | `cargo machete` or `cargo udeps` | Periphery | none |
| Dependency policy | `pip-audit` | `npm audit` | `govulncheck` | `cargo-deny` | none named here | none |

Count suppressions as a ratchet that may only shrink. The comments to count are `# type: ignore`,
`# noqa` and `# pragma: no cover` in Python, `eslint-disable`, `@ts-ignore` and
`@ts-expect-error` in TypeScript, `//nolint` in Go, `#[allow(...)]` in Rust,
`// swiftlint:disable` in Swift, and `# shellcheck disable` in shell. Each one left must carry a
reason and a ticket ID in the same comment.

Shell has three extra rules. Scripts that run on macOS must work under the system bash 3.2, so
no associative arrays, `mapfile` or `${var,,}`. Run `shellcheck` and `shfmt -d` in the gate.
Promote a script past about 200 lines to a typed language, since shell has no types to carry
its rules.

## Rung 3: testing

| Need | Python | TypeScript | Go | Rust | Swift | Shell |
|---|---|---|---|---|---|---|
| Runner | `pytest` with `tmp_path` | Vitest, Playwright for e2e | `go test` | `cargo test` or `cargo nextest` | swift-testing | `bats` |
| Property | Hypothesis | `fast-check` | `testing/quick` or `rapid` | `proptest` | swift-testing parameterized tests (weak, no shrinking) | none |
| Fuzz | Atheris | `fast-check` at scale, or Jazzer.js (unverified) | `go test -fuzz` | `cargo fuzz` | libFuzzer through SwiftPM (unverified) | none |
| Model-based | Hypothesis `RuleBasedStateMachine` | `fc.commands` | `rapid` state machines | `proptest-state-machine` | none named here | none |
| Snapshot or golden | `syrupy` | Vitest snapshots | golden files under `testdata/` | `insta` | `swift-snapshot-testing` | expected-output files diffed in `bats` |
| Contract | Schemathesis against OpenAPI, Pact | Pact | Pact | Pact (unverified) | none named here | none |
| Mutation | `mutmut` or `cosmic-ray` | Stryker | `gremlins` (weak, unverified) | `cargo-mutants` | Muter (weak, unverified) | none |

Go and Swift mutation tooling is thin. Where it is weak, sample hand-written mutants of each
safety invariant instead, as [determinism.md](determinism.md) describes.

## Rung 4: formal methods and contracts

| Need | Python | TypeScript | Go | Rust | Swift |
|---|---|---|---|---|---|
| Contracts at entry | `icontract` or `deal` | Zod parse at entry | explicit checks that return errors | `assert!` for production, `debug_assert!` for debug builds only | `precondition` (kept in release), `assert` (debug only) |
| Bounded proof | none | none | none | Kani | none |
| Verified implementation | none | none | none | Verus (unverified) | none |

Check a finite policy or allowlist with a Z3 model written in Python with `z3-solver`, whatever
the product's language, and feed it the policy file the product reads. Language-free models sit beside the code they describe: TLA+ with TLC or Apalache, P, and Alloy.
CBMC covers C. Dafny and Lean stand apart from the product code. A contract becomes a production
check when breaking it would corrupt stored data or cross a trust boundary. Python's `assert` is
stripped by `python -O`, so production checks there are explicit `raise` statements.

## Rung 5: runtime

| Need | Python | TypeScript | Go | Rust | Swift |
|---|---|---|---|---|---|
| Injected clock | a clock parameter, `time-machine` in tests | Vitest fake timers | a clock interface, `testing/synctest` | a clock trait, `tokio::time::pause` | a `Clock` protocol |
| Seeded randomness | `random.Random(seed)` passed in | a seeded generator passed in | `rand.New(source)` passed in | `StdRng::seed_from_u64` passed in | a seeded generator passed in |
| Deterministic simulation | a seeded scheduler over injected I/O | none named here | `testing/synctest` | `madsim` or `turmoil` | none named here |
| Record and replay | VCR.py through `pytest-recording` | Polly.js, MSW for the network edge | `go-vcr` | none named here | none named here |
| Tracing | OpenTelemetry | OpenTelemetry | OpenTelemetry | `tracing` with OpenTelemetry export | `os_signpost`, OpenTelemetry Swift (unverified) |

`rr` records native processes for replay debugging on Linux. Simulation needs every source of I/O,
time and randomness behind an injected interface, so build that seam first.

## Rung 6: feedback loop

| Need | Python | TypeScript | Go | Rust | Swift | Shell |
|---|---|---|---|---|---|---|
| Locked install | `uv sync --locked` | `npm ci` | `go mod verify` | `cargo build --locked` | `swift package resolve` with `Package.resolved` committed | pinned tool versions in the install script |
| Toolchain pin | `.python-version` | `engines` and `packageManager` in `package.json` | `toolchain` line in `go.mod` | `rust-toolchain.toml` | `.swift-version` | none |
| Hermetic flags | `PYTHONHASHSEED=0`, no network in tests | `--frozen-lockfile` style installs | `-trimpath`, `GOFLAGS=-mod=readonly` | `--locked`, `--frozen` | `--disable-automatic-resolution` | `env -i` with a fixed `PATH` |

## Writing a custom lint

Each custom lint has three parts: a message that names the cause and the right alternative, a
fixture with a planted violation that must fail, and a run on the clean tree that must pass.

- **Python.** Write a `semgrep` or `ast-grep` rule with the message in its `message` field. When a
  pattern can't express it, write a short script over the `ast` module, since `ruff` has no plugin
  API. Keep the planted fixture in a test folder the rule's test reads.
- **TypeScript.** Add a rule to a local plugin in the repo's ESLint flat config. Test it with
  ESLint's `RuleTester`, with one invalid case per planted violation and one valid neighbor.
- **Go.** Write a `go/analysis` analyzer and test it with `analysistest`, which reads `// want`
  comments in `testdata/` files as the expected failures.
- **Rust.** List banned calls and types in `clippy.toml` under `disallowed_methods` and
  `disallowed_types`, each with a `reason` that names the alternative. Use a `dylint` lint when the
  rule needs more than a ban list.
- **Swift.** Add a SwiftLint `custom_rules` entry with a `regex` and a `message`. Prove it on a
  planted file with `swiftlint lint --path <file>`.
- **Shell.** Add a grep-based check to the repo's lint entry point, scoped to the files it governs.
  Plant the violation in a scratch copy, run the entry point, expect the failure, then delete the
  plant and run it clean.

Record both runs, failing and clean, in the commit that adds the lint.

## Verifying a codemod

A codemod beats hand edits when a change touches more than a handful of call sites, or renames
anything used across files. Verify it in this order:

1. Count the old form before the run, for example `ast-grep run --pattern '<old>' --json | jq length`.
2. Run the codemod.
3. Count again, and expect zero matches of the old form.
4. Run the type checker over the whole tree.
5. Run the tests that own the changed code.

Commit the codemod script beside the change it made, so branches that land later can rerun it on
their own call sites instead of resolving the same hunks by hand.
