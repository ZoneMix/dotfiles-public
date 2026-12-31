"""Split a Bash command into simple commands, and read the cd targets and git calls in them.

Shared by cd-git-guard, stash-guard, commit-guard, secret-read-guard and approvals-guard. Text inside
quotes stays one word, so a git command quoted for ssh, bash -c or a commit message is never read as a
local call. commands() also opens $(...) and backticks, which run even inside double quotes. shell_script()
gives the script of a sh -c for a guard to read one level down, and expanded_segments() replaces the session
shell's aliases with what they run.
"""
from __future__ import annotations

import glob
import os
import re
import shlex
from dataclasses import dataclass

OPERATORS = ("&&", "||", "$(", ";", "|", "&", "\n", "(", ")", "`")
SHELLS = {"sh", "bash", "zsh", "dash"}
KEYWORDS = {"if", "elif", "while", "until", "then", "do", "else", "!", "{"}
WRAPPERS = {"sudo", "env", "command", "nohup", "time", "exec", "nice"} | KEYWORDS
WRAPPER_VALUE_FLAGS = {"nice": {"-n"}, "time": {"-o", "-f"}, "env": {"-u", "-C", "-P"},
                       "sudo": {"-u", "-g", "-h", "-p", "-C", "-D", "-r", "-t", "-T", "-U"}}
ALWAYS_WRITES = {"add", "commit", "merge", "rebase", "reset", "checkout", "switch", "restore", "push", "pull",
                 "cherry-pick", "revert", "rm", "mv", "clean", "read-tree", "am", "update-ref",
                 "update-index", "filter-branch", "gc", "prune", "init"}
READS_WHEN_FIRST = {"stash": {"list", "show", "create"}, "worktree": {"list"}, "sparse-checkout": {"list"},
                    "submodule": {"status", "summary", "foreach"},
                    "remote": {"-v", "show", "get-url"}}
BRANCH_WRITES = {"-d", "-D", "-m", "-M", "-c", "-C", "-f", "-u", "--delete", "--move", "--copy", "--force"}
BRANCH_READS = {"-a", "-r", "-v", "-vv", "--list", "-l", "--show-current", "--contains", "--merged",
                "--no-merged", "--all", "--remotes", "--format", "--sort", "--points-at", "--no-color"}
TAG_READS = {"-l", "--list", "-n", "--contains", "-v", "--verify"}
APPLY_READS = {"--check", "--stat", "--numstat", "--summary"}
HEREDOC = re.compile(r"(?<!<)<<(-?)[ \t]*(['\"]?)(\\?)([A-Za-z_]\w*)\2")
PLACEHOLDER = re.compile(r"__SUB(\d+)__")
COMMIT_VALUE_SHORT = "mFcCt"
COMMIT_REST_SHORT = "uS"
COMMIT_VALUE_LONG = {"--message", "--file", "--template", "--reuse-message", "--reedit-message", "--fixup", "--squash",
                     "--author", "--date", "--cleanup", "--trailer", "--pathspec-from-file"}


@dataclass(frozen=True)
class GitCall:
    """explicit is True when -C, --git-dir or --work-tree names the checkout, and relative when one of
    them is a relative path, which a cd before the call still aims."""
    sub: str
    args: tuple
    target: str | None
    explicit: bool
    relative: bool = False


@dataclass(frozen=True)
class Command:
    """One simple command, its own substitutions shown as __SUBn__. depth is 0 at top level and 1 inside a
    $(...); outer holds the words of the command whose argument that $(...) sits in, and down the words of
    each later stage of its pipeline."""
    text: str
    depth: int
    outer: tuple
    down: tuple = ()


@dataclass(frozen=True)
class CommitArgs:
    """git commit's arguments: kept is them with the -m and --message text taken out."""
    no_verify: bool
    messages: tuple
    files: tuple
    kept: tuple


