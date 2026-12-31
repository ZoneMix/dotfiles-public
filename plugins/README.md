# zonemix-skills plugin

Personal agent skills, shipped as one plugin so every harness shows them under one prefix:
`/zonemix-skills:eng-mode`, `/zonemix-skills:frontend-craft`, and so on. Engineering work needs only
`eng-mode`, which opens the playbook, skill or gate each task calls for. The skills live in
`zonemix-skills/skills/`. This folder is the marketplace root, with a manifest for each harness
(`.claude-plugin/`, `.cursor-plugin/`, `.agents/plugins/`).

The commands below assume the repo is at `~/dotfiles`. Change the path if yours differs. Start a new session in each harness afterwards so it picks up the skills.

## Claude Code

`scripts/configure-claude-plugins.sh` (run by `install.sh` on every install) registers the
marketplace and enables the plugin when `~/.claude/settings.json` and `jq` exist. The marketplace
is a local folder, so Claude Code reads each skill from this checkout, not from the versioned copy
under `~/.claude/plugins/cache/`.

## Codex, Pi and other harnesses

`scripts/configure-skill-links.sh` (run by `install.sh`) links each skill into `~/.agents/skills/`,
which Codex and Pi both read, and removes dead links named after these skills. Codex lists the
linked skills under the `zonemix-skills:` prefix. The script also removes Codex's installed copy
of the plugin, since that copy goes stale on every edit and Codex listed every skill twice.

## Cursor

The install script links the plugin into `~/.cursor/plugins/local/` when that folder exists.

## Grok

```sh
grok plugin marketplace add ~/dotfiles/plugins
grok plugin install ~/dotfiles/plugins/zonemix-skills --trust
```

Grok also lists the copy Claude Code installed, under the marketplace name `plugins`. That copy
is the versioned one, so it may lag the checkout until the `version` in the `plugin.json` files
goes up and Claude Code runs `claude plugin update zonemix-skills@zonemix-dotfiles`.

## Adding or changing a skill

Add or edit a folder with a `SKILL.md` under `zonemix-skills/skills/`, and run
`scripts/lint.sh`, which checks each skill's frontmatter and sizes and that the manifests agree.

- An edit reaches the next session of Claude Code, Codex, Pi and Cursor as it is saved.
- A new skill needs `scripts/configure-skill-links.sh` once, for Codex and Pi.
- A session that already loaded the skill is told by the `skill-watch` hook on its next prompt,
  which names the files that changed. Claude Code and Codex run it as a hook, and Pi through
  `pi/.pi/agent/extensions/skill-watch.ts`. Cursor has no such hook here, so its open sessions keep
  the old text until they restart.

`scripts/verify.sh` fails when a harness would read a stale or missing copy.
