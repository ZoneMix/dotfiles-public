# Plan

For work that spans several changes, or a plan the user wants to test before building. The plan is
the deliverable. When the change is 1 or 2 files with a clear approach, skip the plan and build.

## Shape it

1. Restate the goal, the [project goal](../judgment/project-goals.md) it serves, and what is out of
   scope.
2. Read the code and records the plan touches. Settle every fact yourself, and settle by prototype
   any question a run can answer.
3. List the decisions left. Only those that are the user's (product, preference, risk they carry)
   go to them.

## Grill it

Use this when the user says "grill me", or when the open decisions depend on each other.

- Lay the decisions out as a tree. A round asks every question whose answers don't depend on
  another open question, and nothing else.
- Each question carries your recommended answer and is worded so "yes" accepts it.
- Put them where the user takes decisions, their inbox when they have one. Each answer reshapes
  the tree, so work out the next round from it.
- It ends when no branch is left open. Say back what was decided, and record each ruling.

## Write it

1. Open with what changes for the user, then the changes in landing order and which wait for which.
2. Give each change 1 section: what it depends on, the files it owns, the 1 thing it builds, the
   check that proves it with the number or output that fails, and how to undo it. Keep each within
   the size cap in [references/integration.md](../references/integration.md).
3. Put the riskiest unknown first, and the check before the feature it checks.
4. Freeze the interfaces that 2 or more changes touch.
5. Run a skeptic pass by an agent from another model family that sees only the plan and the code.
   Fix or answer each point.

A large settled plan that agents will build from tickets goes to [specs.md](specs.md).

**Reply:** the plan's path, the order, what needs the user, and what is still unproven. Building
starts on their go, unless they already gave it.
