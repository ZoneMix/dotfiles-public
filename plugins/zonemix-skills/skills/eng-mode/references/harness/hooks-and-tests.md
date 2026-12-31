# Hooks and their tests

The hooks are the tripwire. They read each tool call before it runs, stop the mistakes they can see, say why in a sentence, and ask a human when a command hides what it will run. They are never the boundary, because the program decides what happens and a hook only sees its command line.

## The usual set

| Hook | Event and matcher | Job |
| --- | --- | --- |
| Bash guard | `PreToolUse`, `Bash\|Monitor` | Blocks what it can see and asks when a command hides what it runs. Monitor runs shell commands too, so it needs the same guard. |
| File guard | `PreToolUse`, `Read\|Edit\|Write\|MultiEdit\|NotebookEdit\|Grep\|Glob` | Denies secret paths and edits to generated files after folding `.` and `..` and resolving symlinks, and checks both the root and the glob of a search. |
| Session start | `SessionStart`, `startup\|resume\|clear\|compact` | Prints the handoff, the ticket frontier, the data-classification reminder, and warnings such as an unset `core.hooksPath`. |
| Post edit | `PostToolUse`, `Edit\|Write\|MultiEdit` | Formats and lints the edited file quickly, with a slower `async` sibling for heavier checks. |
| Stop | `Stop` | Runs the fast gate when the working tree changed, and reports the result without blocking the stop. |

Wire them in `.claude/settings.json`:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash|Monitor",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/guard-bash.sh\"", "timeout": 15, "onFailure": "block" }]
      },
      {
        "matcher": "Read|Edit|Write|MultiEdit|NotebookEdit|Grep|Glob",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/guard-files.sh\"", "timeout": 15, "onFailure": "block" }]
      }
    ],
    "SessionStart": [
      {
        "matcher": "startup|resume|clear|compact",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/session-start.sh\"", "timeout": 30 }]
      }
    ],
    "Stop": [
      { "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/stop.sh\"", "timeout": 150 }] }
    ]
  }
}
```

## What the Bash guard blocks

Block what is both visible and certainly wrong here. In a typical harness that means here-documents, whose bodies shell history keeps, with whatever exception the owner's rules allow; secrets on a command line; signed cloud CLI calls and credential exports; pushes outside the standing grant; any push or merge rerouted through config overrides, aliases or plumbing; `--no-verify`; pull request merges and approvals; and writes to generated files. A repo whose tools touch targets also blocks network tools aimed outside an allowlist file, including through proxies, resolver overrides, raw `/dev/tcp` sockets and containers, along with callback listeners on public hosts.

## When it asks instead

Ask when a command hides what it will run, since the guard can't judge what it can't read. That covers a program name built at run time from a variable, an escape, a glob or a brace expansion; `eval`; `env -S`; `xargs` or `find -exec` wrapped around a guarded tool; `make --eval`; an alias; and any syntax the tokenizer doesn't parse. An ask costs a human a few seconds and turns an unknown into a decision.

## How to build the guard

Tokenize each command once with a real shell lexer, so quoted text, comments and here-document bodies are never mistaken for commands, while `$(...)`, backticks, `${...}`, arithmetic, `bash -c` and the arguments of `eval` are checked as commands of their own. Split the checks into small sourced files by topic, such as git, gh, secrets, network, containers, paths and wrappers. Keep the lists they consult, such as allowed hosts and generated paths, in tracked data files beside them rather than inside the code.

A block exits 2 with the reason on stderr. An ask exits 0 and prints PreToolUse JSON on stdout, built with `jq` so the reason is escaped properly:

```sh
jq -n --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
```

Every message says, in one sentence, why the call stopped and what to do instead. Write the hooks in bash 3.2 with `jq`, which run on a stock Mac, and lint them with shellcheck in the gate.

A hook that runs git only to read state, such as the SessionStart hook, calls `git --no-optional-locks`. A timeout that kills plain `git status` can leave `.git/index.lock` behind, and every commit and merge then fails until someone removes it.

## Test cases

Each topic gets a JSON file of cases under `.claude/hooks/tests/cases/`, and each case looks like this:

```json
{
  "name": "blocks a push to main",
  "hook": "guard-bash.sh",
  "verdict": "blocked",
  "input": {
    "hook_event_name": "PreToolUse",
    "tool_name": "Bash",
    "cwd": "@PROJECT@",
    "tool_input": { "command": "git push origin main" }
  },
  "expect": { "decision": "deny", "contains": "standing grant" }
}
```

`verdict` is `blocked` or `allowed`, and it feeds the coverage rule below. `expect.decision` is `deny`, `ask` or `allow` for PreToolUse hooks and `block` or `pass` for the others. `contains` and `not_contains` take a string or a list and are matched against everything the hook printed.

Optional fields give a case what it needs around it. `requires` lists tools whose absence skips the case, `files` writes files into the case project, `stubs` puts fake executables first on `PATH`, `env` sets variables, and `setup` runs shell lines in the case project first. In strings, `@PROJECT@` and `@HOME@` stand for the case project and its home directory.

## The runner

One script replays every case, and the gate calls it. It should:

- run each case in a fresh temporary project with its own `HOME`, holding copies of the data files the hooks read, while the hooks themselves run from the checkout;
- read the decision from the exit code and the output, where exit 2 is deny or block, exit 0 with JSON is whatever the JSON says, exit 0 with no JSON is allow or pass, and anything else is a failure;
- build fake secrets at run time from fragments and substitute them for placeholders such as `@SECRET_TOKEN@`, so no secret-shaped string sits in the repo and secret scanners stay quiet;
- run the case files in parallel, print each failure and skip with what the hook said, end with a count line, and exit nonzero on any failure;
- fail when any hook lacks at least one blocked case and one allowed case.

Add the runner to the allowlist and to the gate, for example as `make hooks-test`.

## The gate checklist

Git exports `GIT_DIR` and its siblings to every hook it runs. A test that the pre-push hook starts, and that builds a scratch repo, then acts on the real one. The hook runs the gate under `env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_PREFIX -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES`, and a gate case runs it with a stray `GIT_DIR` to prove it.

Check each of these before the gate guards unattended work:

- Output never lands under the temp folder. The gate writes each run's output to a durable folder it names. It refuses a folder under `/tmp` or `$TMPDIR`, which a reboot empties.
- Guards set the exit status. A check added to a suite fails the run's exit code from a record nothing clears. Its tests assert that exit code, never the printed report.
- Mutants build in a cache scoped to the run and removed on every exit path, never in the shared build cache.
- Pinned images are pulled by digest. The gate pulls a missing pin by its `@sha256:` digest instead of failing. Disk cleanup keeps every pin the repos hold.
- Timeouts kill the process group. Each timed run starts in its own session, and a timeout sends TERM and then KILL to the group. Whatever owns a container removes it on TERM.
- Git's variables are unset when a hook runs the gate, as above.

## Cases that earn their place

Pair every blocked case with its nearest allowed neighbor, such as a blocked push to main beside an allowed push of an agent branch, so an over-broad guard fails a test too. Name each case by the behavior it proves, starting with "blocks", "asks when" or "allows". Every probe that got through in the audit becomes a regression case once it's fixed. Keep the whole suite to a few seconds on a laptop, so the Stop hook and the gate can run it freely.
