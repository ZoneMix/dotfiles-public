"""Reconcile a release-aware make report with its private checkout and native log."""
from pathlib import Path
import json
import re
import stat
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from report_tags import git, verify_branch


def read(path):
    info = path.lstat()
    if (path.resolve() != path or not stat.S_ISREG(info.st_mode) or info.st_nlink != 1
            or info.st_size > 64 * 1024 * 1024):
        raise ValueError("missing or invalid report file")
    return path.read_text().splitlines()


def steps(repo, head, fast):
    makefile = git(repo, "cat-file", "blob", head + ":Makefile").decode().replace("\\\n", " ")
    key = "FAST_STEPS" if fast else "GATE_STEPS"
    lists = re.findall(rf"^{key} *:?= *(.+)$", makefile, re.M)
    names = lists[0].split() if len(lists) == 1 else []
    if ("lint-commits" not in names or not fast and "lint-merges" not in names or len(set(names)) != len(names)
            or any(not re.fullmatch("[a-z0-9-]+", name) for name in names)):
        raise ValueError("unrecognized gate step inventory or missing history lint")
    return names


def raw_steps(rows, names):
    data = {}
    for row in rows:
        match = re.fullmatch(r"=== ([a-z0-9-]+) \(exit 0, ([0-9]+)s\)", row)
        if match:
            name = match[1]
            if name in data:
                raise ValueError("repeated gate step")
            data[name] = (match[2], [])
        elif not data or row.lstrip().startswith(("=== ", "gate:")):
            raise ValueError("inconsistent or failed raw gate record")
        elif row.strip():
            data[name][1].append(row.strip())
    if list(data) != names:
        raise ValueError("gate did not complete the required steps in order")
    return data


def no_modules(repo, base, head):
    paths = git(repo, "diff-tree", "-r", "--no-renames", "--name-only", "-z", base, head, "--")
    if not paths or not paths.endswith(b"\0"):
        return False
    modules = set()
    for commit in (base, head):
        files = git(repo, "ls-tree", "-r", "-z", "--name-only", commit)
        if not files.endswith(b"\0") or b"go.mod" in files.split(b"\0"):
            return False
        modules.update(path[:-6] for path in files.split(b"\0") if path.endswith(b"/go.mod"))
    return bool(modules) and not any(
        path.endswith((b".go", b".mod", b".sum", b".work")) or path.startswith(tuple(modules))
        for path in paths[:-1].split(b"\0"))


def attach(root, head, target, branch):
    if not branch or branch == target or branch.startswith("-"):
        raise ValueError("invalid report branch")
    ref = "refs/heads/" + branch
    git(root / "wt.git", "check-ref-format", ref)
    git(root / "wt.git", "update-ref", "--stdin", data=f"create {ref} {head}\n".encode())
    git(root / "wt", "symbolic-ref", "HEAD", ref)
    verify_branch(root / "wt.git", head, branch)
    return branch


def needs_profiles(repo, base, head):
    paths = git(repo, "diff-tree", "-r", "--no-renames", "--diff-filter=AMT", "--name-only", "-z", base, head, "--")
    if paths and not paths.endswith(b"\0"):
        raise ValueError("incomplete coverage input list")
    return any(name.endswith(b".go") and not name.endswith(b"_test.go") for name in paths.split(b"\0"))


def prepare(root, head, target, base, tier, branch):
    repo = root / "gate.git"
    fast = tier == "fast"
    required = steps(repo, base, fast)
    if steps(repo, head, fast) != required:
        raise ValueError("gate step list changed from the target, review the new inventory before reporting")
    history = base + ".." + head
    commits = git(repo, "rev-list", "--count", history).decode().strip()
    merges = git(repo, "rev-list", "--count", "--merges", history).decode().strip()
    if not commits.isdigit() or commits == "0" or not merges.isdigit():
        raise ValueError("invalid report range")
    attached = attach(root, head, target, branch) if "lint-branch" in required else ""
    profiles = fast and "cover-changed" in required and needs_profiles(repo, base, head)
    return dict(branch=attached, steps=required, profiles=profiles, no_modules=fast and no_modules(repo, base, head), history={
        "lint-commits": f"lint-commits: {commits} commits beyond {target} pass",
        "lint-merges": f"lint-merges: {merges} merges keep both parents' changes"})


def check_coverage(output, summary):
    if any(re.search(r"\b(?:skip\w*|missing|stale|unavailable|failed|error)\b|\bno (?:coverage )?profile\b",
                     line, re.I) for line in output):
        raise ValueError("missing or stale coverage profile")
    if any(re.match(r"cover-changed:\s*ok\b", line, re.I) for line in output[:-1]):
        raise ValueError("contradictory coverage results")
    if summary == "cover-changed: ok, the change adds or changes no production Go line":
        return
    match = re.fullmatch(r"cover-changed: ok, every block the change adds or changes ran in a test, in "
                         r"([^,]+)(?:, with [1-9][0-9]* under an exception)?", summary)
    if not match:
        raise ValueError("missing changed-line coverage result")
    modules = match[1].split(" ")
    if len(set(modules)) != len(modules) or not all(
            mod == "." or re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9_.-]*(?:/[A-Za-z0-9_-][A-Za-z0-9_.-]*)*", mod)
            for mod in modules):
        raise ValueError("invalid coverage module list")


