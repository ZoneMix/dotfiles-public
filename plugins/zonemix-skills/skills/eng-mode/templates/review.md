VERDICT: <PASS or FAIL>
Reviewed-tip: <full commit ID>
Ticket: <ticket>
Round: <n, from review-round.sh open>
Follow-up: <class> <1 line, with a line like this for each finding that lands as a follow-up, and none when no finding does>

# <branch>: <what it does>

Branch `<branch>`, tip <commit>, on `{{TARGET}}` at <base>. <Added lines outside tests>.

## What the slice does

<what changed, in the owner's terms>

## Round <n> (<reviewer kind>)

High <n>, medium <n>, low <n>.

- <Severity>, <class>: <finding, with file and line>

Known and accepted: <the residual risks the owner accepted>

Mutants: <n> of <n> red.

## Runs

- `{{GATE}}`: <counts>.
- Done-check at <tip> on a clean copy: <PASS or FAIL>.

## For the landing

<the gates the landing runs>. A waived rule adds a `Ruling: <size|land-size|rounds|report> <decision-id>` line under `Round:`, which holds only once the owner approved that decision.
