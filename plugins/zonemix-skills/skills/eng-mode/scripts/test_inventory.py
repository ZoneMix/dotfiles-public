"""inventory.sh lists a repo's agent-facing text by kind, so step 1 of the audit starts from data.

Regressions these catch: SKILL.md says to add `--summary`,
but the script read it only as the first argument, so `inventory.sh <repo> --summary` silently printed the full
table. And it matched CONTRIBUTING and CONVENTIONS in upper case only, so a lowercase `docs/contributing.md`,
which some repos use, was never counted. Every file below is invented.
Run: python3 -I test_inventory.py
"""
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.realpath(__file__))
INVENTORY = os.path.join(HERE, "inventory.sh")
FAILURES = []
BASE = tempfile.mkdtemp(prefix="inventory-test-")
AGENT_FILES = {
    "AGENTS.md": "root",
    ".cursor/rules/style.mdc": "rule",
    ".claude/skills/release/SKILL.md": "skill",
    "docs/adr/0001-store.md": "spec",
    "docs/contributing.md": "spec",
    "docs/Conventions.md": "spec",
    "ARCHITECTURE.md": "spec",
}
OTHER_FILES = ["README.md", "src/app.py", "src/util.sh", "tests/test_app.py"]


def check(name: str, ok: bool, detail: str = "") -> None:
    print(f"{'ok  ' if ok else 'FAIL'} {name}")
    if not ok:
        FAILURES.append(name)
        if detail:
            print("     " + detail.replace("\n", "\n     "))


def fixture_repo() -> str:
    root = os.path.join(BASE, "repo")
    for rel in list(AGENT_FILES) + OTHER_FILES:
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(f"line one of {rel}\nline two\n")
    subprocess.run(["git", "init", "-q", root], check=True)
    subprocess.run(["git", "-C", root, "add", "-A"], check=True)
    return root


def run(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["bash", INVENTORY, *args], capture_output=True, text=True)


def main() -> int:
    repo = fixture_repo()

    table = run(repo)
    rows = [line.split("\t") for line in table.stdout.splitlines()[1:-1]]
    kinds = {row[3]: row[0] for row in rows}
    check("the table names each kind of agent file by its path", kinds == AGENT_FILES,
          f"got {kinds}")
    check("the total counts code and test files", table.stdout.splitlines()[-1].endswith(
        f"{len(AGENT_FILES)} files (code files 3, test files 1)"), table.stdout.splitlines()[-1])

    first = run("--summary", repo)
    last = run(repo, "--summary")
    expected = f"{repo}\t{len(AGENT_FILES)}\t{2 * len(AGENT_FILES)}"
    check("--summary before the repo prints 1 summary row", first.returncode == 0 and
          first.stdout.count("\n") == 1 and first.stdout.startswith(expected), first.stdout + first.stderr)
    check("--summary after the repo prints the same row", last.returncode == 0 and
          last.stdout == first.stdout, last.stdout + last.stderr)

    unknown = run(repo, "--sumary")
    check("an unknown option exits 2 and names it", unknown.returncode == 2 and "--sumary" in unknown.stderr
          and unknown.stdout == "", f"exit {unknown.returncode}: {unknown.stdout}{unknown.stderr}")
    two = run(repo, repo)
    check("a second repo argument exits 2", two.returncode == 2 and two.stdout == "",
          f"exit {two.returncode}: {two.stdout}{two.stderr}")
    none = run()
    check("no repo argument exits 2 with the usage", none.returncode == 2 and "usage" in none.stderr,
          f"exit {none.returncode}: {none.stderr}")

    shutil.rmtree(BASE)
    print(f"{7 - len(FAILURES)} of 7 passed")
    return 1 if FAILURES else 0


if __name__ == "__main__":
    sys.exit(main())
