# Fan out

For parallel builders, parallel coverage, a race, or several candidates at 1 problem. Start agents
yourself when the work splits. Don't ask, and don't wait to be told.

## Is it worth it

Fan out when the parts share no files and each can be checked alone. Keep it with 1 owner when the
parts are coupled, when a script could do it, or when the brief would be longer than the work.
Coupled work that runs for hours is the exception, and it goes to a team with a board.

Spend on 1 strong model before a crowd of small ones. In the study behind this page, a swarm of a
small model still came in under 1 strong agent alone.

## Pick the shape

| Shape | Use it for | The rule set before launch |
|---|---|---|
| Split | coverage, or a batch of separate changes | every slice needs a result, and a missing one is a gap, not a pass |
| Race | 1 problem with a clear check | first to pass, or best score |
| Arena | an artifact where the first idea would lock in the wrong shape | 3 to 6 things to grade, kept from the candidates |
| Climb | many tries at 1 number | the frozen harness in [speed.md](speed.md) |
| Team | hours of joint work where 1 agent's find changes what the others should do | the areas, the board, and the spend that ends it |

Then pick how they share what they learn:

- **Nothing to share:** a split, a race or an arena. When the steps are known, write the run as code
  that hands out every item, retries and merges, since that keeps its cost in view. Count the items
  handed out against the items there are.
- **Finds that change the others' work:** a team or a long climb, on the shared board
  ([references/coordinating.md](../references/coordinating.md), "The shared board").
- **Never the middle:** workers on 1 joint problem who can't reach each other, with you relaying. It
  trailed on both tasks of the study.

## Run it

1. State the finish condition and what comes back.
2. Land what the parts share first: types, interfaces, fixtures.
3. Give every agent its own worktree or output folder, and claims that don't overlap. In an
   enrolled clone, launch through `wip-gate.sh`
   ([references/launches.md](../references/launches.md)).
4. Write each brief to stand alone ([references/coordinating.md](../references/coordinating.md)).
   Its first line sends the agent to [worker.md](../worker.md). It names the goal, the exact
   slice, how to check it, and what to report. A checking brief also names the exact commit, and a
   measuring one the method. The agent records both, and lists every defect it can prove, not only
   the first.
5. Take the model for each role from the user's model table, and omit it when there is none. Use
   2 model families where judgment is being compared.
6. Launch them all at once, in the background, and keep working on what doesn't depend on them.
7. Give a follow-up to a fresh agent with the original brief and the last report. Resume one only
   when it holds state that is costly to move.

## Bring it back

- Read each result yourself. Check the artifact, not the summary.
- **Arena.** Have a judge from another model family score the candidates by label. Score them
  yourself too. Pick the base that is easiest to extend, then work in by hand the 1 or 2 best
  ideas from each of the others. If the candidates agree, take the shared shape. If they scatter,
  the task was unclear, so restate it and rerun.
- **Split.** Retry a failed slice, or one that left out its commit or method, once with what went
  wrong. After that, report the gap.
- Verify the combined result as 1 thing. Parts that pass alone can fail together.
- Close every session, worktree and tab you opened.

**Reply:** 1 merged result, with the gaps, the rule that picked the winner, and what was refused.
