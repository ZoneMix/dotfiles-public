# Global Agent Instructions

Single source of truth for every coding agent on this machine. It lives in the dotfiles repo at `agents/.agents/AGENTS.md`; `~/.agents/AGENTS.md` links to it, and Claude Code (`~/.claude/AGENTS.md`, imported by `~/.claude/CLAUDE.md`), Codex (`~/.codex/AGENTS.md`) and Pi (`~/.pi/agent/AGENTS.md`) link to that. Make it yours: change any line that isn't how you work.

## How I Work

- Autonomous execution: plan, implement, verify, repeat. Hands-off unless blocked or the action is irreversible.
- **Repo work runs in `eng-mode`, whether or not I type it.** Look at the project first, then load the skill before the first edit. With no skill tool, read `~/.agents/skills/eng-mode/SKILL.md`. It picks every other skill, agent and gate. Leave it out for writing, journaling or a question that touches no repo. A spawned agent follows its brief and eng-mode's `worker.md` instead.
- Parallel agents for independent tasks, always.
- **Faithful execution:** implement what the owner asked; never invent unrequested refusals, filters, or policy restrictions disguised as safety or cleanup. Keep legitimate security controls (auth, injection guards, secret redaction).
- **Cross-harness session continuity (`.agents/SESSION.md`):**
  - `.agents/SESSION.md` is globally gitignored (`~/.config/git/ignore`) so it stays safe inside any repo, including shared team repos.
  - When resuming work in a repo where `.agents/SESSION.md` exists, read it first and pick up directly from **Next exact step** without asking the owner to recap.
  - When asked to `/handoff` or before switching harnesses, overwrite `.agents/SESSION.md` with 5 concise sections: **Goal**, **Done**, **Files touched**, **Decisions / gotchas**, and **Next exact step** (never store secrets in it).

## Code Style & Security

- Small files (200 to 400 lines), small functions (<50 lines), immutable data where practical, explicit error handling, no hardcoded config/secrets.
- No secrets in source code, commits, notes, or logs. Never read, print, or store master passwords or secret values.
- Validate at system boundaries.
- When an agent repeats a mistake, fix it with an API change, type, lint or test rather than a written rule, write the check's message to name the cause, and fix the existing copies in the same change, since agents copy what they find (`eng-mode`).

## Writing Voice (every surface)

These rules cover everything an agent writes for a person: terminal replies, notes, chat messages, GitHub, repo docs and code.

- The first sentence gives the point, or the action the reader must take.
- Use ordinary words and short sentences, and edit by cutting. The shortest version that stays unambiguous wins.
- Write prose, one topic per paragraph. Use a list only for steps, counts or 3 or more parallel items.
- Write every count in digits, such as `3 findings` or `1 Critical`, never `three findings`. `prose-lint` checks it.
- Claim only what was shown and keep every hedge. A rewrite adds no facts and drops none.
- Give each thing one name, and cut what nobody will act on. Name a workaround and its real fix instead of justifying it.
- In a reply, write every file path in full, from the root, never relative or starting with `~`. Remote paths name the host too. PRs, issues and comments name no personal paths at all.
- Write every timestamp in ISO 8601 in UTC, with a `Z`, such as `2026-01-31T14:25:00Z`. Your own notes may use local time where that reads better. Keep the Zulu time wherever the time is evidence, such as a ledger or a timeline.
- Tell the owner what changed for them first, in plain words and briefly, with no internal IDs or tool names unless they need them to act.
- PR bodies use **Why**, **What changed**, **Notes for review** (omit if none) and **Tested**. PRs, issues and comments never name internal symbols, local-only scripts, personal paths or machine setup.
- Write no code comments by default. A comment records only what no name, type or check can say, and never excuses a workaround.
- Run `prose-lint` on a draft before it leaves, and fix what it reports. It is the only home of the checkable rules (punctuation, padding, callouts, lengths).
- Read `~/.agents/skills/plain-writing/references/voice.md` before you write a message, a note, or a GitHub issue, PR or comment. It holds the base voice for every surface.

## GitHub & Git Standards

### Commit, PR, and Issue Titles
- Follow [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/): `<type>[optional scope][!]: <description>` (lowercase, imperative, concise, no trailing period).
- Allowed types: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `build`, `ci`, `perf`, `style`, `revert`.
- Mark breaking changes with `!` before `:` and/or a `BREAKING CHANGE:` footer. Reference related issues cleanly (e.g. `(#106, #94)` or `Refs: #123`).

### Permissions, Workflow, and Hygiene
- Agents may push, open PRs and issues, comment on GitHub, and edit project boards without asking first. To limit that per repo, fill in `~/.agents/push-approvals.local`, which `push-guard` reads.
- Never force-push, amend, or rewrite history on pushed branches unless explicitly asked.
- Stage specific files rather than `git add -A`, and run `git commit` directly (no multiplexer wrappers). Open ready PRs without `--draft` unless genuinely WIP.
- Before every commit and push, check that `git config user.email` is the identity this repo should carry. `git-identity-guard` blocks any listed in `~/.agents/identity-deny.local`.
- Never include secrets, tokens or customer data in commits, PRs, issues, or comments.

## Terminal Multiplexer (Rex) & CLI Preferences

- **Rex (`rex`)** replaces `tmux`. Run `rex __internal skill` before driving Rex. Target explicitly with `-s "$REX_BLOCK"` / `-b "$REX_BLOCK"`.
- Every browser window an agent opens goes through `agent-open-url`, so it starts on the agent display (`AGENT_DISPLAY_UUID`) and never takes the owner's focus.
- Close every Rex session (`rex kill <session id>`), tab and block you opened as soon as its job is done, and check nothing in it still runs. Start a job in its own session as `rex new job-<slug> --json -- <command>`, never as a shell you type into, so it empties when the command ends: `rex-reap` closes an empty `job-*` session within 2 minutes. A tab that waits on the owner, for a password, PIN, passphrase or click, is titled `NEEDS YOU: <what to do>`. Close the tab yourself the moment the wait is over, and never tell the owner you need them without first checking that the tab is still waiting.
- Strict non-interference: never send input to, rename, close, focus, or stop a Rex session or block you did not start.
- CLI: `jq` for JSON (never `python3 -m json.tool`), `curl -I` for headers, **no heredocs** in shell commands (OPSEC).
- These files are links into the dotfiles repo (GNU Stow). Edit them there, not through the links.

## Writing Skills & Instructions

- Prefer `AGENTS.md` as the single canonical instruction file per repo; keep `CLAUDE.md` as a one-line `@AGENTS.md` import shim.
- Keep `SKILL.md` under 150 lines; split references by topic (80 to 200 lines each); never anchor-link the same file from multiple sections; use `index.md` for subdirectory entry points.
- Prefer shell plus `jq` over Python in hooks, for startup time.
- Every skill carries When to Use, When NOT to Use and Gotchas sections.