def step_status(name, output, allow_no_modules):
    summary = output[-1] if output else ""
    allowed = f"{name}: skipped, the change touches no Go module"
    skips = [line for line in output if re.match(r"[a-z0-9-]+:\s*(?:skip\w*|not installed|missing tool|unavailable)\b", line, re.I)]
    if skips:
        if allow_no_modules and name in ("staticcheck", "gosec") and skips == [allowed] and summary == allowed:
            return "skipped", summary
        raise ValueError("required step skipped: " + name)
    if name == "cover-changed":
        check_coverage(output, summary)
    if name == "lint-branch" and output != ["lint-branch: ok"]:
        raise ValueError("missing branch lint approval")
    if name == "hooks-test":
        counts = [line for line in output if line.startswith("hooks-test:")]
        if (len(counts) != 1 or not re.fullmatch(r"hooks-test: [1-9]\d* passed, 0 failed, 0 skipped in \d+s", counts[0])
                or any(re.match(r"skip\s", line, re.I) for line in output)):
            raise ValueError("incomplete hook checks")
    return "passed", summary


def check_preparation(transcript, head):
    start = f"gate: {head} with a clean tree"
    reports = [i for i, line in enumerate(transcript) if line.strip().startswith("test:")]
    if (len(reports) != 1 or start not in transcript or reports[0] >= transcript.index(start)
            or not re.fullmatch(r"test: ok, [1-9][0-9]* tests ran across [1-9][0-9]* modules the change touches "
                                r"with none skipped, with the race detector and shuffled order", transcript[reports[0]])):
        raise ValueError("missing successful touched-module tests before fast coverage")


def verify(root, head, target, base, tier, expected):
    fast = tier == "fast"
    repo = root / "wt.git"
    work = root / "wt"
    if expected["branch"]:
        verify_branch(repo, head, expected["branch"])
    for ref in ("refs/heads/" + target, "refs/remotes/origin/" + target):
        row = git(repo, "for-each-ref", "--format=%(objectname) %(refname) %(symref)", ref)
        if row != f"{base} {ref} \n".encode():
            raise ValueError("report target changed")
    if git(work, "status", "--porcelain", "--untracked-files=all"):
        raise ValueError("report copy no longer clean")
    log = "gate-fast.log" if fast else "gate.log"
    raw = read(repo / "worktrees/wt" / log)
    transcript = read(root / "check.log")
    if expected["profiles"]:
        check_preparation(transcript, head)
    if not fast:
        short = git(repo, "rev-parse", "--short=12", head).decode().strip()
        native = f"gate-passed: {short} may merge, as make gate passed on its tree at {short}"
        if transcript[-1:] != [native] or sum(line.startswith("gate-passed:") for line in transcript) != 1:
            raise ValueError("missing native gate approval for the report tip")
    lines = [line for line in transcript if line.lstrip().startswith("gate:")]
    start = f"gate: {head} with a clean tree"
    if not lines or not raw or lines[0] != start or raw[0] != start or raw[-1] != lines[-1]:
        raise ValueError("gate header or footer mismatch")
    data = raw_steps(raw[1:-1], expected["steps"])
    reported = lines[1:-1]
    if fast and reported and re.fullmatch(r"gate: took \d+s, over the \d+s budget\. Move the slow step out of the fast gate\.", reported[-1]):
        reported.pop()
    if len(reported) != len(data):
        raise ValueError("wrong number of gate summaries")
    skipped = []
    for (name, (seconds, output)), line in zip(data.items(), reported):
        status, note = step_status(name, output, expected["no_modules"])
        if name in expected["history"] and note != expected["history"][name]:
            raise ValueError("history lint did not cover the report range")
        if not re.fullmatch(rf"gate: {name} +{status} *{seconds}s  {re.escape(note)}", line.rstrip() if note else line):
            raise ValueError("step summary mismatch: " + name)
        if status == "skipped":
            skipped.append(name)
    suffix = ", skipped: " + " ".join(skipped) if skipped else ""
    end = f" at {head} with a clean tree{suffix} (full output in {log} in the git directory)"
    if not re.fullmatch(r"gate: passed in [0-9]+s" + re.escape(end), lines[-1]):
        raise ValueError("gate did not pass cleanly with the recorded skips")


if __name__ == "__main__":
    try:
        args = Path(sys.argv[1]), *sys.argv[2:6]
        if len(sys.argv) == 8 and sys.argv[6] == "prepare":
            print(json.dumps(prepare(*args, sys.argv[7])))
        elif len(sys.argv) == 7:
            verify(*args, json.loads(sys.argv[6]))
        else:
            sys.exit("report gate: invalid arguments")
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit("report gate: " + (str(exc) if type(exc) is ValueError else type(exc).__name__))
