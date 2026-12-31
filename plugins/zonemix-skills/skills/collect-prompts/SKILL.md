---
name: collect-prompts
description: Use when the user asks to mine, collect, harvest or export the prompts they typed in a session, such as "put every prompt over 50 words in my notes" or "add this session's long prompts to my prompts note". Writes 1 section per project and session to 1 prompts note of their own, with 1 tested script that refuses secrets and never touches another agent's section.
metadata:
  eval: planned
---

# Collect prompts

1 command turns the prompts the user typed in 1 Claude Code session into 1 section of their prompts
note. This skill ships with no prompts in it: the note starts missing, and the first run creates it. The section is `## <Project> (<session label>)`, and a rerun replaces only it.

## When to use

- The user asks for the prompts they sent in this session, over a word count, in their notes.
- A section in the prompts note is out of date and this session wrote it.

## When not to use

- On a harness that may not open their notes.
- For Codex or Pi sessions. Their session files do not mark which messages a person typed, so the
  script refuses them. Say so instead of collecting them by hand.
- To read what happened in a session. Use `eng-mode`, whose understand playbook does that.

## Where the note lives

`COLLECT_PROMPTS_NOTE` names it, or `--note FILE` for 1 run. The default is `~/notes/prompts.md`. It must
sit in a git repo of the user's own with its own `user.email`, since each write is committed there. Keep
that repo private: prompts hold names, plans and paths. `COLLECT_PROMPTS_TZ`, such as `Europe/Paris`,
adds a local time to each heading.

## Run it

Preview, read the preview, and write:

```bash
python3 ${CLAUDE_SKILL_DIR}/scripts/collect_prompts.py --project "My Project" --label my-session \
  --dry-run
python3 ${CLAUDE_SKILL_DIR}/scripts/collect_prompts.py --project "My Project" --label my-session
```

- `--project` and `--label` make the heading. Reuse the heading a section already has, so the rerun
  replaces it instead of adding a second one.
- `--transcript FILE` reads another session. The default is this session's, found from
  `CLAUDE_CODE_SESSION_ID` under `~/.claude/projects/`.
- `--min-words N` keeps prompts of more than N words (default 50).

The write prints 1 line: the counts, the commit, and what `prose-lint` said about the section.

## What it guarantees

- **Only typed prompts.** It keeps `user` entries from a person and messages they queued while the
  agent worked. Hook output, skill bodies, summaries, scheduled prompts, task notifications and other
  agents' messages are left out. A queued draft they pulled back to edit never counts, only what they sent.
- **1 format.** An intro with the date range and "N of its M prompts run over L words", then each
  prompt oldest first under `### <UTC>Z, <N> words`, in a `text` fence longer than any
  fence inside it. Slash commands show as the command and its words. Images are not copied.
- **No other section changes.** It reads the note right before writing, finds sections by `## `
  lines outside code fences, and refuses when any other section or the text above them would change.
  It bumps `updated:` in the front matter, and creates the note with front matter when it is missing.
- **No secrets.** A prompt holding a credential-shaped value is refused, by prompt time and shape,
  without printing the value. The shapes come from `outbox_shapes.py` beside `prose-lint`, so
  there is 1 list to keep.
- **Lint and commit.** `prose-lint` runs on the section before the write, and a failure refuses it.
  The note is committed by path in the note's repo. Nothing is pushed.
- **Commit identity.** Before the write it refuses when the note's repo has no `user.email` of its own,
  or when `git-identity-guard` denies a commit there. That hook reads only Bash command text, so it
  never sees this script's commit, and the script asks it directly. It also refuses without `jq`,
  which the hook needs to judge anything, or with a `GIT_AUTHOR_*` or `GIT_COMMITTER_*` name or
  email in the environment, which the hook never reads.

## Leaving a passage out

The script cannot recognise text the user would rather not keep, so read the preview.
To leave a passage out, name the prompt by the time in its heading:

```bash
python3 ${CLAUDE_SKILL_DIR}/scripts/collect_prompts.py --project "My Project" --label my-session \
  --omit 2026-12-20T09:00:00Z "The customer is...by Friday." "names a customer"
```

- The passage is `N` or `N-M` for lines of the prompt, or `first words...last words`, which must
  match exactly 1 passage.
- The quote shows `[passage left out: <reason>]` where it was cut.
- The section keeps an HTML comment with the span and a 12-character digest of the cut text, never the
  text, so every rerun cuts the same passage and refuses when the prompt no longer matches.
- Omitting the lines that hold a secret is also how to get past the secret refusal.

## Gotchas

- Text another agent adds under this section's heading, without a `## ` heading of its own, is part
  of the section, so a rerun replaces it.
- Queued prompts carry the time the agent received them, which can sit a few seconds off the time
  they were queued.
- A heading that 2 sections share is refused. Merge them by hand first.
- Run the tests after any change: `python3 ${CLAUDE_SKILL_DIR}/scripts/test_collect_prompts.py`.
  They need `prose-lint`, `git-identity-guard`, `jq` and `git` on PATH.
- A copy of this skill needs eng-mode beside it at `../eng-mode`, and `prose-lint`,
  `outbox_shapes.py`, `git-identity-guard` and `jq` installed, or it refuses every run.
