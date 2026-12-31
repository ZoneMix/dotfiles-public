# New repo

For a repo that is new, or has no harness, lint, types or CI. The first hour of static checks is in
[bootstrap](../references/bootstrap.md), and a project the owner approved starts with
`scripts/new-project.sh`. The rest of this playbook makes the repo safe for unattended agents.

A harness is everything that shapes and limits the agents working in a repo: the constitution they read, the rules it points to, the settings that confine their commands, the hooks that catch mistakes early, the gate that proves their work, and the server that guards the main branch. This playbook builds one in an order where each layer exists before anything leans on it.

One distinction organizes all of it. A boundary holds whatever a command says: Claude Code's sandbox, enforced by the operating system, and branch protection on the git server. A tripwire reads the command text and explains itself before anything runs: the hooks. Text matching can always be outrun by an interpreter, an alias or a wrapper, so a tripwire never carries the weight of a boundary, and nobody widens the sandbox because a hook covers the same case.

A repo whose harness already passed this audit is left as it is. For 1 setting or permission rule,
use the harness's own config skill, and for the application's own security, a security review.

## Steps

Write `docs/project-goals.md` from [the template](../templates/project-goals.md) alongside step 1, since
every later choice leans on it.

1. Settle the grant and gather the facts. The decisions belong to the repo owner: which branches agents may push and to which remote, whether they may open PRs or comment, what they may never merge, and which data must never enter the repo. The facts are yours to find: read the build files, lockfiles and any CI config to list the hosts the dev loop downloads from, the paths it writes outside the checkout, and whether it needs docker. Before the first commit, set each clone's local `user.name` and `user.email` to the identity the repo requires. Have the tracked hooks refuse any other email domain when refs update and again in `pre-push`, tag taggers included. The refs check needs a reference-transaction hook, since cherry-pick, revert and rebase skip `commit-msg`. Done when every item has either the owner's answer or a file you read it from.

2. Write the constitution. AGENTS.md is the one canonical instruction file: what the project is, its invariants, its data classes, the standing grant word for word, how a ticket becomes a PR, the local gate, the conventions, and pointers to the rules. It also keeps a rule-to-enforcer table whose rows claim no more than each check does. CLAUDE.md holds the single line `@AGENTS.md`, and AGENTS.local.md holds machine-specific context and stays gitignored. Put each detailed topic in its own file under `.claude/rules/` and point to it from AGENTS.md instead of repeating it. Layout, the `.gitignore` lines and the `.agents/skills` symlink are in [constitution-and-rules](../references/harness/constitution-and-rules.md). Done when a fresh agent reading only AGENTS.md can tell what it may do without asking.

3. Configure the boundary in `.claude/settings.json`. Make the sandbox fail closed, deny reads of credential stores and secret files, allow writes only where the toolchain must write, and allow only the hosts from step 1. Mirror every denied read path as `Read` and `Edit` deny rules, because the file tools follow permission rules rather than the sandbox. Keep the allowlist narrow: exact commands, `npm ci` rather than `npm install`, and every docker command under `ask`, since docker runs outside the sandbox. The settings, a skeleton and the review checklist are in [sandbox-and-settings](../references/harness/sandbox-and-settings.md). Done when every allow rule names a command whose unattended worst case you can state, and every host and write path has a recorded reason.

4. Add the tripwire hooks and their tests. A typical set is a Bash guard that also covers the Monitor tool, a file-tool guard, a SessionStart hook that loads the handoff and warns about missing setup, and a Stop hook that runs the fast gate. Each hook gets JSON test cases, at least one blocked and one allowed, and one runner replays them all. Hook design, the case format and the runner are in [hooks-and-tests](../references/harness/hooks-and-tests.md). Done when the runner passes, and it fails whenever a hook lacks a blocked or an allowed case.

