"""Loads prose-lint and outbox_shapes.py from system/local-bin for the Python tests beside run.sh, and runs
prose-lint the way an agent does, through its one entry point."""
from __future__ import annotations

import importlib.machinery
import importlib.util
import re
import subprocess
import sys
import tempfile
from pathlib import Path

BIN = Path(__file__).resolve().parents[2] / "local-bin"
LINT = BIN / "prose-lint"
RULE_LINE = re.compile(r"^.*?:\d+: ([a-z-]+): .*$", re.M)
sys.path.insert(0, str(BIN))


def load_lint():
    loader = importlib.machinery.SourceFileLoader("prose_lint_module", str(LINT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def run_lint(args, stdin: str = ""):
    """(exit code, stdout, stderr) of 1 run, from an empty folder."""
    with tempfile.TemporaryDirectory() as empty:
        done = subprocess.run([str(LINT), *args], input=stdin, capture_output=True, text=True,
                              cwd=empty, timeout=120)
    return done.returncode, done.stdout, done.stderr


def rules_in(out: str) -> set:
    return set(RULE_LINE.findall(out))
