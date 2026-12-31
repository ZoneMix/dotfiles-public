# Design principles

Read this when a choice has a real tradeoff. These are defaults for what the repo hasn't decided:
its own design principles, ADRs and `AGENTS.md` win. The user may steer with a name, such as
"attack the premise" or "prove it works". When one shaped a decision, say which and what it
changed.

## Hard invariants

These hold whatever the tradeoff. Breaking one needs the user's ruling.

- **One owner for each fact.** Every rule, setting and piece of state has 1 authoritative home,
  and everything else derives from it.
- **Migrate, then delete.** A replacement moves every caller and removes the old version in the
  same change. A second way to do 1 thing is a defect, and agents will copy both.
- **Parse at the edge.** Data from a CLI, file, network or database is checked once where it
  enters, and the code inside trusts the type it became.
- **Safe to run twice.** Anything that changes state reaches the same end from any crash point.
  What a run leaves behind is recognizable as stale by the next.
- **Mechanics live in code.** A rule a type, lint, test or script can hold never lives in prose.

## Shape before logic

- **Name the data first.** Settle the core types and who owns each piece of state before writing
  a branch. A second boolean that must agree with the first, or 1 more `else if`, means the shape
  is missing: use a closed set of states, a table or a typed model.
- **Make the wrong thing impossible to write.** Prefer a type that can't hold a bad value over a
  check that catches one.
- **Deep modules.** Put a lot of behavior behind a small interface. If deleting a module would
  make its complexity vanish, delete it. If the complexity would spread to the callers, keep it.
- **A seam needs 2 real users.** With 1 adapter, the seam is a guess. Callers and tests use the
  same interface, so a test that has to reach past it says the shape is wrong.
- **Separate before you lock.** Give each concurrent writer its own file, key or branch and merge
  on read. Serialize only when 1 shared target is a real need, and then with a lock or a single
  writer, never with an instruction.

## Size and order

- **Smallest change that meets the goal.** Fewer lines beat a clever structure, and no layer is
  added for a caller that doesn't exist.
- **Subtract before you add.** Remove dead weight first, then build on what is left.
- **Redesign, don't bolt on.** Picture the code as if the new need had been there from the first
  day, then move toward that in small steps.
- **Verifiable units.** Order the work so each step ends in a check that is green before the next
  begins: the failing test, then the fix. The baseline, then the change.
- **Build the lever.** For anything past 2 edits, write the script, codemod or generator
  that does it, prove it on 1 case, and leave it for the reviewer to rerun.
- **Easy to read.** A new reader should find where a value comes from, and what can change it,
  within 30 seconds. Inline a wrapper with 1 caller, and return values instead of mutating them.

## Finding the truth

- **Fix the root cause.** Go back to the first place the system did something wrong. A guard is a
  fix only when the state it handles is legitimate.
- **Attack the premise.** When 2 fixes that share 1 assumption fail the same gate, write the
  assumption down and test it before a third.
- **Prove it works.** Check the real thing, by script when you can. When a check fails or passes
  too easily, suspect the check before the system.
- **Explain the number.** Before acting on a measurement, name what limits it and rule out that it
  measured something else.
- **Test behavior.** A test fails when a user of the code would notice, and survives a rewrite of
  the inside.

## Tradeoffs

| When these pull apart | Default |
|---|---|
| The user's experience and an easier build | the experience |
| A polished few features and a rough many | the few |
| A clean end state and smooth steps in between | the end state, with the breakage planned and bounded |
| Consistency with a bad pattern and a better one | the better one, with every copy moved |
| Speed and correctness | correctness, then measure |
| A decision that can be undone and a pause to ask | decide, then show it |
| A novel design with no precedent | 2 or 3 prototypes, compared, before committing |
