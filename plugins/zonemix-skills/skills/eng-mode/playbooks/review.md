# Review

For a diff, a branch, a PR, a design or a plan. The author never reviews their own work, and that
includes you: a change you wrote goes to an agent that didn't. When no agent can be started, read the
diff once as a stranger and report the change as not independently reviewed.

## Set it up

1. Fix the scope: the range, or the diff from the merge base through the working tree. State the
   intent in 1 line, from the ticket or the user's words.
2. Pick reviewers as [references/coordinating.md](../references/coordinating.md) says. Security,
   authority, crypto and data handling get 2, from different model families.
3. Give each one the change and the raw evidence, never the author's reasoning, and a scratch copy
   to run things in. The template is
   [templates/reviewer-brief.md](../templates/reviewer-brief.md).

## What each reviewer does

1. **Find the 1 fact the change is safe because of,** and prove it by running code.
2. **Break it.** Aim at the diff's own claims, then at what it touches elsewhere.
3. **Look where a search stops:** the library's real source at the pinned version, the order
   things run in, what is stored and read back later, another language reading the same bytes, a
   flag, a caller 3 steps away.
4. **Check it against the ticket** (is anything missing, or extra) and against the repo's written
   rules. Skip what a lint already decides.
5. **Judge the tests** with [tests.md](tests.md): would they fail if this broke?

## What counts

- A finding blocks only with a live repro: the command, the output it printed and the output the
  intent requires. Rerun it yourself before you accept it.
- A risk nobody could reproduce is 1 line in the record. Style and taste are not findings.
- Merge findings that share a cause. A class found twice leaves review and becomes a check.
- Nothing found is a valid result.

## Stop

At most 2 rounds, then 1 fixed fix list and 1 pass to verify it. In an enrolled clone
`review-round.sh` keeps the count ([references/integration.md](../references/integration.md)),
and a clone enrolled under an older cap keeps that cap. Later findings become follow-ups.

Bot comments on a PR are judged the same way: on their merits, with a repro.

**Reply:** pass or fail at the exact commit, each finding with its repro, what was dropped and why.
