#!/usr/bin/env python3
"""Cross-harness session checkpoint hook (.agents/SESSION.md).

Keeps a lightweight, globally-gitignored per-repo checkpoint in sync across
Claude Code, Grok Build, Codex, Pi, and Cursor without costing LLM tokens:

  --mode inject    (SessionStart): reads <repo>/.agents/SESSION.md if present
                   and emits hookSpecificOutput.additionalContext so the new
                   harness resumes immediately with zero manual recap.

  --mode snapshot  (PreCompact / Stop): refreshes a fenced auto-snapshot block
                   at the bottom of <repo>/.agents/SESSION.md (branch, HEAD,
                   uncommitted file paths, last 3 commit subjects) while
                   preserving any human/agent-written /handoff narrative above.

Security invariants:
  - Only runs inside a git repository where .agents/SESSION.md is gitignored
    (checked via `git check-ignore -q`), so it never dirties shared repos.
  - Never reads or stores file contents, diffs, environment variables, or
    secrets — metadata only (branch, short SHA, commit subjects, file paths).
  - Refuses symlinks on .agents/ or .agents/SESSION.md; writes 0600 atomically.
  - Never blocks tool execution or session exit (exits 0 on all non-test paths).
"""
from __future__ import annotations

import argparse
import contextlib
import datetime as dt
import io
import json
import os
import signal
import subprocess
import sys
import tempfile
from pathlib import Path
from zoneinfo import ZoneInfo

MARKER_START = "<!-- auto-snapshot:start -->"
MARKER_END = "<!-- auto-snapshot:end -->"
MAX_INJECT_BYTES = 4096
MAX_STATUS_FILES = 25
# Events whose hookSpecificOutput accepts additionalContext; others (PreCompact) get systemMessage.
CONTEXT_EVENTS = frozenset({"SessionStart", "UserPromptSubmit", "PostToolUse", "PostToolBatch"})
TIMEZONE = os.environ.get("SESSION_CHECKPOINT_TZ", "UTC")

STARTER_TEMPLATE = """# Session Handoff

## Goal
- (Run `/handoff` before switching harnesses to capture goal, decisions, and next step.)

## Next exact step
- Review the auto-snapshot below and continue.
"""


def _git(cwd: str, *args: str, timeout: float = 3.0) -> tuple[int, str]:
    # git status spawns git-crypt clean filters; killing only git on timeout would orphan them, so git gets its own
    # process group and the whole group is killed.
    try:
        proc = subprocess.Popen(
            ["git", "--no-optional-locks", "-C", cwd, *args],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            start_new_session=True,
        )
    except OSError:
        return 1, ""
    try:
        out, _ = proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        with contextlib.suppress(OSError):
            os.killpg(proc.pid, signal.SIGKILL)
        proc.communicate()
        return 1, ""
    return proc.returncode, (out or "").strip()


def _repo_root(cwd: str) -> Path | None:
    rc, out = _git(cwd, "rev-parse", "--show-toplevel")
    if rc != 0 or not out:
        return None
    p = Path(out)
    return p if p.is_dir() else None


def _is_gitignored(repo: Path, rel: str) -> bool:
    rc, _ = _git(str(repo), "check-ignore", "-q", rel)
    return rc == 0


def _read_stdin_cwd() -> str:
    if sys.stdin.isatty():
        return os.getcwd()
    try:
        raw = sys.stdin.read()
        if raw.strip():
            data = json.loads(raw)
            if isinstance(data, dict):
                cwd = data.get("cwd") or data.get("working_directory")
                if isinstance(cwd, str) and Path(cwd).is_dir():
                    return cwd
    except (ValueError, OSError):
        pass
    return os.getcwd()


def _safe_read_session(session_file: Path, limit: int | None = MAX_INJECT_BYTES) -> str | None:
    """Read the handoff; `limit` caps what inject sends, and snapshot passes None to keep it all."""
    if session_file.is_symlink() or session_file.parent.is_symlink():
        return None
    if not session_file.is_file():
        return None
    try:
        raw = session_file.read_bytes()
        if limit is not None:
            raw = raw[:limit]
        text = raw.decode("utf-8", errors="replace").strip()
        return text or None
    except OSError:
        return None


