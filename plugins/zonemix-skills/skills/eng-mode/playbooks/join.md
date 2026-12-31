# Join

For being called into work already under way: an existing project, a half-done branch, or a chat
that started without this mode. Fit the project as it is. It never has to be set up first.

1. **Survey.** Run [scripts/survey.sh](../scripts/survey.sh) `<folder>`. It only reads, and prints
   what is in flight, the project's rules and checks, what is missing, and where to start. Read
   the rules it lists. Check for an open PR on the branch.
2. **Take over the chat.** What the user already said still holds: the goal, their rulings, what
   failed. List what is done and what is left from the chat and the diff. Don't restart, ask again
   or redo proven work. A claim made before you joined is unproven until you see its output.
3. **Leave work in flight alone** until you know whose it is. Uncommitted changes stay as they
   are, and unrelated work gets its own worktree.
4. **Take the project's ways,** as below, and size the process to the project.
5. **Enter the playbook at the step the work has reached,** not at its first step.
6. **Say it in 2 lines,** where the work stands and what you do next, and go.

## Use what is there

| The project has | So you |
|---|---|
| Its own check, test or build command | make that the gate, and add no second one |
| A commit, branch or PR style | read it from the log and the last merged PRs, and match it |
| A tracker, ADRs, a glossary | record tickets, rulings and names there |
| A design system or tokens | build from it, with [ui](ui.md) for the gaps |
| Skills or rules of its own | follow them first, since they know more than this skill |
| Agents already running | send each the `worker.md` line, and check their reports as your own |
| Nothing of the kind | use this skill's defaults, lightly |

Add no tracked file, tool, folder layout or enrolment because a playbook mentions it. The task has
to need it.

## Size the process

- **The user's own project, in use:** the full path for risky work, the short one for the rest.
- **A shared or team repo:** their review rules and PR size. Nothing of yours is tracked, so notes
  stay in `.agents/SESSION.md`.
- **A prototype or scratch folder:** no gates and no plan, unless it is about to be kept. Prove a
  change by running it, and leave a test behind only where the project has tests or the user's
  own rules ask for one.

## Enter at the right step

| The work has reached | Go to |
|---|---|
| An idea or a plan that lives only in the chat | [plan](plan.md), writing down what is settled |
| Code half written | [build](build.md), at the first behavior with no passing test |
| A fix tried, the bug still there | [fix](fix.md), at the reproduction, with the failed tries as evidence |
| Code done, not proven | [tests](tests.md), then [review](review.md) |
| A PR open, or comments waiting | [review](review.md), then [land](land.md) |
| A long run that stopped | [long-run](long-run.md), "Pick up someone's work" |

When the task changes partway, go back to the playbook table and switch. Carry the state over.

## Gaps

Fix a gap only when it blocks this task, such as no test runner for a bug that needs a test. Offer
the rest once, in 1 line, with [new-repo](new-repo.md) as the way to close them.

**Reply:** where the work stood, what you changed, and the gaps worth closing.
