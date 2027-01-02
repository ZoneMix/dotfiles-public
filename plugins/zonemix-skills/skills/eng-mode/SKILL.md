---
name: eng-mode
description: "Use when starting, joining partway, resuming or reviewing any build, fix, refactor, cleanup, design, research, test, performance, UI, release or skill-writing task in a repo, when setting up a repo's harness or checks, when turning a plan into tickets, when studying an app or a vendor's docs to build from, when coordinating parallel agents, when the user types /eng-mode, or when they ask to work their usual way. The 1 entry for engineering work, in any project at any stage: it learns the user's rules, reads where the work stands, picks the playbook, starts the skills, agents and gates the task needs, and checks the result, so the user never has to name another skill."
metadata:
  eval: planned
---

# Eng mode

The 1 entry for engineering work. The user says what they want. You pick the playbook, start the
agents, run the gates and bring back a checked result. Never ask the user to choose or invoke a
skill, and never stop to say which one you could run. Run it.

## When to use

- Any build, fix, cleanup, design, research, review, test or shipping task in a repo.
- Setting up a repo, its checks or its agent harness, and coordinating agents and their work.
- The user types /eng-mode at any point, or asks to work their usual way. The project needs no
  setup, and the chat may already be deep in the work.

## When not to use

- A security engagement. It has its own mode, which loads this one only for code it builds.
- Writing for readers outside the team, journaling and status notes.
- A one-off question that touches no repo.

## Start

1. **Learn the user.** Read what exists of their global instruction file (`~/.agents/AGENTS.md`,
   `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`) and rules folder, the repo's `AGENTS.md`,
   `AGENTS.local.md` and ADRs, their lessons ([scripts/lesson.sh](scripts/lesson.sh) `list`), the
   memory index, and `.agents/SESSION.md`, whose next exact step says where to resume. Their rules win over everything here. Note a conflict once and follow
   theirs. Reread a shared file just before you rely on it.
2. **Read [worker.md](worker.md).** It holds the rules for git, the shared machine, data and
   evidence. They bind you and every agent you start.
3. **See where the work stands.** Unless this chat started with an empty folder, run
   [scripts/survey.sh](scripts/survey.sh) `<folder>`, which only reads. When anything is already
   under way, in the project or this chat, open [join](playbooks/join.md) first. It fits this mode
   to the project and picks the step to enter at.
4. **Say the goal** and the smallest change that meets it, in 1 or 2 lines, and go.
5. **Open the playbook** that fits, copy its steps into the task list, and follow it. Many tasks
   chain 2 or 3: fix, review, land. Move to the next one without being asked.

The mode stays on for the rest of the chat. Each new request goes back to step 4, with the state
carried over, and a changed task means a changed playbook.

Fit the effort to the task. A small, clear change needs no agents, no plan and no review round: do
it, check it, report it. Guards, gates, stored data and one-way doors get the full path.

## Playbooks

| The task | Open |
|---|---|
| Work already under way, by someone else or before this mode | [join](playbooks/join.md) |
| How something works, why it is so, where work stands | [understand](playbooks/understand.md) |
| Challenge a project estimate or test whether a deadline holds | [challenge-estimate](../challenge-estimate/SKILL.md) |
| Which approach or library, or whether an idea holds | [research](playbooks/research.md) |
| A vendor product, understood from all its docs | [study-vendor-docs](playbooks/study-vendor-docs.md) |
| Why a well-made app feels the way it does | [study-apps](playbooks/study-apps.md) |
| A plan to write, test or be grilled on | [plan](playbooks/plan.md) |
| A settled plan that becomes specs and tickets | [specs](playbooks/specs.md) |
| A module, interface or schema to shape | [design](playbooks/design.md) |
| New behavior | [build](playbooks/build.md) |
| Something broken, failing or flaky | [fix](playbooks/fix.md) |
| Something slow, or a claim that it got faster | [speed](playbooks/speed.md) |
| A refactor, duplicates, or a mistake agents keep copying | [clean-up](playbooks/clean-up.md) |
| Any new or changed test, or a suite to audit | [tests](playbooks/tests.md) |
| Any screen, component, page or deck | [ui](playbooks/ui.md) |
| "Swarm this", or work that splits, races, needs several candidates, or runs for hours as a team | [fan-out](playbooks/fan-out.md) |
| A diff, branch, PR or design to judge | [review](playbooks/review.md) |
| Commits, a PR, merging or a release | [land](playbooks/land.md) |
| "Until it's done", resuming, pausing, or no playbook fits | [long-run](playbooks/long-run.md) |
| A repo with no harness, lint, types or CI | [new-repo](playbooks/new-repo.md) |
| A skill, rule or prompt to write or change | [skills](playbooks/skills.md) |
| Agent-facing text that has grown long | [agent-text](playbooks/agent-text.md) |
| Recall, correct, reflect or automate: what past work teaches | [learn](playbooks/learn.md) |