def _atomic_write_0600(target: Path, content: str) -> bool:
    parent = target.parent
    if parent.is_symlink() or target.is_symlink():
        return False
    parent.mkdir(parents=True, exist_ok=True)
    if parent.is_symlink():
        return False
    tmp_path: str | None = None
    try:
        fd, tmp_path = tempfile.mkstemp(prefix=".session-", suffix=".tmp", dir=str(parent))
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
        if target.is_symlink():
            os.unlink(tmp_path)
            return False
        os.replace(tmp_path, target)
        tmp_path = None
        return True
    except OSError:
        return False
    finally:
        if tmp_path:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def _build_snapshot_block(repo: Path, harness: str) -> tuple[str, bool]:
    _, branch = _git(str(repo), "rev-parse", "--abbrev-ref", "HEAD")
    _, head = _git(str(repo), "log", "-1", "--format=%h %s")
    _, recent_raw = _git(str(repo), "log", "-3", "--oneline")
    _, status_raw = _git(str(repo), "status", "--porcelain")

    status_lines = [ln for ln in status_raw.splitlines() if ln.strip()]
    has_dirty = len(status_lines) > 0
    truncated = len(status_lines) > MAX_STATUS_FILES
    shown_status = status_lines[:MAX_STATUS_FILES]

    try:
        now = dt.datetime.now(ZoneInfo(TIMEZONE)).strftime("%Y-%m-%d %H:%M %Z")
    except Exception:
        now = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")

    lines = [
        MARKER_START,
        "## Auto-snapshot (hook metadata, never edit by hand)",
        f"- **Updated:** {now}, by {harness}",
        f"- **Branch:** `{branch or 'unknown'}`, at `{head or '(no commits)'}`",
    ]
    if shown_status:
        lines.append(f"- **Uncommitted paths ({len(status_lines)}):**")
        for ln in shown_status:
            lines.append(f"  - `{ln}`")
        if truncated:
            lines.append(f"  - *(+{len(status_lines) - MAX_STATUS_FILES} more)*")
    else:
        lines.append("- **Working tree:** clean")
    if recent_raw:
        lines.append("- **Recent commits:**")
        for ln in recent_raw.splitlines()[:3]:
            lines.append(f"  - `{ln}`")
    lines.append(MARKER_END)
    return "\n".join(lines) + "\n", has_dirty


def _merge_snapshot(existing: str | None, block: str) -> str:
    base = existing.strip() if existing else STARTER_TEMPLATE.strip()
    start_idx = base.find(MARKER_START)
    end_idx = base.find(MARKER_END)
    if start_idx != -1 and end_idx != -1 and end_idx > start_idx:
        before = base[:start_idx].rstrip()
        after = base[end_idx + len(MARKER_END):].lstrip()
        parts = [p for p in (before, block.strip(), after) if p]
        return "\n\n".join(parts) + "\n"
    return base + "\n\n" + block


def cmd_inject(cwd: str, event_name: str) -> int:
    repo = _repo_root(cwd)
    if not repo:
        return 0
    session_file = repo / ".agents" / "SESSION.md"
    text = _safe_read_session(session_file)
    if not text:
        return 0
    payload = {
        "hookSpecificOutput": {
            "hookEventName": event_name,
            "additionalContext": (
                f"Cross-harness session checkpoint loaded from {session_file}:\n\n"
                f"{text}\n\n"
                "Use this context to pick up directly where the previous harness left off."
            ),
        }
    }
    sys.stdout.write(json.dumps(payload) + "\n")
    return 0


def cmd_snapshot(cwd: str, harness: str, event_name: str, nudge: bool) -> int:
    repo = _repo_root(cwd)
    if not repo:
        return 0
    # Safety: never write .agents/SESSION.md unless git ignores it (protects shared repos).
    if not _is_gitignored(repo, ".agents/SESSION.md"):
        return 0
    session_file = repo / ".agents" / "SESSION.md"
    existing = _safe_read_session(session_file, limit=None)
    block, has_dirty = _build_snapshot_block(repo, harness)
    # Create a new file only if one already exists or the working tree has changes.
    if existing is None and not has_dirty:
        return 0
    merged = _merge_snapshot(existing, block)
    _atomic_write_0600(session_file, merged)

    if nudge:
        text = (
            "Auto-snapshot refreshed in .agents/SESSION.md. If key decisions or the "
            "next step changed, refresh the narrative sections above the auto-snapshot marker."
        )
        if event_name in CONTEXT_EVENTS:
            payload = {"hookSpecificOutput": {"hookEventName": event_name, "additionalContext": text}}
        else:
            payload = {"systemMessage": text}
        sys.stdout.write(json.dumps(payload) + "\n")
    return 0