def segments(cmd: str) -> list:
    """Each simple command in order, split on unquoted operators, as (operator before it, text).

    The first command's operator is ''. A line break right after && or || keeps the && or ||.
    """
    out, buf, i, quote, joined = [], [], 0, None, ""
    while i < len(cmd):
        ch = cmd[i]
        if quote:
            buf.append(ch)
            if ch == "\\" and quote == '"' and i + 1 < len(cmd):
                buf.append(cmd[i + 1])
                i += 1
            elif ch == quote:
                quote = None
            i += 1
            continue
        if ch in "'\"":
            quote = ch
        elif ch == "\\" and i + 1 < len(cmd):
            buf.append(cmd[i:i + 2])
            i += 2
            continue
        op = next((o for o in OPERATORS if cmd.startswith(o, i)), None)
        redirect = op == "&" and ((buf and buf[-1] == ">") or cmd.startswith("&>", i))
        if op is None or redirect:
            buf.append(ch)
            i += 1
            continue
        text = "".join(buf).strip()
        if text:
            out.append((joined, text))
            joined = op
        elif joined in ("", "\n"):
            joined = op
        buf = []
        i += len(op)
    text = "".join(buf).strip()
    if text:
        out.append((joined, text))
    return out


def words(segment: str) -> list:
    """The segment's words with the leading assignments, shell keywords (if, elif, while, until, then, do, else,
    !, {) and wrappers (sudo -u x, env -i, nice -n N, time -p, timeout N) removed."""
    try:
        ws = shlex.split(segment, comments=False)
    except ValueError:
        ws = segment.split()
    while ws:
        if ws[0] in WRAPPERS or ("=" in ws[0] and ws[0].split("=", 1)[0].isidentifier()):
            flags = WRAPPER_VALUE_FLAGS.get(ws[0])
            ws = ws[1:]
            while flags is not None and ws and ws[0].startswith("-"):
                ws = ws[2:] if ws[0] in flags else ws[1:]
        elif ws[0] == "timeout" and len(ws) > 1:
            ws = ws[2:]
        else:
            break
    return ws


def cd_target(ws: list) -> str | None:
    """The directory a cd or pushd moves to, '~' when it names none, or None for any other command."""
    if not ws or ws[0] not in ("cd", "pushd"):
        return None
    rest = [w for w in ws[1:] if not w.startswith("-")]
    return rest[0] if rest else "~"


def anchored(path: str) -> bool:
    """Whether a path names the same place from any directory: absolute, from ~, or from a variable."""
    return path.startswith(("/", "~", "$"))


def git_call(ws: list) -> GitCall | None:
    if not ws or os.path.basename(ws[0]) != "git":
        return None
    i, target, explicit, dirs = 1, None, False, []
    while i < len(ws) and ws[i].startswith("-"):
        w = ws[i]
        if w in ("-C", "-c", "--git-dir", "--work-tree", "--namespace") and i + 1 < len(ws):
            if w == "-C":
                target = ws[i + 1] if target is None else os.path.join(target, ws[i + 1])
            if w in ("--git-dir", "--work-tree"):
                dirs.append(ws[i + 1])
            explicit = explicit or w in ("-C", "--git-dir", "--work-tree")
            i += 2
            continue
        if w.startswith(("--git-dir=", "--work-tree=")):
            explicit = True
            dirs.append(w.split("=", 1)[1])
        i += 1
    if i >= len(ws):
        return None
    relative = not all(anchored(d) for d in dirs + ([target] if target is not None else []))
    return GitCall(ws[i], tuple(ws[i + 1:]), target, explicit, relative)


def shell_script(ws: list) -> str | None:
    """The script that sh -c, bash -c, zsh -c or dash -c runs, or None for any other command."""
    if not ws or os.path.basename(ws[0]) not in SHELLS:
        return None
    flag = next((i for i, w in enumerate(ws[1:], 1) if re.fullmatch(r"-[a-z]*c[a-z]*", w)), None)
    return ws[flag + 1] if flag is not None and flag + 1 < len(ws) else None


