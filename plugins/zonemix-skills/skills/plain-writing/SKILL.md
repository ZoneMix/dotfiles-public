---
name: plain-writing
description: Use when the owner types /plain-writing to have a draft, note, message, reply or doc rewritten plainly. Points at the 3 homes of the owner's writing rules and checks the draft with prose-lint.
disable-model-invocation: true
metadata:
  eval: none
---

# Plain writing

The owner's writing rules have 3 homes: the Writing Voice section of AGENTS.md, this skill's
`references/voice.md` for the base voice on every surface, and `prose-lint` for what a script
can check. Every agent already follows them without this skill. The owner runs it by hand to make
an agent re-apply them to one piece of writing.

## When to use

- The owner types /plain-writing about a single draft, note, message, reply or doc. The skill loads
  only from that command.

## When not to use

- To make agents follow the rules. They already do without this skill.

## Steps

1. Read the Writing Voice section of `~/.agents/AGENTS.md`. Those rules hold on
   every surface.
2. Read this skill's [references/voice.md](references/voice.md), the base voice for every surface.
3. Write or rewrite the draft.
4. Run `prose-lint` on the draft and fix every failure. A file in your notes folder or a repo picks its
   own profile from its path. For piped text, name a profile with `--profile`, such as
   `github-body` for a GitHub issue, PR or comment. Name a profile that does not exist and the
   error lists them all. Use `--commit-msg FILE` for a commit message.
5. Read the draft once as its reader would. Done when `prose-lint` passes and the first sentence
   gives the point or the action the reader must take.

## When a rule is wrong

Fix the rule at its home: AGENTS.md for the voice list, this skill's `voice.md` for the base voice,
and `prose-lint`
(in `system/local-bin` of the dotfiles repo, with its tests in `system/tests/prose-lint`) for
anything a script can check. Never restate a rule in this file.

## Gotchas

- Only a file picks its `prose-lint` profile from its path. Piped text needs `--profile` named.
- The rule a rewrite breaks most is the one on facts and hedges in AGENTS.md's Writing Voice.
