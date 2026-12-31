# OPSEC: Avoid Heredoc/EOF in Shell Commands

## The Problem

AI tools commonly generate shell commands using `<< 'EOF'` heredoc syntax for multi-line content. This is a security risk: **shell history files capture the full heredoc content**, including scripts, credentials, and configuration. Security researchers actively scan the internet for exposed history files and extract these embedded scripts.

This applies to ALL shell history files:
- `.bash_history` (Bash)
- `.zsh_history` (Zsh)
- `.local/share/fish/fish_history` (Fish)
- `.history` (generic)
- Any shell that records input to a history file

## Rule

**NEVER use heredoc (`<< 'EOF'`, `<< EOF`, `<<-EOF`) syntax in shell commands** that an operator might copy-paste into a terminal.

## Instead

Write content to files using the Write tool, `echo` with append, or `printf`:

```bash
# WRONG — entire script captured in bash history
cat << 'EOF' > /tmp/report.py
import requests
r = requests.get("https://api.example.com/report", timeout=10)
print(r.text)
EOF

# RIGHT — write via tool, then reference
# Use the Write tool to create /tmp/report.py, then:
python3 /tmp/report.py

# RIGHT — if shell is the only option, use echo with redirect
echo '#!/bin/bash' > /tmp/script.sh
echo 'du -sh "$1"' >> /tmp/script.sh
chmod +x /tmp/script.sh
```

## Exception

The ONLY acceptable heredoc use is in **git commit messages** (which are not captured in bash history the same way):

```bash
git commit -m "$(cat <<'EOF'
Commit message here
EOF
)"
```

## Applies To

- All skills (commands in SKILL.md and references/)
- All generated scripts and examples
- Any command an operator might paste into a terminal

## Why This Matters

- `.bash_history` files are indexed by search engines when servers are misconfigured
- Exposed history reveals: internal hosts, credentials and how you work
- Heredocs embed entire scripts inline — a single history leak exposes all of them
