"""collect_prompts.py turns 1 Claude Code session's long typed prompts into 1 section of a shared note.

Regressions these catch, each a slip a simpler version makes: reading only `user` entries, which misses every
message sent while the agent worked, and cutting the section at a `## ` line inside a quoted prompt. Each fixture line copies the shape of a real transcript entry. Every name, time and value
below is invented.

Each run starts the tool as a plain child process whose home is a made-up folder under the temp folder. A planted
deny file stands in for the identity deny list, and it names only a made-up address.

Run: python3 test_collect_prompts.py
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.realpath(__file__))

LONG = "please read the garden notes and tell me which plants still need water before the next warm day " * 4
SID = "0f1e2d3c-1111-2222-3333-444455556666"
DENIED = "denied.person@example.invalid"
AS = "import sys; sys.path.insert(0, sys.argv[1]); import collect_prompts; sys.exit(collect_prompts.main(sys.argv[2:]))"


def words(n: int, word: str = "alpha") -> str:
    return " ".join([word] * n)


def typed(stamp: str, text, uuid: str) -> dict:
    return {"type": "user", "uuid": uuid, "timestamp": stamp, "sessionId": SID, "origin": {"kind": "human"},
            "message": {"role": "user", "content": text}}


def queued(stamp: str, text: str, uuid: str, kind: str = "human") -> list[dict]:
    attachment = {"type": "queued_command", "prompt": text, "commandMode": "prompt", "origin": {"kind": kind}}
    if kind == "human":
        attachment["humanTurn"] = True
    return [{"type": "queue-operation", "operation": "enqueue", "timestamp": stamp, "sessionId": SID,
             "content": text},
            {"type": "attachment", "uuid": uuid, "timestamp": stamp, "sessionId": SID, "attachment": attachment}]


def machine_entries() -> list[dict]:
    """Hook output, a skill body, a summary, a cron prompt, a task notification and an agent hand-back."""
    base = {"type": "user", "sessionId": SID, "timestamp": "2026-12-20T10:00:00.000Z"}
    return [
        {**base, "uuid": "m1", "isMeta": True, "message": {"role": "user", "content": "HOOKTEXT " + words(60)}},
        {**base, "uuid": "m2", "isMeta": True, "origin": {"kind": "human"},
         "message": {"role": "user", "content": "SKILLBODY " + words(60)}},
        {**base, "uuid": "m3", "isCompactSummary": True, "message": {"role": "user", "content": "SUMMARY " + words(60)}},
        {**base, "uuid": "m4", "message": {"role": "user", "content": "Runs at 10:00. CRONTEXT " + words(60)}},
        {**base, "uuid": "m5", "origin": {"kind": "task-notification"},
         "message": {"role": "user", "content": "<task-notification>NOTIFYTEXT " + words(60) + "</task-notification>"}},
        *queued("2026-12-20T10:01:00.000Z", "<task-notification>QUEUEDNOTIFY " + words(60), "m6", "task-notification"),
        *queued("2026-12-20T10:02:00.000Z", "<agent-message>HANDBACK " + words(60) + "</agent-message>", "m7", "peer"),
    ]


def write_jsonl(path: str, entries: list[dict]) -> None:
    with open(path, "w", encoding="utf-8") as fh:
        for entry in entries:
            fh.write(json.dumps(entry) + "\n")


class Notes:
    """A throwaway git repo standing in for the notes folder, with a transcript beside it."""

    def __init__(self, machine: str) -> None:
        self.tmp = tempfile.TemporaryDirectory(dir=machine)
        self.home = os.path.join(self.tmp.name, "home")
        os.makedirs(self.home)
        self.root = os.path.join(self.tmp.name, "notes")
        os.makedirs(os.path.join(self.root, "prompts"))
        self.note = os.path.join(self.root, "prompts", "project-prompts.md")
        self.transcript = os.path.join(self.tmp.name, SID + ".jsonl")
        self.deny = os.path.join(self.tmp.name, "identity-deny")
        with open(self.deny, "w", encoding="utf-8") as fh:
            fh.write(DENIED + "\n")
        self.git("init", "-q")
        self.git("config", "user.email", "agent@example.com")
        self.git("config", "user.name", "Test Agent")
        self.git("commit", "-q", "--allow-empty", "-m", "chore: start")

    def git(self, *args: str) -> str:
        return subprocess.run(["git", "-C", self.root, *args], check=True, capture_output=True, text=True).stdout

    def args(self, extra: tuple[str, ...], session: bool) -> list[str]:
        out = ["--project", "Demo", "--label", "demo-coordinator", "--note", self.note, *extra]
        return out if "--transcript" in extra or session else out + ["--transcript", self.transcript]

    def run(self, *extra: str, session: str = "", env: dict | None = None) -> subprocess.CompletedProcess:
        """The tool run as a plain child process with the temp home; SESSION sets
        CLAUDE_CODE_SESSION_ID in place of --transcript, and ENV adds to or replaces its variables."""
        env = {"PATH": os.environ["PATH"], "HOME": self.home, "GIT_IDENTITY_DENY_FILE": self.deny,
               "GIT_CONFIG_GLOBAL": "/dev/null", "COLLECT_PROMPTS_TZ": "America/Denver", **(env or {})}
        if session:
            env["CLAUDE_CODE_SESSION_ID"] = session
        cmd = [sys.executable, "-I", "-c", AS, HERE, *self.args(extra, bool(session))]
        return subprocess.run(cmd, env=env, capture_output=True, text=True)

    def read(self) -> str:
        with open(self.note, encoding="utf-8") as fh:
            return fh.read()

    def commits(self) -> int:
        return int(self.git("rev-list", "--count", "HEAD").strip())


class CollectPrompts(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.machine = tempfile.TemporaryDirectory()

    @classmethod
    def tearDownClass(cls) -> None:
        cls.machine.cleanup()

    def setUp(self) -> None:
        self.notes = Notes(os.path.realpath(self.machine.name))
        self.addCleanup(self.notes.tmp.cleanup)

    def dry(self, entries: list[dict]) -> subprocess.CompletedProcess:
        write_jsonl(self.notes.transcript, entries)
        return self.notes.run("--dry-run")

    def test_keeps_typed_prompts_and_drops_hook_summary_cron_notification_and_handback_entries(self) -> None:
        out = self.dry([typed("2026-12-20T09:00:00.000Z", "TYPEDTEXT " + LONG, "u1"),
                        typed("2026-12-20T09:05:00.000Z", "short one", "u2"), *machine_entries()])
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("TYPEDTEXT", out.stdout)
        for marker in ("HOOKTEXT", "SKILLBODY", "SUMMARY", "CRONTEXT", "NOTIFYTEXT", "QUEUEDNOTIFY", "HANDBACK"):
            self.assertNotIn(marker, out.stdout)
        self.assertIn("1 of its 2 prompts run over 50 words", out.stdout)
        self.assertIn("### 2026-12-20T09:00:00Z (2026-12-20 02:00 MST), 73 words", out.stdout)

    def test_skips_an_entry_whose_origin_or_message_is_a_string(self) -> None:
        odd = [{**typed("2026-12-20T09:01:00.000Z", "ODDORIGIN " + LONG, "u3"), "origin": "human"},
               {**typed("2026-12-20T09:02:00.000Z", "x", "u4"), "message": "ODDMESSAGE"}]
        out = self.dry([typed("2026-12-20T09:00:00.000Z", "TYPEDTEXT " + LONG, "u1"), *odd])
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("TYPEDTEXT", out.stdout)
        self.assertNotIn("ODD", out.stdout)

    def test_finds_a_prompt_queued_while_the_agent_was_working(self) -> None:
        out = self.dry([typed("2026-12-20T09:00:00.000Z", "first " + LONG, "u1"),
                        *queued("2026-12-20T09:03:00.000Z", "QUEUEDTEXT " + LONG, "a1")])
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("QUEUEDTEXT", out.stdout)
        self.assertIn("2 of its 2 prompts", out.stdout)

    def test_an_edited_resend_shows_only_the_text_that_was_sent(self) -> None:
        draft = {"type": "queue-operation", "operation": "enqueue", "timestamp": "2026-12-20T09:02:00.000Z",
                 "sessionId": SID, "content": "DRAFTONLY " + LONG}
        pulled = {"type": "queue-operation", "operation": "popAll", "timestamp": "2026-12-20T09:02:05.000Z",
                  "sessionId": SID, "content": "DRAFTONLY " + LONG}
        out = self.dry([draft, pulled, *queued("2026-12-20T09:02:20.000Z", "SENT " + LONG + " and more", "a1")])
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("SENT", out.stdout)
        self.assertNotIn("DRAFTONLY", out.stdout)
        self.assertIn("1 of its 1 prompts", out.stdout)

    def test_shows_a_slash_command_as_the_command_and_its_words(self) -> None:
        raw = ("<command-message>pstack:swarm</command-message>\n<command-name>/pstack:swarm</command-name>\n"
               "<command-args>" + LONG + "</command-args>")
        out = self.dry([typed("2026-12-20T09:00:00.000Z", raw, "u1")])
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("\n/pstack:swarm please read", out.stdout)
        self.assertNotIn("<command-", out.stdout)

    def test_a_rerun_changes_nothing_and_commits_only_the_note(self) -> None:
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", LONG, "u1")])
        with open(os.path.join(self.notes.root, "other.md"), "w", encoding="utf-8") as fh:
            fh.write("someone else's staged work\n")
        self.notes.git("add", "other.md")
        first = self.notes.run()
        self.assertEqual(first.returncode, 0, first.stderr)
        note, commits = self.notes.read(), self.notes.commits()
        self.assertTrue(note.startswith("---\ntype: resource\ntitle: Project prompts\n"))
        self.assertIn("\n## Demo (demo-coordinator)\n", note)
        self.assertEqual(self.notes.git("show", "--name-only", "--format=", "HEAD").split(),
                         ["prompts/project-prompts.md"])
        self.assertIn("other.md", self.notes.git("diff", "--cached", "--name-only"))
        again = self.notes.run()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(self.notes.read(), note)
        self.assertEqual(self.notes.commits(), commits)
        self.assertIn("no change", again.stdout)

    def test_never_touches_another_section_even_with_a_heading_inside_a_quoted_prompt(self) -> None:
        before = ("---\ntype: resource\ntitle: Project prompts\nupdated: 2026-12-01\ntags:\n  - prompts\n---\n\n"
                  "# Project prompts\n\nIntro.\n\n## Alpha (alpha-one)\n\n````text\nquoted\n## Fake heading\n````\n\n"
                  "## Demo (demo-coordinator)\n\nOld intro.\n\n````text\nold quote\n## Old inner heading\n````\n\n"
                  "old tail\n\n## Beta (beta-two)\n\n```text\n## Also fake\n```\nBeta words.\n")
        with open(self.notes.note, "w", encoding="utf-8") as fh:
            fh.write(before)
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", LONG + "\n````\ninner fence", "u1")])
        out = self.notes.run()
        self.assertEqual(out.returncode, 0, out.stderr)
        after = self.notes.read()
        alpha = "## Alpha (alpha-one)\n\n````text\nquoted\n## Fake heading\n````\n\n"
        beta = "## Beta (beta-two)\n\n```text\n## Also fake\n```\nBeta words.\n"
        self.assertIn(alpha + "## Demo (demo-coordinator)\n", after)
        self.assertTrue(after.endswith("\n\n" + beta))
        for gone in ("Old intro.", "old quote", "Old inner heading", "old tail"):
            self.assertNotIn(gone, after)
        self.assertIn("`````text\n", after)
        self.assertNotIn("updated: 2026-12-01", after)

    def test_refuses_when_an_open_fence_above_would_swallow_the_section(self) -> None:
        before = "# Project prompts\n\n## Alpha (alpha-one)\n\n```text\nnever closed\n"
        with open(self.notes.note, "w", encoding="utf-8") as fh:
            fh.write(before)
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", LONG, "u1")])
        out = self.notes.run()
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("REFUSED", out.stderr)
        self.assertEqual(self.notes.read(), before)

    def test_refuses_a_secret_shaped_prompt_without_printing_it(self) -> None:
        value = "AKIA" + "QX7Z" * 4
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", LONG + "\nkey " + value, "u1")])
        for extra in ((), ("--dry-run",)):
            out = self.notes.run(*extra)
            self.assertNotEqual(out.returncode, 0)
            self.assertIn("2026-12-20T09:00:00Z", out.stderr)
            self.assertIn("aws-access-key", out.stderr)
            self.assertNotIn(value, out.stdout + out.stderr)
        self.assertFalse(os.path.exists(self.notes.note))

    def test_an_omitted_passage_stays_omitted_on_rerun(self) -> None:
        text = LONG + "\nSTEPONE open the page\nSTEPTWO send the request\nafter the steps"
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", text, "u1")])
        first = self.notes.run("--omit", "2026-12-20T09:00:00Z", "2-3", "steps to reproduce")
        self.assertEqual(first.returncode, 0, first.stderr)
        again = self.notes.run()
        self.assertEqual(again.returncode, 0, again.stderr)
        note = self.notes.read()
        self.assertNotIn("STEPONE", note)
        self.assertNotIn("STEPTWO", note)
        self.assertIn("[lines 2 to 3 left out: steps to reproduce]\nafter the steps", note)
        self.assertIn("1 passage is left out", note)

    def test_a_quoted_step_named_by_its_first_and_last_words_stays_out_and_its_words_stay_out_of_the_record(
            self) -> None:
        text = LONG + 'fix this too: "1. STEPSTART sign in as the victim STEPEND." so it reads as a placeholder'
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", text, "u1")])
        first = self.notes.run("--omit", "2026-12-20T09:00:00Z", '"1. STEPSTART...STEPEND."', "quoted step")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(self.notes.run().returncode, 0)
        note = self.notes.read()
        self.assertIn('fix this too: [passage left out: quoted step] so it reads as a placeholder', note)
        self.assertNotIn("STEPSTART", note)
        self.assertNotIn("victim", note)

    def test_omitting_the_lines_that_hold_a_secret_lets_the_write_go_ahead(self) -> None:
        text = LONG + "\npassword=" + "Qz8!vLx2#mW9"
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", text, "u1")])
        self.assertNotEqual(self.notes.run().returncode, 0)
        out = self.notes.run("--omit", "2026-12-20T09:00:00Z", "2", "a test password")
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertNotIn("Qz8!vLx2", self.notes.read())

    def test_reads_the_current_session_from_the_harness_session_files(self) -> None:
        project = os.path.join(self.notes.home, ".claude", "projects", "-demo")
        os.makedirs(project)
        write_jsonl(os.path.join(project, SID + ".jsonl"), [typed("2026-12-20T09:00:00.000Z", "HOMETEXT " + LONG, "u1")])
        out = self.notes.run("--dry-run", session=SID)
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("HOMETEXT", out.stdout)

    def test_refuses_a_notes_repo_whose_commit_identity_is_on_the_deny_list_before_writing(self) -> None:
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", LONG, "u1")])
        self.notes.git("config", "user.email", DENIED)
        commits = self.notes.commits()
        out = self.notes.run()
        self.assertEqual(out.returncode, 1, out.stdout)
        self.assertIn("git-identity-guard refuses a commit", out.stderr)
        self.assertNotIn(DENIED, out.stdout + out.stderr)
        self.assertFalse(os.path.exists(self.notes.note))
        self.assertEqual(self.notes.commits(), commits)

    def test_refuses_to_write_without_jq_since_the_identity_guard_then_passes_a_denied_identity(self) -> None:
        bindir = os.path.join(self.notes.tmp.name, "bin")
        os.makedirs(bindir)
        for tool in ("git", "prose-lint", "git-identity-guard"):
            os.symlink(shutil.which(tool), os.path.join(bindir, tool))
        os.symlink(sys.executable, os.path.join(bindir, "python3"))
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", LONG, "u1")])
        self.notes.git("config", "user.email", DENIED)
        out = self.notes.run(env={"PATH": bindir + os.pathsep + "/bin"})
        self.assertEqual(out.returncode, 1, out.stdout + out.stderr)
        self.assertIn("jq is not on PATH", out.stderr)
        self.assertFalse(os.path.exists(self.notes.note))

    def test_refuses_a_commit_identity_in_the_environment_since_the_identity_guard_reads_only_config(self) -> None:
        write_jsonl(self.notes.transcript, [typed("2026-12-20T09:00:00.000Z", LONG, "u1")])
        for var in ("GIT_AUTHOR_EMAIL", "GIT_COMMITTER_EMAIL", "GIT_AUTHOR_NAME", "GIT_COMMITTER_NAME"):
            with self.subTest(var=var):
                out = self.notes.run(env={var: DENIED})
                self.assertEqual(out.returncode, 1, out.stdout + out.stderr)
                self.assertIn(f"{var} is set in the environment", out.stderr)
                self.assertNotIn(DENIED, out.stdout + out.stderr)
                self.assertFalse(os.path.exists(self.notes.note))

    def test_refuses_a_transcript_from_a_harness_it_does_not_read(self) -> None:
        codex = [{"timestamp": "2026-12-20T09:00:00.000Z", "type": "session_meta", "payload": {"id": "x"}},
                 {"timestamp": "2026-12-20T09:00:01.000Z", "type": "response_item",
                  "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": LONG}]}}]
        out = self.dry(codex)
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("not supported", out.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
