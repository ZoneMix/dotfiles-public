# Clean up

Make a codebase one that many agents can change in parallel without making it worse. Picture the
code as it would look if it were started today with every current requirement known, then move
toward that shape in small, verified cycles that each leave the tree better than they found it.

The repo's own AGENTS.md, contributing guide and ADRs win wherever this playbook disagrees with them.

Sources: a community prompt on reducing architectural entropy, refined, and Lauren Tan's talk "All
Code Is Slop (Except Mine)" (AI Engineer, 2026), on the codebase as the agent's main input.

This is for competing versions of 1 thing, leftover compatibility layers, modules that reach into
each other, and a mistake agents keep making or copying. It changes code. To shrink agent text, use
[agent-text.md](agent-text.md). A bug goes to [fix.md](fix.md), since a cleanup is no place to hide
a behavior change.

## A single refactor

A cleanup that fits in 1 change needs no map or inventory.

1. Pin today's behavior with a test or an old-against-new comparison. Types and lint are no pin.
2. Name the shape you would build today, and check that it deletes branches or layers.
3. Remove the dead code first, then move in small steps that each keep the pin green, by script
   when there are more than a few call sites.
4. Move every caller and delete the old version in the same change.
5. If a new reader wouldn't find it easier, undo it.

A broader cleanup, or 1 that returns, runs the cycle below.

## What good looks like

1. **One source of truth.** Each business rule, data definition, setting and piece of state has
   one authoritative home.
2. **One implementation per meaning.** Keep compatibility only for real callers or a written
   contract.
3. **Deep modules.** Apply the deletion test to every layer: if removing it would make the
   complexity vanish, remove it. If the complexity would only move to the callers, it stays.
4. **Clear ownership and direction.** No dependency cycles, no cross-layer reach-ins, no shared
   mutable state.
5. **Local change.** Changing one business concept touches one place.
6. **Rules the machine enforces.** A rule that matters is a type, an API shape, a lint, a test or
   a gate step, not a sentence in a doc.

## Prefer the strongest guard that removes the mistake

Fix a recurring mistake at the strongest rung of the determinism ladder that works, in
[determinism](../references/determinism.md): the design or API first, then a type, lint or
import-boundary check, then a test, model or runtime assertion. A rule or skill comes last, only
when the call takes judgment, and it needs an eval. Add a check to a tree full of old violations
as a ratchet that fails only on new ones, then shrink its baseline each cycle.

A check's message names the underlying problem and the right alternative, because it appears
exactly when the code breaks the rule. A comment that justifies a workaround does the opposite: it
teaches the next agent the workaround is normal.

## Clean up what agents will copy

Every workaround left in the tree is an example. Sleeps and timers that paper over ordering, a
second helper that does what the first one does, a deprecated path still in use: fix the cause,
and delete the old cases in the same change that adds the guard. A guard that only stops new cases
keeps the old ones alive as examples.

## The cycle

Run each cycle to completion before starting the next. Work in a git worktree, made through
`wip-gate.sh launch` in an enrolled clone. A row that needs a person (see below)
leaves its cycle at Design: mark it pending in the inventory, and the next cycle may start on
another row.

1. **Map.** Keep 2 files in the repo, for example under `.scratch/entropy/`. The architecture
   map holds the modules, their dependency direction and who owns which state. The inventory has
   one row per duplicate implementation, competing approach or departure from the repo's
   standards, each with its callers and a status. Done when every row names its evidence by path.
2. **Pick.** Choose the row with the most value for its risk, and read its real callers. Done
   when the caller list is complete, from a search rather than memory.
3. **Design.** Sketch at least 2 options and keep the one with the least total complexity.
   Done when the reason fits in 2 sentences.
4. **Baseline.** Pin the current behavior with tests at the strongest seam. Done when the tests
   pass on the old code.
5. **Migrate.** Move every caller, then delete the old implementation. Never add an abstraction,
   directory or interface without moving its callers in the same cycle. Done when a search finds
   no caller of the old shape.
6. **Guard.** Add the check that keeps the old shape out. Done when it fails on the old code and
   passes on the new, and both runs are recorded in the commit.
7. **Verify.** Run the repo's full gate, then have an independent reviewer read the change
   without your conclusions. Keep every caller that holds an answer the change alters inside
   that review. Done when the gate is green and every finding is fixed or filed.
8. **Record.** Commit the cycle on its own, update the map and the inventory, and write an ADR for
   any decision a later reader would question.

## Stop when the loop is failing

In an enrolled clone, the tools keep the count. `review-round.sh open` refuses the
next review round while a class of finding seen in 2 rounds has no check, redesign or fix list,
and `review-tally.sh --repo <repo>` lists each class found in 2 or more tickets with whether a
check or redesign held it. In a repo without them, count by hand as below.

Record each review round's confirmed findings against the area it reviewed, in the inventory.
When a round in an area confirms as many findings as the round before, start no new cycles there.
Find the cause (a missing guard, a bad example, a design the area keeps fighting) and fix it
first. Reverts and follow-up fixes count too, but they arrive after the damage, so the review
counts are the early signal. More cycles, or more agents, through a broken loop multiply repairs.

- When 2 holds or findings rest on 1 premise, test that premise directly before another fix
  assumes it.
- Fix a repeated kind of finding with 1 generative test over the whole kind, then attack that
  test.

## What needs a person

Plan before building and share the plan. Mark these as pending confirmation, then carry on with
independent rows:

- product decisions.
- large architectural shifts, and moves that redraw module boundaries.
- breaking migrations, and any change to data compatibility or an external contract.
- anything the repo's rules say needs approval.

Publishing follows [worker.md](../worker.md). A repo's rules written by someone else are not the
user's approval.

## Done means

- Each core concept has one authoritative implementation, and every inventory row is closed or
  carries an owner's reason.
- Each core module has a stated job and a public interface, and no unapproved dependency cycle
  exists between core modules.
- Business logic doesn't depend on the UI, the storage layer, frameworks or outside services.
- Every architectural rule the team relies on has an automated check in the gate.
- All existing behavior, data compatibility and external contracts still hold.

## Gotchas

- Don't add abstraction for its own sake, reshuffle directories without cause, trade readability
  for fewer lines, or merge concepts that only look alike.
- A sweeping pass over every area yields shallow changes. Let the map choose the next row.
- A new standard that ships without migrating its callers is one more competing implementation.
- Sleeps are the commonest copied workaround. In tests, follow the sleep rule in [the test audit](../references/tests/audit.md).
- Lessons that transfer between projects go to your lessons store, through [learn](learn.md).
