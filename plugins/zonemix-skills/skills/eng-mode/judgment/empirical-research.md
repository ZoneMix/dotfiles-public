# Empirical research

Read this when an answer could be found by running something or reading a primary source. A new
request, an idea from outside and a claim in a ticket all start as claims to test, against the
[design principles](design-principles.md) and the [project goals](project-goals.md).

## The loop

1. **Write the claim** as 1 sentence that could be false, and the decision that hangs on it. No
   decision means no research.
2. **Name what would prove it wrong,** and look for that first. A test that can only agree with
   you shows nothing.
3. **Take the cheapest step that could settle it,** in this order: read the code or the record,
   read the primary source, run a small script against the real library, build a throwaway
   prototype, measure the real product.
4. **Fix the bar before the run.** Say which result changes the decision, and how large the noise
   is.
5. **Record the answer** with its evidence, the version and the date, where the next person will
   look: the ADR, the ticket or a research note. Record a dead end the same way.

## Sources

- Primary first: source code, the vendor's own docs for the pinned version, a standard, the
  commit that made the change. A blog post or an agent's summary is a lead to one.
- Keep what a source claims apart from what it shows.
- Check any fact that moves, such as a version, a price, a limit or an API, on the day you use it.
- Sources that copy each other are 1 source.

## Prototypes

A prototype answers 1 question and is then thrown away.

- Write the question at the top of the file. Build only what answers it: no tests, no polish, no
  storage unless storage is the question.
- For behavior or a state model, make something the user can click or step through that prints
  the full state after each action. For a look, build several layouts that differ in structure,
  not in color.
- Move the decision into the real code, not the prototype. Delete the prototype or keep it on a
  branch of its own, named as one.

## An idea from outside

A post, a talk or a well-known engineer's setup is evidence from their project, not yours.

1. Say what problem it solved for them, and whether this project has that problem. Count it.
2. Check what already covers it here. A second owner for 1 rule is a loss.
3. Try the smallest version, compare it with what it replaces, and keep it only when it helps.
4. Take the idea and never the code, and credit the source.

## Traps

- Quick agreeing answers from 1 model are 1 answer. Get a second opinion from another model
  family, given the raw evidence and not your conclusion.
- A result that passes too easily usually tested the wrong thing.
- Research with no end date grows. Set the time it may take when you state the claim.