5. Make the gate local and hard to skip. One command, such as `make gate`, runs the hook tests, the lints and the test suite, and a pre-push hook in a tracked `.githooks/` folder runs it. Before the first feature, work through the first hour in [bootstrap](../references/bootstrap.md). That file owns the static checks, the entry point, the pre-push hook and the path map, each with a planted proof. Keep heavy suites nightly. Then check the gate against the gate checklist in [hooks-and-tests](../references/harness/hooks-and-tests.md). A human enables that hook once per clone with `git config core.hooksPath .githooks`, because the sandbox protects `.git/config`, and the SessionStart hook warns until it's done. Done when the gate passes from a clean clone and its output is what a PR attaches as proof.

6. Run the mandatory audit. Scan `.claude/` with a harness scanner such as AgentShield, check that every restriction in the constitution, rules, hooks, skills and memory files traces to a decision the owner made, and replay a bypass-probe corpus against the hooks. The method and the pre-flight checklist are in [audit-and-probes](../references/harness/audit-and-probes.md). Done when every probe that got through is fixed and added as a test case, or written down as legitimate or as covered by the sandbox or the server.

7. Protect the server before any agent pushes. Before an agent token exists, protect main so changes arrive only through pull requests with a required human review, with force pushes and deletion turned off. Scope the agents' token to this one repo with no admin rights, and add rules for the agents' branch namespace. Done when the owner has confirmed each setting on the server.

8. Set the user-level switches before unattended runs. `sandbox.network.strictAllowlist` has no effect in a repo's settings, and `sandbox.allowUnsandboxedCommands: false` only holds against a repo when it comes from user or managed settings or `--settings`. Ask the user to set `strictAllowlist: true` and `allowUnsandboxedCommands: false` in their user or managed settings, or to approve your setting them. Done when the user's settings hold both, set by their hand or with their approval.

9. Record the layering as an ADR. Write what each layer stops, what it can't see, the residual gaps from the audit, and the checklist from step 6, so a future agent learns why the hook is not the boundary. Done when the ADR index lists it and AGENTS.md points to it.

## Gotchas

- A session started in another repo loads that repo's hooks and settings, not these. Start agent sessions from a checkout of this repo, and keep the guards that must hold anyway in git hooks and the gate.
- Read a hook's pass as no opinion. A command that gets through is never thereby permitted, and a hook covering a case never justifies a wider sandbox.
- Docker runs outside the sandbox. An agent that can edit a compose file or a Dockerfile can mount host paths or reach any host through the daemon, and hooks don't read compose files. Exclude only the exact compose subcommands the loop needs, run them against the repo's own compose file, keep them under `ask`, and treat compose files as review paths. Excluding `docker *` would hand every docker command full access.
- The sandbox covers shell commands only. Claude's file tools, WebFetch, MCP servers and the hooks themselves run outside it with the user's full access, so the deny rules and the file guard are the only checks on the file tools, and hook code deserves the same review as production code.
- A repo's allow rules apply only after the workspace is trusted, while deny rules, ask rules and the sandbox apply at once. Test the harness in a trusted workspace before concluding that an allow rule works.
- `allowLocalBinding`, which macOS needs for tests that listen on loopback, opens every loopback port to sandboxed commands, including SSH port forwards and local gateways. Close what a build shouldn't reach before an unattended run.
- On Linux the sandbox honors a `denyRead` wildcard only after the first directory, so pair each root pattern with a home-relative `~/**/` one.
- `npm install` can resolve new versions and rewrite the lockfile, while `npm ci` installs exactly what the lockfile pins and fails on drift. Install scripts still run under `npm ci`, so review them in the PR that adds a dependency. The same reasoning applies to other ecosystems.
- Keep build caches read-only to the sandbox. A sandboxed command that can write the cache could plant output that later unsandboxed builds trust. A cold cache then needs one human build outside the sandbox.
- Some CLIs, including `gh` and Go-built tools, may fail TLS verification under the macOS sandbox. If publishing needs them excluded, they can reach any host, which is why server-side protection is required rather than optional.
- Guard hooks fail closed. Set `onFailure: "block"` on them, and have them block when `jq` or their input is missing, so a broken guard stops work instead of waving it through.
- Agents copy the examples in the references. After editing one, run [scripts/test-harness-examples.sh](../scripts/test-harness-examples.sh), which parses each json fence, runs shellcheck on each shell fence, and fails a docker exclusion that no ask rule covers.