def run_self_test() -> int:
    with tempfile.TemporaryDirectory() as td:
        repo = Path(td)
        subprocess.run(["git", "-C", td, "init", "-q", "-b", "main"], check=True)
        subprocess.run(["git", "-C", td, "config", "user.email", "test@example.com"], check=True)
        subprocess.run(["git", "-C", td, "config", "user.name", "Test"], check=True)
        (repo / "README.md").write_text("hi\n", encoding="utf-8")
        subprocess.run(["git", "-C", td, "add", "README.md"], check=True)
        subprocess.run(["git", "-C", td, "commit", "-q", "-m", "init"], check=True)

        # 1. Must NOT write when .agents/SESSION.md is not gitignored.
        (repo / "README.md").write_text("dirty\n", encoding="utf-8")
        cmd_snapshot(td, "test", "Stop", False)
        # Note: if global ~/.config/git/ignore already ignores .agents/SESSION.md, verify via explicit exclude test.
        if not _is_gitignored(repo, ".agents/SESSION.md"):
            assert not (repo / ".agents" / "SESSION.md").exists(), "wrote unignored SESSION.md"

        # 2. Ignore via repo info/exclude and verify snapshot preserves manual /handoff text.
        (repo / ".git" / "info" / "exclude").write_text(".agents/SESSION.md\n", encoding="utf-8")
        (repo / ".agents").mkdir(exist_ok=True)
        session_file = repo / ".agents" / "SESSION.md"
        session_file.write_text("# Session Handoff\n\n## Goal\n- Ship feature X\n", encoding="utf-8")
        cmd_snapshot(td, "claude", "PreCompact", False)
        out1 = session_file.read_text(encoding="utf-8")
        assert "Ship feature X" in out1 and MARKER_START in out1 and "README.md" in out1
        assert (session_file.stat().st_mode & 0o777) == 0o600

        # 3. Re-running snapshot replaces block idempotently without duplicating markers.
        cmd_snapshot(td, "pi", "Stop", False)
        out2 = session_file.read_text(encoding="utf-8")
        assert out2.count(MARKER_START) == 1 and ", by pi" in out2 and "Ship feature X" in out2

        # 4. Symlink target is refused.
        victim = repo / "victim.txt"
        victim.write_text("keep", encoding="utf-8")
        session_file.unlink()
        session_file.symlink_to(victim)
        assert _safe_read_session(session_file) is None
        assert not _atomic_write_0600(session_file, "overwrite")
        assert victim.read_text(encoding="utf-8") == "keep"

        # 5. A handoff longer than the inject cap keeps every byte through a snapshot,
        #    and its existing snapshot block is replaced, not duplicated.
        session_file.unlink()
        long_note = "x" * (MAX_INJECT_BYTES + 500)
        session_file.write_text(
            f"# Session Handoff\n\n## Next exact step\n{long_note}\nEND-OF-NARRATIVE\n\n"
            f"{MARKER_START}\nold block\n{MARKER_END}\n",
            encoding="utf-8",
        )
        cmd_snapshot(td, "claude", "Stop", False)
        out3 = session_file.read_text(encoding="utf-8")
        assert "END-OF-NARRATIVE" in out3, "snapshot dropped handoff text past the inject cap"
        assert out3.count(MARKER_START) == 1 and "old block" not in out3

        # 6. The PreCompact nudge uses a field Claude Code accepts for that event.
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            cmd_snapshot(td, "claude", "PreCompact", True)
        nudge = json.loads(buf.getvalue())
        assert "hookSpecificOutput" not in nudge and nudge.get("systemMessage"), nudge

    print("session-checkpoint self-test: PASS (6/6)")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Cross-harness .agents/SESSION.md checkpoint hook")
    parser.add_argument("--mode", choices=("inject", "snapshot"), default="inject")
    parser.add_argument("--harness", default="agent")
    parser.add_argument("--event", default="")
    parser.add_argument("--nudge", action="store_true")
    parser.add_argument("--cwd", default="")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    cwd = args.cwd or _read_stdin_cwd()
    event_name = args.event or ("SessionStart" if args.mode == "inject" else "PreCompact")
    if args.mode == "inject":
        return cmd_inject(cwd, event_name)
    return cmd_snapshot(cwd, args.harness, event_name, args.nudge)


if __name__ == "__main__":
    sys.exit(main())
