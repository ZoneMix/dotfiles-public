---
name: challenge-estimate
description: "Use when asked to challenge a project estimate, stress-test a delivery date, decide whether the full scope fits a deadline, or find the earliest credible finish without cutting scope. Not for routine status, cost estimates or implementation."
metadata:
  eval: planned
---

# Challenge a project estimate

Make the strongest credible case for finishing sooner. Then try to prove it wrong.
Keep the original scope, quality checks, approvals and evidence requirements in every case.

## When to use

The user asks how soon a project could finish, doubts a forecast or wants to test a deadline.
Use the current project unless they name another. For example:

> Challenge the 6-month estimate. Could we deliver everything in 8 weeks? Show the math.

## When not to use

Skip this for a status summary, a budget, a design critique or a request to execute a plan.
This is a read-only assessment. Leave work in flight, tickets, schedules and assignments alone.
Return the assessment in chat. A proposed date makes no commitment on the user's behalf.

## Establish the scope

State the start date, target, calendar and what the user means by done. Resolve relative dates
against the project clock. Without a deadline, test the existing forecast or find the earliest
defensible range. Don't make up a target.

Check current decisions, specs, work records and delivered artifacts against acceptance evidence.
For each milestone and supporting track, record what passed, what remains, what is blocked and
what is unknown. Cite the source and date for disputed claims. Count shared work once. Keep
unsized work visible even when nobody has filed a ticket for it.

## Rebuild the estimate

1. Size the remaining outcomes separately by kind and complexity. Use comparable accepted work
   over dated periods, including slow periods. Show counts, elapsed time and variation. Check
   what the records actually count. Reopened work, commits and merges aren't extra deliveries.
2. Map prerequisites and their evidence. Which order is necessary and which is habit? Trace the
   longest dependent chain. Schedule independent work within real staffing, agent, machine,
   review and integration limits. Show when a shared resource forces otherwise independent work
   to wait. Count retries and queue time only if the measured rate doesn't already include them.
3. For each external decision or observation period, check who accepts it, what starts or resets
   it, what prior evidence qualifies and what can run alongside it. Use elapsed or working days
   as required. Distinguish a fixed delay from an unknown wait.
4. Work backward from each target. Subtract only unavoidable, non-overlapping waits. Divide
   comparable remaining units by usable weeks and compare with sustained accepted units per
   week. For mixed work, check each constrained resource separately. If no time remains, show
   the blocking dependency instead of dividing. Check the math by tool or reverse calculation.
5. Test the method on a recent completed period using only information available at its start.
   Show predicted versus actual results and the error. If history is sparse, give conditional
   bounds, the missing measurement and a small experiment to get it. Don't invent a rate.

## Try to beat it

Compare the original forecast with the rebuilt one. Change 1 assumption at a time, such as
overlapping independent reviews or using spare capacity. Recalculate the finish, name the new
bottleneck and show time saved after setup costs. Test the best combination without adding
overlapping savings. Label any extra resources or approvals the scenario would need.

When delegation is available and permitted, give independent reviewers the same raw evidence
without your conclusion. Have 1 challenge pessimistic assumptions and another challenge optimistic
ones. Resolve disagreements against the records. Otherwise do both passes yourself and say so.

## What to report

Lead with yes, no or not yet knowable for the requested finish. Show the decisive arithmetic.
Give a dated roadmap for the fastest credible, likely and conservative cases. For each, name the
assumptions, confidence and observation that would change the date. Use conditional windows or
unknowns where evidence runs out. Separate the relevant finish lines: implementation, integrated
acceptance, production readiness, rollout and any later sign-off or retirement.

If the target fails, name the first constraint that breaks it, the gap, what could still ship by
then and what would have to change to close it. End with the date you'd defend for the full scope
or the next measurable checkpoint if no date is defensible.

## Gotchas

- Milestone numbers don't prove sequence. A concurrency limit doesn't prove available capacity.
- An agent running continuously doesn't give its reviewer or a shared test environment more hours.
- A pilot is not a rollout. Earlier data counts only if it meets the acceptance rule.
