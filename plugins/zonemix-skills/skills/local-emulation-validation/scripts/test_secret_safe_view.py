"""Behaviour of secret_safe_view on a file another command is still writing, which
would read empty or cut short."""
import os
import subprocess
import sys
import tempfile
import time
import unittest

VIEWER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "secret_safe_view.py")


def view(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, "-I", VIEWER, *args], capture_output=True, text=True, timeout=60)


class EarlyRead(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = tempfile.TemporaryDirectory()
        self.out = os.path.join(self.dir.name, "poc-out.txt")
        self.producers = []

    def tearDown(self) -> None:
        for p in self.producers:
            p.kill()
            p.wait()
        self.dir.cleanup()

    def produce(self, script: str) -> subprocess.Popen:
        with open(self.out, "w") as fh:
            p = subprocess.Popen(["/bin/sh", "-c", script], stdout=fh)
        self.producers.append(p)
        return p

    def test_view_started_with_the_producer_shows_its_whole_output(self) -> None:
        self.produce("sleep 1.5; printf 'first line\\nlast line\\n'")
        r = view(self.out)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("first line", r.stdout)
        self.assertIn("last line", r.stdout)

    def test_producer_that_never_finishes_is_named_and_the_view_refused(self) -> None:
        p = self.produce("echo started; sleep 30")
        r = view(self.out, "--wait", "1")
        self.assertEqual(r.returncode, 3)
        self.assertIn(f"pid {p.pid}", r.stderr)
        self.assertIn("--partial", r.stderr)
        self.assertNotIn("started", r.stdout)

    def test_partial_shows_a_growing_file_now_and_says_so(self) -> None:
        self.produce("echo started; sleep 30")
        time.sleep(0.5)
        r = view(self.out, "--partial")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(r.stdout.startswith("PARTIAL: "), r.stdout)
        self.assertIn("started", r.stdout)

    def test_finished_empty_file_is_refused_with_the_reason(self) -> None:
        open(self.out, "w").close()
        os.utime(self.out, (time.time() - 60, time.time() - 60))
        r = view(self.out)
        self.assertEqual(r.returncode, 3)
        self.assertIn("is empty", r.stderr)

    def test_missing_file_is_refused_instead_of_printing_nothing(self) -> None:
        r = view(self.out)
        self.assertEqual(r.returncode, 2)
        self.assertIn("does not exist", r.stderr)

    def test_settled_file_is_still_masked(self) -> None:
        with open(self.out, "w") as fh:
            fh.write("db.password=Hunter2Hunter2\n")
        os.utime(self.out, (time.time() - 60, time.time() - 60))
        r = view(self.out)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("REDACTED(", r.stdout)
        self.assertNotIn("Hunter2Hunter2", r.stdout)


LEAK_SHAPES = {
    "hmac-key.properties": ("security-key=fakehmacvalue\n", ["fakehmacvalue"]),
    "job-args.yaml": ("args:\n  - --db-password=fakeflagvalue\n", ["fakeflagvalue"]),
    "context.xml": ('<Environment name="my_clientSecret_dev" value="faketomcatvalue"/>\n'
                    '<Parameter value="fakeparamvalue" name="db.password"/>\n', ["faketomcatvalue", "fakeparamvalue"]),
    "connect.py": ('conn = connect("db.lab.example", "admin", "Fake-Positional-06")\n'
                   'signing_key = """\nfakemultilinevalue\n"""\n', ["Fake-Positional-06", "fakemultilinevalue"]),
    "setup.md": ("tool conf client_secret Fake-Spaced-09\n", ["Fake-Spaced-09"]),
    "deploy.yaml": ("env:\n  - name: LAB_ACCESS_KEY\n    value: fakekubevalue\n", ["fakekubevalue"]),
}


class LeakShapes(unittest.TestCase):
    """1 fixture per shape that secret_safe_view.py's comments name: an HMAC
    key, CLI flags, Tomcat XML, a positional argument with a multi-line key, a spaced CLI pair and a Kubernetes env
    pair. Every value is made up."""

    def test_every_leak_shape_is_masked_and_never_printed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for name, (text, _) in LEAK_SHAPES.items():
                with open(os.path.join(tmp, name), "w") as fh:
                    fh.write(text)
            r = view(tmp)
            self.assertEqual(r.returncode, 0, r.stderr)
            for name, (_, values) in LEAK_SHAPES.items():
                with self.subTest(shape=name):
                    shown = [line for line in r.stdout.splitlines() if f"{name}:" in line]
                    self.assertTrue(any("REDACTED(" in line for line in shown), f"{name} shows no mask")
                    for value in values:
                        self.assertFalse(value in r.stdout + r.stderr, f"{name} printed its made-up value {value}")


if __name__ == "__main__":
    unittest.main()
