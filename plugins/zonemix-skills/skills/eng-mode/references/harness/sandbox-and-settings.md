# Sandbox and settings

Claude Code's sandbox is the boundary for shell commands. The operating system enforces it (Seatbelt on macOS, bubblewrap on Linux) on every Bash and Monitor command and everything they start, whatever the command says. This file covers how to configure it, how to keep the permission allowlist narrow, and which settings only hold from user or managed scope.

## What the sandbox covers

It covers shell commands and their children. It doesn't cover Claude's file tools (Read, Edit, Write, Grep and Glob), WebFetch and WebSearch, MCP servers, hook commands, the status line command, commands the user types at the `!` prompt, the docker daemon, or anything listed in `excludedCommands`. Permission rules and the file guard hook cover the file tools, and the git server covers pushes that leave the machine some other way.

## Fail closed

Set three keys together. `sandbox.enabled: true` turns the sandbox on. `sandbox.failIfUnavailable: true` makes Claude Code refuse to start when the sandbox can't run, instead of quietly running commands unsandboxed. `sandbox.allowUnsandboxedCommands: false` makes Claude Code ignore the escape hatch, so a command the sandbox blocked can't be retried outside it.

The repo can carry that last key as a statement of intent, but only a value from user settings, managed settings or `--settings` holds against a project file that says otherwise.

## Filesystem

Sandboxed commands may read most of the machine by default, so deny what matters. Put credential stores, `.env*` files, key files, cloud CLI credentials, `~/.ssh`, `~/.aws` and any folder of protected data in `sandbox.filesystem.denyRead`. Write each pattern twice, once from the root (`/**/.env*`) and once from home (`~/**/.env*`), because on Linux a wildcard only counts after the first directory.

Writes default to the working directory and a temp directory. Add to `sandbox.filesystem.allowWrite` only what the toolchain must write, such as a module download cache or the npm cache, and record each reason in the ADR. Leave build caches read-only, because a writable cache lets a sandboxed command plant output that a later unsandboxed build trusts. When a tool needs one more directory, prefer `allowWrite` to `excludedCommands`, which keeps the tool sandboxed.

## Network

`sandbox.network.allowedDomains` holds only what the dev loop needs, each with a reason. The usual set is the language's module proxy and checksum database, the package registry that lockfile installs use, a container registry with its token service and blob store, the git server, and loopback names for dev servers. The registry entries matter only when a sandboxed client talks to the registry, since image pulls run in the docker daemon. A repo whose tools touch test targets adds the range's reserved names, such as the RFC 2606 `.test` names. The list takes names, wildcards and single addresses but not CIDR ranges, so address ranges stay with the hooks.

Hosts outside the list prompt in the default permission mode and are allowed in `bypassPermissions` mode. Only `strictAllowlist`, set from user or managed scope, turns them into a refusal in every mode.

On macOS, tests that listen on loopback need `sandbox.network.allowLocalBinding: true`. It opens every loopback port to sandboxed commands, including SSH forwards and local gateways, so close those before an unattended run.

## Excluded commands and docker

Docker can't run inside the sandbox, and anything in `excludedCommands` runs with the user's full access. Exclude only the exact docker subcommands the loop needs, run against the repo's own compose file without `-f` or `--project-directory`. Excluded commands still go through the permission flow, so adding `Bash(docker compose *)` to `ask` makes every compose run wait for a human. Excluding `docker *` would hand every docker command full access, including a container that mounts the host's root.

## Permission rules

An allow rule says that the worst case of that command is acceptable with nobody watching. Allow exact, bounded commands: the gate and its parts, the test and lint targets, the hook test runner, read-only `git` and `gh` subcommands, and the few writes the workflow needs, such as `git add`, `git commit`, `git worktree add` and creating a branch. Allow `npm ci` and leave `npm install` out.

Put under `ask` anything that runs code nobody reviewed or that runs outside the sandbox, such as `docker compose *`, `go run *` and `npm run *`. Put under `deny` the same secret paths as `denyRead`, written as `Read(...)` and `Edit(...)` rules, plus anything the grant forbids outright, such as `Bash(gh pr merge *)`.

Broad rules defeat the point. `Bash(npm *)`, `Bash(git *)`, `Bash(docker *)`, `Bash(curl *)` and any wildcard after an interpreter or a shell, such as `Bash(python3 *)` or `Bash(bash *)`, each allow nearly everything.

A repo's allow rules apply only once the user trusts the workspace. Deny rules, ask rules and the sandbox apply immediately.

## A skeleton

Replace each placeholder with a real value and record its reason in the ADR. The hook wiring lives in the hooks reference.

```json
{
  "sandbox": {
    "enabled": true,
    "failIfUnavailable": true,
    "allowUnsandboxedCommands": false,
    "excludedCommands": [
      "docker compose up *",
      "docker compose down",
      "docker compose ps *",
      "docker compose logs *",
      "docker ps *",
      "docker logs *"
    ],
    "filesystem": {
      "allowWrite": ["<module download cache>"],
      "denyRead": [
        "/**/.env*",
        "~/**/.env*",
        "/**/*.kdbx",
        "~/**/*.kdbx",
        "~/.ssh",
        "~/.aws"
      ]
    },
    "network": {
      "allowLocalBinding": true,
      "allowedDomains": [
        "<module proxy>",
        "<checksum database>",
        "<package registry>",
        "<git server>",
        "<loopback name>"
      ]
    }
  },
  "permissions": {
    "allow": [
      "Bash(make gate)",
      "Bash(make test)",
      "Bash(npm ci)",
      "Bash(git status *)",
      "Bash(git diff *)",
      "Bash(git log *)",
      "Bash(git add *)",
      "Bash(git commit *)",
      "Bash(git worktree add *)"
    ],
    "ask": ["Bash(docker compose *)", "Bash(docker ps *)", "Bash(docker logs *)", "Bash(npm run *)"],
    "deny": [
      "Read(//**/.env*)",
      "Edit(//**/.env*)",
      "Read(~/.ssh/**)",
      "Edit(~/.ssh/**)",
      "Read(~/.aws/**)",
      "Edit(~/.aws/**)",
      "Bash(gh pr merge *)"
    ]
  }
}
```

## Settings only user or managed scope can hold

Two switches matter before agents run unattended, and a repo can't make either one hold. `sandbox.network.strictAllowlist: true` has no effect in `.claude/settings.json` or `.claude/settings.local.json`; from user or managed settings, it makes the sandbox proxy refuse every host outside the allowlist in every permission mode. `sandbox.allowUnsandboxedCommands: false` holds against a project's `true` only when it comes from user settings, managed settings or `--settings`.

Ask the user to add both to `~/.claude/settings.json` or to managed settings before the first unattended run, or to approve your adding them. Changing the user's own settings is their call, so it never happens as a side effect of setting up a repo.

## Reviewing a settings change

Treat every change to this file as a reviewed change, and record it in the guardrail ADR's consequences. For a new host, name the command that needs it and say why no narrower mechanism works. For a new write path, say whether anything outside the sandbox later trusts what lands there. For a new allow rule, state its worst case with nobody watching. For a new exclusion, say why `allowWrite` or `allowedDomains` can't keep the tool sandboxed.
