# Design

For a new module, an interface, a schema, or any change that crosses a function boundary and has
more than 1 sensible shape.

1. Trace every system the change touches, and write down who owns each piece of state today.
2. Name the domain in the words the repo uses. Where 2 words mean 1 thing, or 1 word means 2, fix
   the glossary first.
3. Sketch 2 shapes that really differ: the types, the signatures, the module edges, and what a
   caller has to know. No bodies yet.
4. Compare them on 4 points: does each fact have 1 owner, is there 1 way to do each task, how
   little must a caller know, and can the wrong use be written at all. Take the simpler one on a
   tie.
5. Test the choice against the hard case: 2 writers at once, a crash halfway, bad input, the
   largest real data. A shape that needs a workaround in the sketch will need 5 in the code.
6. Check that the tests can go through the same interface the callers use.
7. For a contested or one-way choice, run an arena ([fan-out.md](fan-out.md)) or a review of the
   design ([review.md](review.md)) before anyone builds.
8. Record a one-way choice as an ADR: the decision, the options refused and why, and what would
   reopen it.

Types and typed primitives come before checks. The ladder in
[references/determinism.md](../references/determinism.md) says which rung can hold each rule, and
[references/technique-selection.md](../references/technique-selection.md) maps a failure you fear
to the technique that stops it.

**Reply:** the chosen shape as signatures, the shape you refused and why, and what the build must
prove.
