# Specs and tickets

Package a settled plan as specs and tickets that agents can claim and build, without parallel drafting drifting into contradictions. The plan's big decisions are made already. This playbook turns them into tracker files, surfaces what is still open, and gives the owner one agenda to settle it in a single sitting.

The work fans out and then pulls back in. Fanning out waits until the shared vocabulary is fixed, and each drafting agent writes only the files it owns. Pulling back in is the parent's job: scanning and committing, gathering every open question, hunting contradictions across specs, and compiling the agenda as a design tree in rounds.

If the plan itself is still moving, grill it first with [plan.md](plan.md). For 1 feature out of 1
conversation, write 1 spec and its tickets in the shapes below and skip the fan-out.

## Steps

1. Fix the shared vocabulary and the ADR index before anyone drafts. Write or update `GLOSSARY.md` so every term the plan uses has one meaning and a list of words to avoid, and give every decision a spec will cite a permanent number and a title in the ADR index, even where the ADR body comes later. Done when no term in the plan has 2 plausible names and every decision the specs need has a number.

2. Size the specs per milestone. Milestones that could start soon get full specs and tickets. Far-off milestones get lighter plans: the same sections at less depth, a list of what is not yet specified, open questions with recommended answers, and no tickets yet. Done when a sizing table names every milestone and track, its depth, and the agent that owns it.

3. Write specs and tickets in the shapes below, on a local markdown tracker, with `Status:` and `Blocked by:` as plain lines, never bold. The shapes and the tracker layout are in [spec-and-ticket-shapes](../references/specs/spec-and-ticket-shapes.md). Done when every spec and ticket has its shape's sections in order.

4. Mark every draft `needs-triage`, never `ready-for-agent`, and put each spec's test seams under a "Proposed test seams (pending approval)" heading, so the owner approves the seams once per milestone. Done when `grep -rL '^Status: needs-triage'` over the tracker prints nothing.

5. Fan out with disjoint file ownership and no git writes by agents. Each agent owns named directories and nothing else. Shared files (the glossary, the ADR index, AGENTS.md and the tracker docs) stay with the parent, and agents propose changes to them in their reports. Agents run no git command that writes, since the parent does all of that. The brief, the report format and the parent's scans are in [fan-out-brief](../references/specs/fan-out-brief.md). Done when every drafting agent has reported.

6. Scan, then commit. Before committing anything, the parent checks that every agent stayed inside its paths, runs the leak and provenance scans from the same fan-out reference over every drafted file, fixes what they find, and commits each spec directory on its own path-limited commit. Done when both scans print nothing and each spec directory has its own commit.

7. Collect every agent's open questions into one grilling-inputs file outside the repo, one section per agent or workstream, keeping each question's recommended answer and who raised it. Add your own questions, marked as yours. Done when every report's questions appear in the file.

8. Review across specs for contradictions, then compile the grilling agenda as a design tree in rounds. Foundations come first, every later round holds only questions whose prerequisites earlier rounds settle, and each question is worded so that "yes" accepts the recommendation. Settle questions of fact by research beforehand, so the agenda asks the owner only for decisions. The formats are in [grilling-agenda](../references/specs/grilling-agenda.md). Done when every input question sits in exactly one round or among the settled facts.

9. After the grilling, apply each answer where it belongs, record each spec's seam approval, and move every triaged ticket to its new status. Done when no ticket that the grilling settled still says `needs-triage`.

## Gotchas

- Parallel agents left without a fixed vocabulary invent synonyms and renumber decisions, and every drift shows up later as a contradiction someone has to grill.
- A draft marked `ready-for-agent` gets built before anyone approved it. Drafts stay `needs-triage`, and the seams are approved in the grilling, not mid-draft.
- When 2 agents write 1 file, they lose each other's edits without any error. Disjoint ownership prevents that, and merging afterwards doesn't.
- An agent that stages, commits, stashes or switches branches in a shared checkout can sweep up or hide another agent's files. Keep every git write with the parent.
- A far milestone drafted at full depth goes stale before it starts and costs as much as a near one. A lighter plan with good open questions ages better.
- Specs and tickets leave out file paths and code, which go stale fast. The exception is a snippet a prototype produced that states a decision more precisely than prose can.
- Drafting agents state platform facts from memory. Check versions, licenses and API support, record them in a dated research note, and list them among the settled facts, so the owner is never asked to look something up.
- The inputs file and the agenda stay outside the repo, because they hold raw questions, owner specifics and sometimes sensitive context. Only resolved decisions enter the repo, as spec edits and ADRs.
- A question that depends on another open question in the same round belongs in a later round.
- When "yes" would also authorize an action, such as changing the user's settings, the question says so, for example with "(Yes, and may I set them?)".
