#!/usr/bin/env python3
"""Dry-run prose-lint over the text added to the vault in the last N days.

Usage: calibrate.py [--days 30] [--dump FILE]

Each commit's added lines in markdown outside _agents/ are linted in place in that
commit's copy of the file, with the profile the path picks. Prints problem counts per
rule; --dump writes every problem with its line text for review (keep it out of git,
since it holds vault text).
"""
import argparse
import collections
import importlib.machinery
import importlib.util
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
LINT = os.path.join(HERE, "..", "..", "local-bin", "prose-lint")


def load_lint():
    sys.dont_write_bytecode = True  # keep a __pycache__ out of system/local-bin
    loader = importlib.machinery.SourceFileLoader("prose_lint", LINT)
    spec = importlib.util.spec_from_loader("prose_lint", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def added_spans(vault, days):
    """{(commit, path): [(first, last), ...]} for added lines in the window."""
    out = subprocess.run(
        ["git", "-C", vault, "log", "--since=%d.days" % days, "-p", "-U0", "--no-color",
         "--format=@@@%H", "--", "*.md", ":(exclude)_agents"],
        check=True, capture_output=True, text=True, errors="replace").stdout
    spans, commit, path = collections.defaultdict(list), None, None
    for line in out.splitlines():
        if line.startswith("@@@"):
            commit = line[3:]
        elif line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None
        elif line.startswith("@@ ") and path:
            m = re.match(r"@@ -\S+ \+(\d+)(?:,(\d+))? @@", line)
            first, count = int(m.group(1)), int(m.group(2) or 1)
            if count:
                spans[(commit, path)].append((first, first + count - 1))
    return spans


def show(vault, commit, path):
    return subprocess.run(["git", "-C", vault, "show", "%s:%s" % (commit, path)],
                          capture_output=True, text=True, errors="replace").stdout


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=30)
    ap.add_argument("--dump")
    args = ap.parse_args()
    lint = load_lint()
    vault = lint.VAULT
    counts, lines_seen, dump = collections.Counter(), 0, []
    for (commit, path), spans in sorted(added_spans(vault, args.days).items()):
        profile = lint.profile_for(os.path.join(vault, path))
        if profile is None:
            continue
        text = show(vault, commit, path)
        rows = text.split("\n")
        lines_seen += sum(b - a + 1 for a, b in spans)
        for p in lint.lint_text(text, profile):
            if lint.in_spans(p, spans):
                counts[(p.rule, p.severity)] += 1
                dump.append("%s %s:%d [%s] %s: %s" % (commit[:8], path, p.start, profile, p.rule,
                                                      rows[p.start - 1][:300] if p.start <= len(rows) else ""))
    fails = sum(n for (r, s), n in counts.items() if s == "fail")
    warns = sum(n for (r, s), n in counts.items() if s == "warn")
    print("added lines linted: %d; failures: %d; warnings: %d" % (lines_seen, fails, warns))
    for (rule, sev), n in sorted(counts.items(), key=lambda kv: -kv[1]):
        print("  %-18s %-5s %d" % (rule, sev, n))
    if args.dump:
        with open(args.dump, "w", encoding="utf-8") as f:
            f.write("\n".join(dump) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
