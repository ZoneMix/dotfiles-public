# Research

For a question the repo alone can't answer: which approach, library or design, what others learned,
or whether an idea holds here. The method is
[empirical research](../judgment/empirical-research.md). This is the order of work.

1. Write the claim or question, the decision it feeds, and what would change that decision.
2. Search what is already known first: the repo's ADRs and notes, your lessons store (`scripts/lesson.sh list`), and past
   sessions on the topic.
3. Pick the route:
   - A few facts from docs or source: read them yourself, for the version in use.
   - A wide public question: the harness's deep-research skill, or 3 to 5 agents that each own a
     separate slice of it.
   - A vendor product, understood completely: [study-vendor-docs.md](study-vendor-docs.md).
   - Why well-made apps feel the way they do: [study-apps.md](study-apps.md).
   - A new utility or dependency: search GitHub and the registry for existing work first, then
     read the source and licence of the best 2.
4. Check the claims the decision rests on against a primary source or a run. Agents return leads.
5. For a decision that is hard to undo, prototype the front-runner on this project's real data.
6. Write a dated note with the answer, the evidence, versions, what was ruled out and why.

**Reply:** the recommendation, the 2 or 3 facts it rests on with links, what stays unproven, and
the next step. Building it goes to [design.md](design.md) or [build.md](build.md).
