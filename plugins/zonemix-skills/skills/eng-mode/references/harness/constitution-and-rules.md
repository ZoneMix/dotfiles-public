# Constitution and rules

The constitution is the one document every agent reads first, in every harness. It states what the project is, what must always hold, what agents may do on their own, and where the details live. Everything else in the harness either implements it or points back to it.

## The files and what each one holds

| File | Tracked | Holds |
| --- | --- | --- |
| `AGENTS.md` | yes | The constitution, read by every harness. |
| `CLAUDE.md` | yes | One line, `@AGENTS.md`, so Claude Code imports the constitution. |
| `AGENTS.local.md` | no | Context for this machine: checkout paths, local services, sibling repos and owner specifics. |
| `.agents/SESSION.md` | no | The cross-harness handoff: goal, done, files touched, decisions and gotchas, next exact step. |
| `.claude/rules/*.md` | yes | One topic per file, each pointed to from AGENTS.md. |
| `.claude/settings.json` | yes | The sandbox, the permission rules and the hook wiring. |
| `.claude/settings.local.json` | no | One person's overrides. |
| `.claude/hooks/` | yes | The guard hooks, their shared library and their tests. |
| `.claude/skills/`, `.claude/agents/` | yes | Project skills and review agents. |
| `.agents/skills` | yes | A symlink to `../.claude/skills`, so other harnesses read the same skill files. |
| `docs/adr/` | yes | Decisions with a numbered index, including the guardrail layers. |
| `GLOSSARY.md` | yes | The project's terms, one meaning each. |
| `.githooks/` | yes | The pre-push hook that runs the gate. |

Create the shim, the ignore lines and the symlink with plain commands, without here-documents:

```sh
printf '%s\n' '@AGENTS.md' > CLAUDE.md
printf '%s\n' 'AGENTS.local.md' '.agents/SESSION.md' '.claude/settings.local.json' '.claude/worktrees/' >> .gitignore
mkdir -p .agents .claude/skills && ln -s ../.claude/skills .agents/skills
```

Add the usual secret and local-data patterns to `.gitignore` as well: environment files, key and credential-store files, local databases and dumps, coverage output and infrastructure state. Where a folder is tracked on purpose, such as a local issue tracker, leave a comment saying so, so nobody tidies it away by ignoring it.

## The shape of AGENTS.md

Write it as connected prose, with short lists only where the content really is a list. This order works:

1. A title and one paragraph on what the project is and how it measures success.
2. How to use the file. It is the constitution, the details live in `.claude/rules/`, and agents read `AGENTS.local.md` first and `.agents/SESSION.md` next when they exist. Before changing anything they read the glossary and the ADRs that touch their area, and when a change would contradict an ADR they say so instead of working around it.
3. Who works here, when more than one population of agents does. Name each population, the models it uses, and what it may never see or do.
4. Invariants, numbered, one sentence each, each with the ADR that decided it. These hold in every module and every milestone.
5. Data classification. Say which classes of data never enter the repo in any form (code, fixtures, docs, commits, tickets, PRs, logs and the handoff file), what builders use instead, such as synthetic fixtures, and what to do after a spill: stop and tell the owner where, without repeating the data.
6. How tests are written: test-first in vertical slices, at seams the owner approved, with every new or changed test passing the eng-mode tests playbook's gate.
7. The autonomous workflow: take a ticket from the frontier, give it its own worktree and branch, build it test-first, run the gate, and open a PR with the gate output attached. Say exactly when an agent stops to ask.
8. The standing grant, word for word, as described below.
9. The gate: what green means, what runs it, and how a clone enables it.
10. Conventions: the commit format, the prose style, no here-documents in shell commands, `jq` for JSON, and secrets never on a command line.
11. Pointers: the rule files by name, where skills, hooks and scripts live, and the docs worth reading.

## Writing the standing grant

The grant is the paragraph agents consult most, so make it exhaustive and literal. Open by saying it is a standing, written authorization from the repo owner and that it is the whole of it. Then say what agents may do, which typically is to push branches under one namespace, such as `agent/*`, to one named remote, and to open PRs in this repo.

Follow with the limits. Agents never merge a PR and never merge anything into main, never push anywhere else, never touch another repo, and ask before commenting anywhere but the ticket they claimed. Where an implementing skill combines ticket branches into an integration branch, say that this is part of building and is allowed, so a literal reader doesn't stall. End with the catch-all: anything else that writes to the server needs the owner's explicit permission.

The push guard implements this grant. When one changes, change the other in the same commit, and add hook test cases for the new edge.

## Checking the constitution

Step 2's completion test is a fresh agent reading only AGENTS.md. Before calling it done, check that the file answers each of these without help:

- What may I push, to which remote, and what may I never merge?
- When must I stop and ask instead of acting?
- Which data must never enter the repo, and what do I do if some does?
- Where do I find the detailed rule for a topic, and which file wins when two disagree?
- What does green mean, and what runs it?
- Which terms and decisions must I use exactly, and where are they defined?

Any question it can't answer is a gap in the constitution, and filling it belongs there rather than in a rule file nobody is pointed to.

## The handoff file

`.agents/SESSION.md` lets a session pick up where the last one stopped, in any harness. It holds five short sections (Goal, Done, Files touched, Decisions and gotchas, Next exact step), is overwritten rather than appended at each handoff, and never holds secrets or sensitive data. The SessionStart hook prints it, so a resumed session starts from the next exact step without asking for a recap.

## Rule files

Each file in `.claude/rules/` covers one topic and opens with a paragraph saying what it covers and where its neighbors live. AGENTS.md points to the rules and never restates them, so each meaning has one home and a change is a one-place edit.

A typical set covers security (secrets, crypto, the guardrail layers and the secure development lifecycle), data classification, testing, the git workflow, agents and models, the main language's style, performance, UI and invariants. Add a topic only when the project has rules for it.

Write each rule as the behavior wanted. Keep prohibitions for hard guardrails, and pair each one with what to do instead. Write this repo's rules from its own decisions, since a global rule copied in wholesale drifts away from both copies.

## Machine-local context

AGENTS.local.md carries what differs per machine: where this checkout and its siblings live, which local services exist, how to verify a UI here, and the owner specifics agents should know. AGENTS.md tells agents to read it first when it exists, and shell snippets in AGENTS.md use placeholder paths that the local file fills in. It holds no secrets, and `.gitignore` keeps it out of commits.

## Docs the skill suite reads

If the repo uses skills that look for tracker and domain conventions, write those docs during setup. `docs/agents/issue-tracker.md` says where tickets live and how the frontier is computed, `docs/agents/triage-labels.md` maps each triage role to its label string, and `docs/agents/domain.md` says where the glossary and the ADRs live. Write `GLOSSARY.md` and the ADR index early, because every later document cites them.

## Lints that keep the harness honest

Add a skills lint to the gate. It checks each skill's frontmatter (a name matching its folder and a description written as a trigger condition), the line limits for SKILL.md and its references, the required sections, the banned glyphs, and that `.agents/skills` is still a symlink to `../.claude/skills`. Add a copy lint wherever the project bans glyphs in UI text or prose. Both run in well under a second and catch drift that review misses.
