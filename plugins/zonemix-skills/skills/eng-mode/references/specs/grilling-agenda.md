# Grilling inputs, the contradiction review and the agenda

The owner's half of the work lives in 3 local files: the inputs file that gathers every open question, the review that finds contradictions across specs, and the agenda the owner is grilled from. Keep all 3 outside the repo in a private plans folder, because they hold raw questions and owner specifics.

## The inputs file

Name it `<project>-grilling-<date>-inputs.md`, and fill it in as reports arrive, one section per agent or workstream:

```
# Grilling inputs collected on <date> (local only)

These are the raw open questions the agents reported. The agenda is compiled from them into `<project>-grilling-<date>.md`.

## <Workstream> (<status in a few words: counts, done or not>)
1. **<Question>?** <Context, as the agent wrote it.> Recommend <answer>.
2. **(Mine) <Question>?** <Context.> Recommend <answer>.
Not done yet: <work still outstanding in this workstream>.
```

Copy the questions as the agents wrote them, since the file is local and the wording shows what each agent assumed. The section heading records who raised them. Put a workstream's notable status in its heading, such as its counts of stories, seams and tickets, or that its work is finished but unpushed, so the agenda can tell the owner what is under review. A closing line for outstanding work keeps it from being mistaken for done.

## The contradiction review

Run it once every draft has landed and before compiling the agenda. One reviewer reads all the specs, the glossary, the ADRs and AGENTS.md together, and lists each contradiction with both sources named, why it matters, and a recommended resolution worded as a yes-question. Sort the findings by kind:

- A spec against an ADR.
- 1 decision stated 2 ways in different places.
- Gates that don't meet, such as a milestone deferring work to a gate that never builds it.
- A glossary term given a second meaning.
- A dependency that a spec assumes earlier than it lands.
- Numbers that disagree, such as thresholds, budgets or tables.

End the list with a tally by kind. A review that finds nothing on a plan of any size deserves a second read before anyone believes it.

## Facts before decisions

Pull out every question that is really a question of fact, such as whether a library supports a feature, what its license is, or what a version can do, and settle it by research before the grilling. Record the answers in a dated research note in the repo, and list them at the end of the agenda. The grilling asks the owner only for decisions.

## Building the design tree

Each question's prerequisites are the questions whose answers it needs. The roots are the foundations that unblock everything else, usually publishing and protecting the repo, the tracker, branching and merging, data routing, the guardrails, and which tracks run first. Round one holds every root. Each later round holds only questions whose prerequisites earlier rounds settle, and a question that depends on another in the same round moves down one.

Some rounds group by kind instead of depth. Test seams get their own round, asked once per spec. Small first-version choices for the near milestones go in one batch that the owner can accept whole or walk through one by one. The far milestones' open questions go in one round, accepted in bulk and revisited when each milestone starts. Contradictions from the review fold into the round where their topic sits, or form a last round of their own.

Merge duplicates across agents and keep the clearest wording. When 2 agents recommended different answers, say so in the question.

## The agenda

```
# <Project> grilling agenda (<date>)

Run this as [the plan playbook](../../playbooks/plan.md) says, and settle the glossary as terms come up. Each round is a frontier: ask all of it at once, then wait for answers. Questions are worded so that "yes" accepts the recommendation. The raw inputs, with every agent's questions and who raised them, are in `<inputs file>` next to this file.

Everything under review is local only:
- <what was drafted, where it lives, and the counts>

## Before the grilling: what the owner does today regardless
1. <Time-sensitive work that shouldn't wait for the grilling.>

## Round 1: foundations (these unblock everything else)
1. **<Title>.** <Context in a sentence or two, then the recommendation.> (Yes)

## Round 2: <topic> (after round 1)

## Round <n>: test seams (one approval per spec)
- **<Spec>:** <count> seams.
Ask per spec: "Approve these seams as the only places agents write tests?" (Yes, or amend)

## Round <n>: later milestones (accept recommendations in bulk, revisit when each starts)

## Round <n>: contradictions the cross-spec review found (fold into the rounds above where they fit)
1. **<Title>.** <Both sources, the conflict, the recommendation.> (Yes)
By kind: <tally>.

## Facts settled before the grilling (<research note>)
- **<Fact>.** <One line.>
```

Each question ends with what "yes" means. A plain "(Yes)" accepts the recommendation, "(Yes, and may I set them?)" also asks permission to act, and "(Yes, or amend)" invites edits. Number questions within each round, so the owner can answer "1 to 6 yes, 7 no" and move on.

## Running the grilling

Ask one round at a time, the whole frontier at once, and wait for answers before the next. An answer that changes a later question rewrites that question before its round comes up, and an answer that opens a new branch adds questions to the right round. The session ends when every round is answered or explicitly deferred.

When the owner is at the keyboard, ask each round through the harness's question tool, a few questions per call, until the round is done. When the owner is away, 1 round is 1 item in the owner's decisions inbox, never 1 item per question. The item's linked detail holds the round's questions, each with its recommended answer, and the item's pick is "the recommended answers". Either way, the agenda file stays the record.

## After the grilling

Apply each answer where it belongs. Edit the specs, write a new ADR for each new decision (a reversed decision gets a new number, never an edit of the old one), and add glossary entries. Propose any change to AGENTS.md to the owner before making it. Record each spec's seam approval on the spec, with the date. Move each triaged ticket to `ready-for-agent`, `ready-for-human`, `needs-info` or `wontfix`, and carry any unanswered question into the next session's agenda.

Each spec edit and ADR quotes the owner's answer word for word and cites the round and the question number. It never cites the agenda file's path, because the agenda lives outside the repo and a spec holds no file path on the owner's machine.