def shell_aliases(source: str | None = None) -> dict:
    """The session shell's aliases, name to text, from the `alias -- name=value` lines of source, by default
    the newest Claude Code shell snapshot. An unreadable source gives none."""
    if source is None:
        snaps = glob.glob(os.path.expanduser("~/.claude/shell-snapshots/snapshot-*.sh"))
        source = max(snaps, key=os.path.getmtime) if snaps else ""
    try:
        with open(source, encoding="utf-8", errors="replace") as f:
            lines = f.read().splitlines()
    except OSError:
        return {}
    found = {}
    for line in lines:
        m = re.match(r"alias (?:-- )?([^-\s=][^\s=]*)=(.*)$", line)
        if not m:
            continue
        try:
            value = shlex.split(m.group(2))
        except ValueError:
            continue
        if len(value) == 1:
            found[m.group(1)] = value[0]
    return found


def expanded_segments(cmd: str, aliases: dict) -> list:
    """segments(cmd), with each command that starts with an alias replaced by the commands the alias runs."""
    out, queue = [], [(op, seg, ()) for op, seg in segments(cmd)]
    while queue:
        op, seg, seen = queue.pop(0)
        ws = words(seg)
        name = ws[0] if ws else ""
        if name not in aliases or name in seen or len(seen) > 4:
            out.append((op, seg))
            continue
        text = re.sub(r"(?<!\S)%s(?!\S)" % re.escape(name), lambda _: aliases[name], seg, count=1)
        inner = segments(text)
        queue[0:0] = [(op if k == 0 else o, s, seen + (name,)) for k, (o, s) in enumerate(inner)]
    return out


def writes(call: GitCall) -> bool:
    """True when the call can change the working tree, the index, refs or config."""
    sub, args = call.sub, call.args
    if sub in ALWAYS_WRITES:
        return True
    if sub in READS_WHEN_FIRST:
        return not (args and args[0] in READS_WHEN_FIRST[sub]) and not (sub == "remote" and not args)
    if sub == "branch":
        if any(a in BRANCH_WRITES or a.startswith("--set-upstream-to") for a in args):
            return True
        return any(not a.startswith("-") for a in args) and not any(a in BRANCH_READS for a in args)
    if sub == "apply":
        return "--apply" in args or not any(a in APPLY_READS for a in args)
    if sub == "tag":
        return any(not a.startswith("-") for a in args) and not any(a in TAG_READS for a in args)
    if sub == "config":
        reads = any(a.startswith(("--get", "--list", "-l", "--show")) for a in args)
        return not reads and len([a for a in args if not a.startswith("-")]) >= 2
    return False


def resolve(base: str, path: str | None) -> str | None:
    """path read from base, with ~ and $HOME expanded, or None when it holds another variable."""
    if path is None:
        return base
    path = os.path.expanduser(path.replace("${HOME}", "~").replace("$HOME", "~"))
    if "$" in path or "`" in path or "*" in path:
        return None
    return os.path.normpath(os.path.join(base, path))


def heredocs(cmd: str) -> tuple:
    """The command with each heredoc body cut out, and the bodies as (quoted delimiter, body, line with the <<)."""
    lines, out, bodies, i = cmd.split("\n"), [], [], 0
    while i < len(lines):
        line = lines[i]
        out.append(line)
        i += 1
        for m in HEREDOC.finditer(line):
            tabs, body = m.group(1) == "-", []
            while i < len(lines):
                end = lines[i].lstrip("\t") if tabs else lines[i]
                i += 1
                if end == m.group(4):
                    break
                body.append(lines[i - 1])
            bodies.append((bool(m.group(2) or m.group(3)), "\n".join(body), line))
    return "\n".join(out), bodies


def _close(text: str, i: int) -> int:
    """The index of the ) that closes a $( opened just before i, or len(text) when none does."""
    depth, quote = 1, None
    while i < len(text):
        ch = text[i]
        if ch == "\\" and quote != "'":
            i += 2
            continue
        if quote:
            quote = None if ch == quote else quote
        elif ch in "'\"":
            quote = ch
        elif ch in "()":
            depth += 1 if ch == "(" else -1
            if depth == 0:
                return i
        i += 1
    return len(text)


