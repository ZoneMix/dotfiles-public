# Bootstrap: the first hour

The first hour in a repo that has none of the ladder. The aim is one entry point that runs every
static check in under 60 s, a hook that runs it before each push, and proof that each check can
fail. Tools per language are in [toolchains.md](toolchains.md). The ladder is in
[determinism.md](determinism.md).

Work in a worktree, commit after each step, and record each step's planted-failure proof in its
commit message: what you planted, the failure you saw, and the clean run after you removed it.
If a step runs past its limit, stop it, note why in the commit, and move on. The hour is for a
loop that works, not a complete one.

## The steps

| Step | Limit | Done when |
|---|---|---|
| 1. Locked install | 5 min | a fresh clone installs from the lockfile only |
| 2. Formatter | 5 min | the check mode fails on a planted misformat |
| 3. Type checker | 15 min | strict on new modules, old ones in a baseline |
| 4. One import boundary | 10 min | a planted forbidden import fails |
| 5. Dead-code ratchet | 5 min | a planted unused function fails |
| 6. Entry point | 10 min | `scripts/check-static` runs steps 2 to 5 in under 60 s |
| 7. Pre-push hook | 3 min | a push with a planted failure is refused |
| 8. Path map | 5 min | an unknown path gets the full gate |
| 9. One verification path | rest of the hour | started, owned by a ticket |

### 1. Locked install

Run the locked install and commit the lockfile if it is missing: `uv sync --locked`, `npm ci`,
`go mod verify`, `cargo build --locked`, or `swift package resolve` with `Package.resolved`
committed. Pin the toolchain in the file [toolchains.md](toolchains.md) names for the language.

Plant: add a dependency to the manifest without updating the lockfile. Expect the locked install
to refuse. Revert and run it clean.

### 2. Formatter

Format the whole tree once, in its own commit, so later diffs stay small. Then run the formatter
in check mode: `ruff format --check`, `prettier --check .`, `test -z "$(gofmt -l .)"`,
`cargo fmt --check`, `swift-format lint -r .`, or `shfmt -d .`.

Plant: break the indentation of one line. Expect check mode to fail and name the file.

### 3. Type checker

Turn on strict mode for new code and keep a baseline for old code that may shrink and never grow.
Use `pyright --strict` with a per-folder config or a committed baseline, `tsc --strict --noEmit`
with old folders excluded by path until they pass, `go vet ./...`, `cargo clippy -- -D warnings`,
or Swift strict concurrency checking on new targets.

Plant: pass a string where a function takes an integer, in a new module. Expect a failure that
names the line. Revert and run it clean.

### 4. One import boundary

Write one contract that matters, such as "the domain layer never imports the web layer". Use
`import-linter`, `dependency-cruiser`, `depguard` or an `internal/` package, a separate workspace
crate, or a separate SPM target.

Plant: add the forbidden import. Expect the contract to fail with both module names.

### 5. Dead-code ratchet

Run `vulture`, `knip`, `deadcode`, `cargo machete` or Periphery once and commit its output as the
baseline. The check fails only on findings not in the baseline.

Plant: add an unused function. Expect a new finding. Delete it and run clean.

### 6. One entry point

Create `scripts/check-static`, which runs steps 2 to 5 in order, prints each step's name and time,
and exits nonzero when any step fails. Budget the static tier at 60 s on the developer machine,
and print a warning when a run goes over.

Plant: repeat any one plant from steps 2 to 5. Expect `scripts/check-static` to exit nonzero and
name the step. Time the clean run with `time scripts/check-static` and record it.

### 7. Pre-push hook

Commit the hook to a tracked folder, such as `.githooks/pre-push`, that runs
`scripts/check-static`. The repo's setup docs tell the owner to enable it once per clone. An agent
never edits git config, so it pushes with `git -c core.hooksPath=.githooks push`, which runs the
hook for that command only. A hook is a tripwire, so the merge gate still runs the same entry
point.

Plant: commit a planted failure on a scratch branch and push it, with the same `-c`, to a local bare remote made with
`git init --bare`. Expect the push to be refused. Delete the scratch branch and the bare remote.

### 8. Path map

Write a small file that maps path globs to the checks they need, read from the same tree as the
diff. Any path the map doesn't know, and any map that can't be read, gets the full gate.

Plant: change a file under a new folder the map doesn't name. Expect the gate to choose the full
set and say why.

### 9. One verification path

Pick the product surface agents change most, and start one reliable way to launch it, reach the
changed feature and capture evidence, such as a test name, a trace or a screenshot at a stated
viewport. Write it as a `verify-<surface>` skill in the repo, whose steps start the
product, reach the feature and capture the evidence, and which says what it can't reach. Rerun it when the
surface changes, and fix the steps that drifted. Each active surface gets its own path later.
File a ticket for the rest of the work.

## Day one and week one

- Day one: turn each fixed bug into a property or fuzz case where an invariant exists, and commit
  its shrunk input. Add a closed vocabulary for the states the code passes around.
- Week one: run diff-line mutation nightly under memory and time caps, never in the fast gate.
  Run a [test campaign](tests/campaign.md) before the suite grows.
- After both: build the fast tiered loop in [determinism.md](determinism.md) once the full suite
  passes 15 minutes.

## Done condition

The hour is done when every check fails on its plant, passes on the clean tree, and the whole of
`scripts/check-static` finishes in under 60 s. Each step's commit records its plant, its failure
and its clean run. A check that has never failed on a plant is not done, whatever its config says.

## What a small repo may skip

A single-package repo of a few hundred lines may skip the import boundary, the path map and the
dead-code baseline, and run the whole gate on every change. It keeps the locked install, the
formatter, the type checker, `scripts/check-static` and the pre-push hook. Shell-only repos run
`shellcheck`, `shfmt -d` and `bash -n` under bash 3.2, and promote any script past about 200
lines.
