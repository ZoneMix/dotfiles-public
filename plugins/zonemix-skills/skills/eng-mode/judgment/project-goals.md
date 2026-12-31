# Project goals

Read this when choosing what to do first, how good is good enough, or whether a change is worth
making. A project's own goals file decides. This file says how to find it, how to use it, and what
to do when there is none.

## Find the goals

1. Look for `docs/project-goals.md`, then a goals or priorities section in `AGENTS.md`, the README,
   the specs and the ADRs.
2. With none, draft `docs/project-goals.md` from
   [templates/project-goals.md](../templates/project-goals.md) out of what the user has said and
   what the code protects today. Mark each line with its source, mark a guess as a guess, and tell
   the user it needs their yes. Keep working under the draft.
3. Never fill a blank with an invented target. "No number yet" is an honest entry.

## What a goals file holds

- **What success is,** for the project and for each main part, in terms a user would notice.
- **The order that settles a conflict.** One ranked list. When 2 goals pull apart, the higher one
  wins and the change says so.
- **The verification bar** for each part: the check that proves it, the command that runs it, and
  the number that fails it.
- **What is out of scope,** so an agent can decline work instead of growing it.

## The bar when the project sets none

| The change touches | It is good enough when |
|---|---|
| Stored data, money, auth, crypto, a guard or a gate | a failing case is shown caught, another model family has reviewed it, and the way back is known |
| Behavior a user sees | the real product was driven through the change, before and after |
| Speed or memory | an interleaved comparison shows the change is larger than the noise |
| The shape of code only | the behavior was pinned first and the pin stayed green |
| Text agents read | a comparison against the old text shows no loss |
| A throwaway script | a dry run was read |

## Use the goals

- Open a plan, a brief and a PR with the goal it serves. Work that serves none is a question for
  the user or a note in the backlog.
- Pick the next item by goal order first, then by the riskiest unknown, then by size.
- "No" is a fair answer. When a request works against a higher goal, say so, give the
  recommendation, then follow the user's call.
- Stop at the bar. Polish past it is new work and needs its own reason.
- When a goal is met or a ruling changes the order, update the file in the same change.