def substitutions(text: str) -> tuple:
    """The text with each outermost $(...), <(...), >(...) and `...` swapped for __SUBn__, and the inner commands.

    Single quotes hide them, as in the shell. Double quotes do not.
    """
    out, subs, i, quote = [], [], 0, None
    while i < len(text):
        ch = text[i]
        if quote == "'":
            quote = None if ch == "'" else quote
        elif ch == "\\":
            out.append(text[i:i + 2])
            i += 2
            continue
        elif ch == "`" or text.startswith(("$(", "<(", ">("), i):
            if ch == "`":
                end = i + 1
                while end < len(text) and text[end] != "`":
                    end += 2 if text[end] == "\\" else 1
                subs.append(text[i + 1:end])
            else:
                end = _close(text, i + 2)
                subs.append(text[i + 2:end])
            out.append("__SUB%d__" % (len(subs) - 1))
            i = end + 1
            continue
        elif ch == "'" and quote is None:
            quote = "'"
        elif ch == '"':
            quote = None if quote == '"' else '"'
        out.append(ch)
        i += 1
    return "".join(out), subs


def commands(cmd: str, depth: int = 0, outer: tuple = ()) -> list:
    """Every simple command the shell would run, with those inside $(...) and unquoted heredoc bodies."""
    text, bodies = heredocs(cmd)
    flat, subs = substitutions(text)
    found = []
    segs = segments(flat)
    for k, (_, seg) in enumerate(segs):
        down = []
        for op, later in segs[k + 1:]:
            if op != "|":
                break
            down.append(tuple(words(later)))
        found.append(Command(seg, depth, outer, tuple(down)))
        for n in PLACEHOLDER.findall(seg):
            if int(n) < len(subs):
                found += commands(subs[int(n)], depth + 1, tuple(words(seg)))
    for quoted, body, line in bodies:
        if not quoted:
            for inner in substitutions(body)[1]:
                found += commands(inner, depth + 1, tuple(words(line)))
    return found


def commit_args(args: tuple) -> CommitArgs:
    """git commit's options read the way git reads them: the n in -an is --no-verify, the n in -mn or -un is a value."""
    no_verify, messages, files, kept, i = False, [], [], [], 0
    while i < len(args):
        w, i = args[i], i + 1
        if w == "--":
            kept += args[i - 1:]
            break
        if w.startswith("--"):
            name, eq, value = w.partition("=")
            no_verify = no_verify or (len(name) > 8 and "--no-verify".startswith(name))
            if name in COMMIT_VALUE_LONG and not eq and i < len(args):
                value, i, eq = args[i], i + 1, " "
            if name == "--message":
                messages.append(value)
            kept += [name] if name == "--message" else [name, value] if eq else [w]
            files += [value] if name == "--file" else []
            continue
        if not w.startswith("-") or w == "-":
            kept.append(w)
            continue
        for j, c in enumerate(w[1:], 1):
            no_verify = no_verify or c == "n"
            if c in COMMIT_REST_SHORT:
                kept.append(w)
                break
            if c in COMMIT_VALUE_SHORT:
                value = w[j + 1:]
                if not value and i < len(args):
                    value, i = args[i], i + 1
                messages += [value] if c == "m" else []
                files += [value] if c == "F" else []
                kept += [w[:j + 1]] if c == "m" else [w[:j + 1], value]
                break
        else:
            kept.append(w)
    return CommitArgs(no_verify, tuple(messages), tuple(files), tuple(kept))


def message_free(seg: str) -> str:
    """The simple command with a git commit's -m text taken out, or the command as it was."""
    ws = words(seg)
    call = git_call(ws)
    if not call or call.sub != "commit":
        return seg
    return " ".join(ws[:len(ws) - len(call.args)] + list(commit_args(call.args).kept))
