# Skills

For writing, changing or removing a skill, a rule, a prompt or an instruction file, and for turning
a session's lessons into edits. To shrink a repo's agent text, use [agent-text.md](agent-text.md).

## Should it be text at all

Walk the ladder in [references/determinism.md](../references/determinism.md) first. A type, a lint,
a script or a hook beats a sentence. Write text only for judgment that no check can hold, and only
after real friction, not in case it helps.

## Write it

1. Find where it belongs. A new rule goes into the playbook or reference that owns the topic. A
   new skill needs a job no current one does, and its own trigger.
2. Say what to do, in the order it is done. Give a reason only where the rule is confusing without
   it, and an example only for the mistake it prevents.
3. Point to a script, a type or a file instead of describing it.
4. Every line must change what an agent does. Delete the ones that don't.
5. A step a machine can run becomes a script in the same change.
6. Keep the entry file short and load detail by path, only when it is needed.

## Prove it

Every edit to a skill's judgment is tested against the version it replaces.

1. Commit the plan, the tasks and the rule for dropping the edit before the first run
   ([references/evals.md](../references/evals.md)).
2. Compare old and new with `scripts/eval/ablate.sh <skill> --against <commit>` in the repo that
   holds the skill. The agent under test gets a normal request, with nothing that says it is a
   test, and the judge sees labels, not versions.
3. Ship the edit if it wins by more than the spread. Drop it if it ties or loses.
4. A run costs money. Say the estimate, and follow the user's grant.
5. An edit with no eval yet says so in its frontmatter. Fixing a wrong fact or a dead link needs
   no eval.

## After a session

Run the Reflect part of [learn.md](learn.md). It decides what is worth keeping, sends a repeated
mistake to a check and a lasting lesson to the lessons store, and drops the rest.

On a schedule, list the skills nobody opened and the rules with no measured effect, and propose
cutting them.

**Reply:** what changed, what it replaces, the eval's result or "not run", and what you deleted.
