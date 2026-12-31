# Spec and ticket shapes

These are the shapes that worked on a local markdown tracker. When the repo already documents its tracker in `docs/agents/issue-tracker.md` and its triage labels in `docs/agents/triage-labels.md`, follow those. When it doesn't, write them first, since every drafting agent reads them.

The shapes started from Matt Pocock's to-spec and to-tickets skills ([NOTICE.md](../../NOTICE.md)).
A single feature uses the same full spec. Every draft starts as `needs-triage`, and the status moves
to `ready-for-agent` only once the user has approved the breakdown.

## Layout

- Each milestone or track gets one directory, `.scratch/<slug>/`, with slugs such as `m1-<name>` for milestones and `t-<name>` for tracks.
- The spec is `.scratch/<slug>/spec.md`.
- Tickets are one file each at `.scratch/<slug>/issues/<NN>-<slug>.md`, numbered from `01` in dependency order with blockers first. Several tickets never share a file.
- Triage state is a `Status:` line near the top of every spec and ticket.
- Comments and conversation history append under a `## Comments` heading at the bottom.

## Full spec

```
# M1: <milestone name>

Status: needs-triage

Draft for review on <date>.

## Problem Statement
## Solution
## User Stories
## Implementation Decisions
## Testing Decisions
## Out of Scope
## Further Notes
```

The Problem Statement and the Solution speak from the user's side. Put the milestone's gate in the Solution as its acceptance test, so done is defined before the stories start.

User Stories are a long numbered list in the form "As a <actor>, I want <capability>, so that <benefit>", grouped by actor and covering every behavior the milestone ships. Agents building later tickets lean on them to judge edge cases, so err toward more.

Implementation Decisions cover the build order, the modules and their interfaces, the processes, schema changes, API contracts and the failure modes designed out. Write them as decisions, never as file paths or code.

Out of Scope says where each excluded item lives instead, naming the milestone. Further Notes hold the dependencies on other milestones and any decision still pending.

Testing Decisions say what makes a good test here, propose the seams, list the invariants to register with their owners, and name the prior art. The seams follow this shape:

```
### Proposed test seams (pending approval)

These <N> seams are proposed for one approval covering all of <milestone>. After approval, agents test only at these seams without asking again, and a new seam needs a recorded approval on its ticket.

1. **<Seam name>.** <What drives it and what it observes.>
   - Catches: <the bugs this seam sees>.
   - Misses: <what it can't see, and which seam covers that>.
```

Fewer, higher seams are better, and the ideal number is one. Each Misses line points at the seam that covers its gap, so the set has no hole that nobody owns.

## Lighter plan

Far-off milestones use the same header and the same top-level sections at less depth: a shorter list of stories, implementation decisions as one paragraph per area, and candidate seams rather than a proposal. Further Notes end with 2 lists that carry most of the value:

```
### Not yet specified

- <An unknown that blocks detailed design, in one sentence.>

### Open questions

1. <Question>? Recommended answer: <the answer, with its reason in a clause>.
```

Write no tickets for a lighter plan. They come when the milestone is next, after its questions are answered.

## Ticket

```
# <NN>: <Ticket title>

Status: needs-triage
Blocked by: <NN>, <NN>

Spec: <spec slug>

**What to build:** <the end-to-end behavior this ticket makes work, from the user's side>

**Acceptance criteria**

- [ ] <An observable result, stated so that a test or a demo can show it.>
```

Each ticket is a tracer bullet: a thin path through every layer that works on its own, small enough for one fresh context window. Prefactoring comes first in the numbering. A wide mechanical change runs as expand, then migrate in batches, then contract, with each step its own ticket.

Write `Blocked by: none` when a ticket can start at once, and name another spec's ticket as `<spec slug> <NN>`. The frontier is every open, unclaimed ticket whose blockers are all resolved, computed the way the repo's `docs/agents/issue-tracker.md` says.

## Sizing

Write full specs for whatever could start within the next 1 or 2 milestones, and for any track that starts alongside them. Everything else gets a lighter plan. A track whose start waits on a milestone's gate stays light until that gate is in sight.

Record the sizing in a table in the parent's plan, one row per milestone or track, with its slug, its depth, the agent that owns it, and the ADR numbers it cites. The table doubles as the ownership list for the fan-out.
