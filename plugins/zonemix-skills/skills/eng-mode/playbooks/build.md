# Build

For new behavior.

1. State what a user will be able to do, and the check on the real product that will show it.
2. Look for what already does part of it, in the repo first, then in its dependencies. Extend the
   1 implementation instead of adding a second.
3. Settle the shape. A change inside 1 function needs none. Anything wider goes through
   [design.md](design.md).
4. Decide who builds. A coupled change stays with 1 owner. Independent parts with separate files
   go out through [fan-out.md](fan-out.md), after the shared types and interfaces have landed.
5. Work in thin slices that each run end to end. For each: write the test for the behavior through
   the public interface, see it fail for the right reason, write the least code that passes, then
   tidy. Every new test passes the gate in [tests.md](tests.md).
6. A screen or component also follows [ui.md](ui.md).
7. Drive the real product through the new behavior, and through 1 way it should refuse. Keep the
   output, trace or screenshot. When starting or driving it took working out, save that as a script
   or a skill in the repo, proved by 1 run, so the next agent starts there.
8. Change the docs, prompts and help text that describe the old behavior in the same change.
9. Remove what the change made dead: the old path, the flag, the comment.
10. Send it to [review.md](review.md) when it touches a guard, stored data, an interface others use or
    more than 1 module. A smaller change gets your own read of the whole diff. Then
    [land.md](land.md).

Skip step 5's test-first order only when a test would cost more than the change is worth, and say
so.

**Reply:** what the user can do now, what you chose and why, the evidence, and open decisions.
