# dotfiles

My macOS development environment and my AI coding setup: zsh, Neovim, tmux, terminals and a tiling
window manager, plus the rules, skills and safety hooks my coding agents run on. Managed with GNU
Stow, for Apple Silicon.

## Install

```bash
git clone https://github.com/ZoneMix/dotfiles-public.git ~/dotfiles
```

```bash
cd ~/dotfiles && ./install.sh
```

It installs Homebrew and the packages in `Brewfile`, clones the shell and tmux plugins, symlinks the
configs into your home folder, installs the scripts in `system/local-bin/` with 5 launchd jobs, and
adds the skills and hooks to the coding agents you have. Files it would overwrite are moved to
`~/.dotfiles-backup/` first.

Afterward:

1. Set your name and email in `git/.gitconfig`.
2. Put secrets and machine-specific settings in `~/.profile.local` (created from
   `templates/profile.template`).
3. Run `gh auth login`.
4. Read `agents/.agents/AGENTS.md` and change what isn't how you work. Every agent reads it.

Want only one piece? Stow a single package:

```bash
stow --no-folding --dir ~/dotfiles --target ~ nvim
```

## What's inside

| Folder | What it configures |
|---|---|
| `shell/`, `zsh/` | zsh, prompt, aliases and helper functions (age and GPG encryption, history formatting) |
| `nvim/` | Neovim with LazyVim |
| `tmux/` | tmux with vim-style panes and a status line |
| `kitty/`, `ghostty/`, `cmux/`, `rex/` | terminals |
| `wm/` | yabai, skhd, spacebar |
| `git/` | git defaults, with GitHub auth through `gh` |
| `agents/`, `claude/`, `pi/` | the rules every coding agent reads, and Pi's skill watcher |
| `plugins/` | the agent skills |
| `system/` | agent hooks and helpers, and the launchd jobs |
| `Brewfile` | every package and app |

Review `system/local-bin/` before installing: the cleanup scripts move or delete old files on
a schedule, and `rex-reap` closes empty Rex sessions that agents started.

## The agent setup

### Skills

`eng-mode` is the 1 entry for engineering work. It reads your rules and where the project stands,
picks a playbook, and runs the agents and checks the task needs. The others are `frontend-craft`,
`challenge-estimate`, `collect-prompts`, `socratic-tutor`, `plain-writing` and
`local-emulation-validation`. See [plugins/README.md](plugins/README.md) for how each harness loads them.

`eng-mode` also learns from you. Ask it to recall, correct, reflect or automate, and it keeps what your
own work teaches in a private file on your machine. That file starts empty. A lesson that comes back a
second time is due to become a check, so the same mistake can't happen again.

`collect-prompts` saves the long prompts you typed in a session to a note of your own. It ships with no
prompts in it.

### Safety hooks

Each hook stops or warns about 1 mistake agents have made, and its message says what to do instead.
They cover here-documents, `pkill`, in-place edits, `git stash`, skipped commit hooks, git writes after
a `cd`, plumbing commits, wrong commit identities, pushes, printed secrets and browser windows that
steal focus. `prose-lint` checks what agents write for people.

The installer wires them into `~/.claude/settings.json`, and keeps a `.bak` copy. To drop 1, remove
its entry from `system/claude-hooks.json` and from your settings. 3 need a local file before they
do anything more than warn:

| Hook | File | What it holds |
|---|---|---|
| `push-guard` | `~/.agents/push-approvals.local` | what agents may push, per repo (see `templates/`) |
| `git-identity-guard` | `~/.agents/identity-deny.local` | names and emails that must never commit |
| `eng-mode-guard` | `~/.agents/eng-mode-guard.local` | the line `mode enforce` |

### Browser windows for agents

`agent-open-url` opens a page on a display you set aside for agents and leaves your focus alone. It
needs yabai and 1 setting in `~/.zshenv.local`:

```bash
export AGENT_DISPLAY_UUID=<uuid from: yabai -m query --displays>
```

`ardia-tab`, `ardia-profile` and `ardia-park` do the same for the Ardia browser, with 1 profile per
project.

## License

MIT. See `LICENSE`. Skills that adapt other people's work credit it in their own `NOTICE.md`.

## Documentation

- Human guide index: [docs/README.md](docs/README.md)
- Agent entry point: [AGENTS.md](AGENTS.md) and [docs/agents/issue-tracker.md](docs/agents/issue-tracker.md)
