# <slice>: <what it does>

Goal: <1 paragraph: what the change does and what landing it enables>

Worktree: the one `{{SCRIPTS}}/wip-gate.sh launch` made for you (named in your kickoff), cut from `{{TARGET}}` in `{{REPO}}`. Work only there. Files in scope: <paths>.

## Read

{{quote:references/coordinating.md|The ticket, the review it comes from, the frozen interfaces it must not change, and the files to read first, by path.}}

- The ticket: <path>. The review it comes from: <path, or none>.
- Frozen interfaces: <what this slice must not change, or none>.
- First: the worktree's `AGENTS.md`, then <the files to read first>.

## The list

1. **<checklist class>: <what is wrong>** at `<file>:<line>` at the tip. Fix: <the fix as approved>.

## Not in this list

<what to report and leave alone>

## Tests

Test through the public interface, 1 test per point, and name the behaviour each protects. Each goes red when its guard is removed, and the report shows that red line.

{{SAFETY}}
## Run before hand-off

- `{{GATE}}`, the done-check this launch was given.
- <any other command, with its run count>

{{RULES}}

## Report

{{quote:references/coordinating.md|Under 200 words: branch and commit IDs, each acceptance criterion, the gate result, the evidence, provisional choices, anything blocked, and a slips line listing every rule broken or step skipped, or "none".}} For this slice: <each point of the list as done or not, its red line, each command above with its run count, and what you left alone>.