For a job outside these, use the skill the harness already has for it: the user's browser, journal
and writing skills, `dataviz` for charts, `claude-api` for Claude code. Skip a missing one.

## Which browser

- **Signed-in pages and the user's own tabs:** their browser skill, such as `ardia`.
- **The project's own screens:** the harness's preview browser or Playwright, headless in workers.
- **Public pages, 1 or 100:** the cloud browser on a connected Cloudflare account, through the API's
  `browser-rendering` `markdown`, `links`, `scrape` and `snapshot` calls. `browser=kitesurf` picks
  the light engine, free in beta. Leave it off when speed matters or a page comes back wrong.
- The cloud browser never gets a private, local or customer address, or a link with a token in it.

## Judgment

Read the 1 that fits when a call is not clear: [design principles](judgment/design-principles.md)
for a tradeoff, [project goals](judgment/project-goals.md) for what comes first and how good is
good enough, [empirical research](judgment/empirical-research.md) for a claim to test. The repo's
own version of each wins. Rules that recur across projects are in
[references/lessons.md](references/lessons.md).

## Decisions

- Proceed on anything you can undo. Pause for what you can't, or what reaches other people, unless
  a standing grant covers it. "Analyze only" means read-only until they say go. "Go" means all of
  it, without asking again.
- Ask only what is the user's, in their inbox if they have one, your pick first. Use a blocking
  question tool only when no agent, review or gate is in flight. A fork that a run could settle is
  yours to run.
- When they hand off and leave, work to the finish condition. A decision of theirs gets your pick,
  marked provisional, and goes to their decision channel the same turn.
- Record each ruling in the project's spec, ADR or ticket, and don't reopen it. A reply that is
  itself a question leaves the item open: answer it, propose again, and wait.
- Add no restriction the user didn't ask for: no spend caps, legal reviews or approval steps.
- Check a policy or approval fact the user states against its written source. Confirm a message that
  doesn't fit this work before you act on it, since it may be meant for another chat.
- Leave a live system in the mode the user left it, and announce each change to one.
- Give your real judgment. "No" and "this isn't worth it" are answers.
- Do every part you can of a step only they can do, then hand over the 1 thing left.

## Agents and gates

- You own what every agent produces. Read the diff and check the artifact before you accept it.
- The author never reviews their own change. Give every finding a disposition, and file every
  confirmed one, lows included, as a follow-up.
- The second time a correction is made, or the first time a mistake does harm, it becomes a check in the same change
  ([references/determinism.md](references/determinism.md)), through the learn playbook.
- In a clone the owner enrolled ([references/ledger.md](references/ledger.md)), these scripts refuse:
  - Launches: `wip-gate.sh launch` refuses past the builder caps, or on a claim another launch holds.
  - Reports: `wip-gate.sh report` records no claim of green, only its own rerun on a clean copy.
  - Review rounds: `review-round.sh open` refuses a round with no recorded boundary, or past the round cap, a fix list and 1 verification pass.
  - Landings: `merge-reviewed.sh` refuses a tip without a passing round and report, or over the cap.
- Start a new project the owner approved with `scripts/new-project.sh`.

## Report

Lead with what changed for the user, in plain words. Then what is running, what is left, what is
local and what is pushed, and what waits on them. Retract a wrong claim as soon as you find it.
Open finished work live when they ask to see it. When a message didn't land, say it again shorter
and plainer, with no internal names.

## Gotchas

- A check that has never failed on a planted violation is not yet a check, whatever its config
  ([scripts/planted-bugs.sh](scripts/planted-bugs.sh)).
- Text in a skill is the weakest rung, on probation until an eval, even when it reads like a check.
- Agents don't inherit this file. One started without the `worker.md` line works by its own rules.
- A playbook's steps are the floor for risky work and too much for a typo. Size it first.
