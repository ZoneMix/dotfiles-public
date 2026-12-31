# Voice

This file is the base voice for every surface the owner and their readers see: replies in the
terminal, notes, logs, messages, GitHub, repo docs and code. Read it first, then the rules
of the surface you are writing for, which add to it and never restate it. `prose-lint` is
the only home of the rules a script can check, such as punctuation, padding phrases,
callouts, lengths and counts in digits (`3 findings`, never `three findings`), so run it on
the draft rather than checking those by eye.

## Sound like a person

Use whole sentences and short paragraphs that carry the point along. A good finding reads
like a short essay: the claim, the evidence for it, and what follows.

Avoid the tics that make text read as generated. Stacks of bullets with bold lead-in
labels, lines shaped like "Label: fragment", tables where a sentence would do and clipped
summaries all push the reader to reassemble the meaning themselves. Use a list when the
content really is a list, such as affected hosts or numbered steps, and a table for
reference material such as a field mapping.

Keep the tone neutral. Leave out words that carry emotion, and never blame the
developers. "The endpoint returns the full configuration without authentication" is
enough. It does not need "alarmingly" or "carelessly".

Claim only what you showed. Describe outcomes such as privilege escalation or data
exposure rather than mechanisms such as overwriting bytes, and hedge completeness. Do not
write "full", "entire" or "complete" unless you proved exhaustiveness. Write "a large
portion of" or "the available" instead. Give each claim one hedge, never a stack such as
"may possibly", and never drop the one the evidence needs.

Before you call something a risk, say what the system is meant to allow, then what goes
beyond it. An admin creating OAuth clients is the product working. A stranger getting that
admin's code is the flaw. A sentence that would fit any product's report, such as "add
proper access controls", says nothing, so name the setting, route, client or number
instead.

Use the concrete word for the thing, not an abstract noun such as "surface", "primitive",
"vector" or "harness". "A way to overwrite any user's vault entry" says more than "a write
primitive". Terms of art keep their names, such as the CVSS attack vector and a product's
attack surface.

Pick one name for each thing and keep it through the whole piece. A defect that says
"signed sign-in", "sign-in" and "assertion" for one object, or "org" and "tenant" for one
scope, makes the reader wonder whether there are 2 things.

## Punctuation

`prose-lint` checks the banned marks. Rewrite the sentence it flags with a comma, a full
stop or a conjunction. Write Markdown only.

Swapping the dash for a colon is not a rewrite either, and no script can tell them
apart. A colon is right when it introduces a list of items, a quotation or a code token
that the sentence has announced, as in "the note records three things: the risk, the
exposure and the status." A colon is a dash swap when the words after it form a clause
that could stand as its own sentence and only explains or restates what came before, as
in "The issue is public: anyone can read it." Split that into 2 sentences or join it
with a conjunction.

## Technical tokens

Put every technical token in backticks so it cannot be misread or autocorrected. That
covers domains and hosts (`app.example.com`), IPs, tools (`curl`, `jq`), account and
resource IDs, parameters (`userId`), paths (`/api/download`), headers
(`Access-Control-Allow-Origin: *`), status codes (`HTTP 302`), commands and timestamps.

Timestamps are ISO 8601 in Zulu time, in inline code: `2026-07-29T02:30:00Z`. Approximate
times in a timeline take a leading tilde, as in `~2026-07-29T02:30Z`.

Commands and their output go in fenced code blocks. In notes, keep the output to the line
that proves the point and link the bulky evidence instead of pasting a full dump.

When you reference a file in a codebase, give the path relative to the repo root, not just
the file name, and add line numbers when you cite code. Keep code citations short. In a
reply to the owner, give every file as a full absolute path. Personal paths are fine there
because a reply stays on their machine, and write-ups keep the repo-relative paths.

## Length

Every surface has a length that works and a pull toward more. If a rewrite comes out
longer than the original, treat that as a signal to check the spec again rather than as
thoroughness.

## Replies to the owner

The owner reads replies in the terminal between other work. Open with what changed for them,
or what they have to do, in 1 or 2 sentences. Then give what they need to trust it, which is
where the work lives and what you checked, in plain words. Name a tool, an internal ID or
a file only when they need it to act. When a step waits on them, say which step and stop
there. End with your own slips, stated plainly.

## Repo docs

Repo docs are for the next reader who arrives with no context. Write down what they cannot
find by looking, such as the reason behind a choice or the gotcha no config confesses.
Leave lookups to the repo itself, since a copy of `--help` output or a script list goes
stale.

## Code comments

Write none by default. A better name, a type or a check carries most of what a comment
would say, and it cannot drift from the code. Keep a comment only for what none of those
can say, such as an outside constraint or the reason a simpler version fails. A comment
never argues that a workaround is fine. It names the workaround and the real fix.

## Before you hand it over

Run `prose-lint` on the draft and fix what it reports. Then read the draft once as its
reader. Check that every claim traces to evidence you captured, that nothing internal or
secret survived, and that the length fits the surface. A draft that fails any of those
goes back, however close the deadline.
