# Long run

For work that outlasts 1 sitting: "keep going until it's done", a migration, a big unclear task,
resuming someone's work, or stopping cleanly.

## Start

1. Write the finish condition as something a command can answer. Never loosen it later to declare
   success.
2. Size the work with a real count. Do 1 item end to end and time it before you project the rest.
3. When no playbook fits, design the run: the phases, the check that ends each, what can go in
   parallel, and the riskiest unknown first. Capture the starting state before you change it.
4. Keep the state on disk: the goal, the rulings and the next exact step in `.agents/SESSION.md`,
   and launches and results in the ledger ([references/ledger.md](../references/ledger.md)).

## Keep going

- Each round makes 1 change, checks it against the finish condition, and keeps it only if it
  helped. Commit what helped, undo what didn't.
- Log each decision in 1 row of a TSV: time in UTC, what, why, a pointer to the evidence, and the
  result. Add rows, never edit old ones.
- Wait on an event, not a timer, when there is one. Otherwise check at a pace that fits how fast
  the thing changes.
- Fix what blocks the goal yourself: a flaky check, a broken tool, a stale doc, each in its own
  change. Park only what is the user's to decide, with your recommendation, and carry on with the
  rest.
- When progress stops, change the approach. Report a real dead end instead of repeating it.

## Pick up someone's work

[join.md](join.md) comes first. Then:

1. Read the trail: the session file, the ledger, the branch, the last report. Trust it as a record
   of what was done, and check its claims against the real artifact.
2. List what is done, what is left, and the exact step to resume at. Redo nothing that is proven.
3. Hand the rest to the playbook that fits.

## Pause

Finish or back out of the current step, and stop your agents. Commit the work as `wip:` on its
branch, push nothing new, and write the session file with the first step for a cold start.

## Close

Check the whole against the finish condition on the real product. Have an agent that didn't do the
work read the log for skipped checks and risky calls. Remove what the run created.

**Reply:** the finish condition and its state, what landed, what was dropped, and what needs the
user.
