"""Show config and source lines with secret-looking values masked, so reading a repo never prints a secret.

Agents can print credentials when they read config files, and a rule alone does not stop it.
This replaces `cat`, `grep` and `sed -n` on any file that may hold one: it prints the
key and the file:line, and replaces the value with REDACTED(len=N, sha8=...). The sha8 lets two files be
compared for the same secret without revealing it.

Viewing a command's output file before the command finishes gives an empty or partial file.
So a single file is shown only once no process holds it open for writing and it has not changed for a moment.

Usage: python3 -I secret_safe_view.py <file|dir> [--grep REGEX] [--lines A-B] [--wait SECONDS] [--partial]
"""
import argparse
import hashlib
import math
import os
import re
import subprocess
import sys
import time
from typing import NoReturn

SECRET_KEY = re.compile(
    r"(pass(word|wd|phrase)?|pwd|secret|token|key|credential|auth(orization)?|client[_-]?id|"
    r"connection(url|string|uri)|dsn|bearer|cookie|salt|keystore|hmac|signing|acl|seed|totp|otp|mfa)", re.I)
# Any key ending in or containing "key" (security-key, signingKey, aes.key) counts: a missed key prints an
# HMAC key in clear. XML elements and attributes are masked by XML_TAG and XML_ATTR below.
ASSIGN = re.compile(r"^(?P<pre>\s*(?:#+|//+|;+|--)?\s*[\"']?(?P<key>[\w.\-\[\]]+)[\"']?\s*[:=]\s*)(?P<val>.+?)(?P<post>[,;]?\s*)$")
INLINE = re.compile(r"(?P<pre>(?:[\"']?[\w.\-]*(?:pass|secret|token|key|auth|bearer)[\w.\-]*[\"']?\s*[:=,(]\s*))"
                    r"(?P<q>[\"'])(?P<val>[^\"']{4,})(?P=q)", re.I)
URI_CRED = re.compile(r"(?P<pre>[a-z][a-z0-9+.\-]*://[^:/@\s]*:)(?P<val>[^@\s]+)(?P<post>@)", re.I)
BEARER = re.compile(r"(?P<pre>(?:Bearer|Basic)\s+)(?P<val>[A-Za-z0-9+/=._\-]{8,})")
XML_TAG = re.compile(r"(?P<pre><(?P<tag>[\w.:\-]*(?:pass|pwd|secret|token|key|credential|auth)[\w.:\-]*)>)"
                     r"(?P<val>[^<]+)(?P<post></(?P=tag)>)", re.I)
XML_ATTR = re.compile(r"(?P<pre>\b[\w.:\-]*(?:pass|pwd|secret|token|key|credential)[\w.:\-]*\s*=\s*)(?P<q>[\"'])"
                      r"(?P<val>[^\"']+)(?P=q)", re.I)
# Dockerfile and shell forms: ENV KEY value, ARG KEY=value, export KEY=value, -e KEY=value.
DOCKER_ENV = re.compile(r"^(?P<pre>\s*(?:ENV|ARG)\s+(?P<key>[\w.\-]+)\s+)(?P<val>\S.*)$", re.I)
# Spring XML: <property name="password"><value>X</value></property> or value="X" on a secret-named property.
XML_PROP = re.compile(r"""(?P<pre><property\s+name=["'][\w.\-]*(?:pass|pwd|secret|token|key|credential)[\w.\-]*["'][^>]*?"""
                      r"""(?:value=["']|>\s*<value>))(?P<val>[^"'<]+)""", re.I)
# Tokens carried in a URL path or query, e.g. a package feed URL /F/<feed>/auth/<token>/ or ?token=...
URL_TOKEN = re.compile(r"""(?P<pre>/(?:auth|token|key|secret)/|[?&](?:token|key|secret|access_token|api_key|sig)=)"""
                       r"""(?P<val>[A-Za-z0-9._~%+=\-]{12,})(?=[/&"'<\s]|$)""", re.I)
# Command-line flags: --password X, --db-password=X, -p X is too ambiguous to mask. A rendered Job's args
# hold a password this way, and none of the patterns above match a flag.
CLI_FLAG = re.compile(r"""(?P<pre>(?<![\w-])--?[\w.-]*(?:pass(?:word|wd)?|secret|token|api[_-]?key|access[_-]?key|credential)[\w.-]*(?:\s+|=)["']?)"""
                      r"""(?P<val>[^\s"',\]]+)""", re.I)
# Tomcat context.xml and similar: <Environment name="app_clientSecret_dev" value="X"/> or <Parameter name=... value=...>.
# The secret word is in name= or key=, not in the value attribute, so XML_ATTR misses it.
XML_NAMED_VALUE = re.compile(r"""(?P<pre><[\w.:\-]+\b[^>]*?\b(?:name|key)\s*=\s*["'][\w.\-]*"""
                             r"""(?:pass|pwd|secret|token|key|credential|client_?id)[\w.\-]*["'][^>]*?\bvalue\s*=\s*["'])"""
                             r"""(?P<val>[^"']+)""", re.I)
XML_VALUE_FIRST = re.compile(r"""(?P<pre><[\w.:\-]+\b[^>]*?\bvalue\s*=\s*["'])(?P<val>[^"']+)(?P<post>["'][^>]*?\b(?:name|key)\s*=\s*"""
                             r"""["'][\w.\-]*(?:pass|pwd|secret|token|key|credential)[\w.\-]*["'])""", re.I)
SKIP_DIRS = {".git", "node_modules", "target", "build", "dist", ".venv"}


def mask(value: str) -> str:
    v = value.strip().strip("\"'")
    return f"REDACTED(len={len(v)}, sha8={hashlib.sha256(v.encode()).hexdigest()[:8]})"


# Regexes keyed on names keep missing new shapes (a positional password argument, or a
# multi-line key), so two shape-blind passes back them up: high-entropy literals, and blocks opened by a
# secret-named assignment or a PEM header, masked line by line until they close.
QUOTED = re.compile(r"""(?P<q>["'`])(?P<val>[^"'`\s]{8,})(?P=q)""")
BARE_TOKEN = re.compile(r"(?<![\w/.])[A-Za-z0-9+/_=\-]{32,}(?![\w/.])")
SECRET_WORD = re.compile(r"pass|pwd|secret|token|key|auth|credential|login|connect|cookie|salt", re.I)
BLOCK_OPEN = re.compile(r"""(?:pass|pwd|secret|token|key|credential|cert)[\w.\-]*["']?\s*[:=]\s*[\w.(]*?(?P<o>\"\"\"|'''|`|\(|\[)\s*$""", re.I)
PEM_OPEN = re.compile(r"-----BEGIN [A-Z ]*(?:PRIVATE KEY|CERTIFICATE|KEY)-----")
K8S_ENV_NAME = re.compile(r"""^\s*-?\s*name:\s*["']?[\w.\-]*(?:pass|pwd|secret|token|key|credential)[\w.\-]*["']?\s*$""", re.I)
K8S_ENV_VALUE = re.compile(r"""^(?P<pre>\s*value:\s*)(?P<val>\S.*)$""")
CLOSERS = {'"""': '"""', "'''": "'''", "`": "`", "(": ")", "[": "]"}


def entropy(v: str) -> float:
    n = len(v)
    return -sum(c / n * math.log2(c / n) for c in (v.count(ch) for ch in set(v)))


def classes(v: str) -> int:
    return sum(bool(re.search(p, v)) for p in (r"[a-z]", r"[A-Z]", r"[0-9]", r"[^A-Za-z0-9_.\-]"))


def shape_mask(line: str) -> str:
    secretish = bool(SECRET_WORD.search(line))

    def quoted(m: re.Match) -> str:
        v = m["val"]
        if v.startswith("REDACTED(") or "/" in v or v.startswith("http"):
            return m[0]
        if (secretish and classes(v) >= 2 and entropy(v) >= 2.5) or (len(v) >= 20 and classes(v) >= 2 and re.search(r"[0-9]|[^A-Za-z0-9_.\-]", v) and entropy(v) >= 3.5):
            return m["q"] + mask(v) + m["q"]
        return m[0]

    line = QUOTED.sub(quoted, line)
    line = spaced_mask(line)
    return BARE_TOKEN.sub(lambda m: mask(m[0]) if entropy(m[0]) >= 4.0 and "REDACTED" not in m[0] else m[0], line)


# `tool conf client_secret VALUE` and similar: the secret name and its value separated only by a space, in
# docs and shell snippets.
SPACED = re.compile(r"""(?P<pre>\b[\w.\-]*(?:client[_-]?secret|client[_-]?id|password|passwd|api[_-]?key|access[_-]?key|secret|token)\s+)"""
                    r"""(?P<val>[^\s`'"<>]{6,})""", re.I)


def spaced_mask(line: str) -> str:
    def repl(m: re.Match) -> str:
        v = m["val"]
        if v.startswith("REDACTED(") or not (classes(v) >= 2 or entropy(v) >= 3.5):
            return m[0]
        return m["pre"] + mask(v)

    return SPACED.sub(repl, line)


class Blocks:
    """Tracks a multi-line secret value so every line inside it is masked whole."""

    def __init__(self) -> None:
        self.close = None
        self.env_secret = False

    def step(self, raw: str):
        """Return the masked line if raw is inside a secret block, else None (and open one if raw starts it)."""
        if self.close:
            if self.close in raw:
                self.close = None
            return f"REDACTED(block line, len={len(raw.strip())})"
        # Kubernetes env pairs put the secret name and its value on separate lines (`- name: X_ACCESS_KEY`
        # then `value: ...`), so a line-by-line reader misses the value.
        was_env_secret, self.env_secret = self.env_secret, bool(K8S_ENV_NAME.search(raw))
        v = K8S_ENV_VALUE.match(raw)
        if was_env_secret and v:
            return v["pre"] + mask(v["val"])
        if PEM_OPEN.search(raw):
            self.close = "-----END"
            return "REDACTED(pem header)"
        m = BLOCK_OPEN.search(raw)
        if m:
            self.close = CLOSERS[m["o"]]
        return None


def clean(line: str) -> str:
    line = XML_NAMED_VALUE.sub(lambda m: m["pre"] + mask(m["val"]), line)
    line = XML_VALUE_FIRST.sub(lambda m: m["pre"] + mask(m["val"]) + m["post"], line)
    line = CLI_FLAG.sub(lambda m: m[0] if m["val"].startswith("REDACTED(") else m["pre"] + mask(m["val"]), line)
    line = URI_CRED.sub(lambda m: m["pre"] + mask(m["val"]) + m["post"], line)
    line = BEARER.sub(lambda m: m["pre"] + mask(m["val"]), line)
    line = XML_PROP.sub(lambda m: m["pre"] + mask(m["val"]), line)
    line = URL_TOKEN.sub(lambda m: m["pre"] + mask(m["val"]), line)
    line = XML_TAG.sub(lambda m: m["pre"] + mask(m["val"]) + m["post"], line)
    line = XML_ATTR.sub(lambda m: m["pre"] + m["q"] + mask(m["val"]) + m["q"], line)
    line = INLINE.sub(lambda m: m[0] if m["val"].startswith("REDACTED(") else m["pre"] + m["q"] + mask(m["val"]) + m["q"], line)
    d = DOCKER_ENV.match(line)
    if d and SECRET_KEY.search(d["key"]) and "REDACTED" not in d["val"]:
        return d["pre"] + mask(d["val"])
    head = re.match(r"^\s*(?:(?:export|set|ENV|ARG)\s+)?", line, re.I)[0]
    m = ASSIGN.match(line[len(head):])
    if m and SECRET_KEY.search(m["key"]) and "REDACTED" not in m["val"]:
        return head + m["pre"].lstrip() + mask(m["val"]) + m["post"]
    return shape_mask(line)


def files(path: str):
    if os.path.isfile(path):
        yield path
        return
    for root, dirs, names in os.walk(path):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for n in names:
            yield os.path.join(root, n)


SETTLE_SECONDS = 2.0
EXIT_MISSING, EXIT_NOT_READY = 2, 3


def writers(path: str) -> list:
    """Return "pid command" for each process holding path open for writing, from lsof."""
    try:
        out = subprocess.run(["lsof", "-w", "-F", "pca", "--", path], capture_output=True, text=True, timeout=20).stdout
    except (OSError, subprocess.TimeoutExpired):
        return []
    found, pid, cmd = [], "", ""
    for line in out.splitlines():
        tag, val = line[:1], line[1:]
        if tag == "p":
            pid, cmd = val, ""
        elif tag == "c":
            cmd = val
        elif tag == "a" and val in ("w", "u") and f"{pid} {cmd}" not in found:
            found.append(f"{pid} {cmd}")
    return found


def busy(path: str) -> str:
    """Return why path is still being written, or "" once it is settled."""
    held = writers(path)
    if held:
        return "held open for writing by pid " + ", pid ".join(held)
    if time.time() - os.stat(path).st_mtime < SETTLE_SECONDS:
        return f"changing (modified under {SETTLE_SECONDS:.0f} seconds ago)"
    return ""


def refuse(message: str, code: int) -> NoReturn:
    print("not shown: " + message, file=sys.stderr)
    sys.exit(code)


def wait_until_written(path: str, wait: float, partial: bool) -> None:
    """Block until the producer of path is done; exit with a message naming the fix if it never is."""
    deadline = time.monotonic() + wait
    reason = busy(path)
    if reason and partial:
        print(f"PARTIAL: {path} is still {reason}; lines below may be incomplete.")
        return
    if reason:
        print(f"waiting up to {wait:.0f}s: {path} is {reason}", file=sys.stderr)
    while reason and time.monotonic() < deadline:
        time.sleep(0.5)
        reason = busy(path)
    if reason:
        refuse(f"{path} is still {reason} after {wait:.0f}s. Wait for that command to finish, then rerun. "
               "For a log that never finishes, such as a running server's, rerun with --partial.", EXIT_NOT_READY)
    if os.path.getsize(path) == 0:
        refuse(f"{path} is empty and nothing is writing it. The command that writes it printed nothing or failed; "
               "check its exit status and stderr, then rerun.", EXIT_NOT_READY)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("path")
    ap.add_argument("--grep", help="only lines matching this regex")
    ap.add_argument("--lines", help="A-B line range (single file)")
    ap.add_argument("--wait", type=float, default=90, help="seconds to wait for a file still being written (default 90)")
    ap.add_argument("--partial", action="store_true", help="show a file that is still being written, marked PARTIAL")
    a = ap.parse_args()
    if not os.path.exists(a.path):
        refuse(f"{a.path} does not exist. If a command is about to write it, rerun after that command finishes.",
               EXIT_MISSING)
    if os.path.isfile(a.path):
        wait_until_written(a.path, a.wait, a.partial)
    pat = re.compile(a.grep, re.I) if a.grep else None
    lo, hi = (int(x) for x in a.lines.split("-")) if a.lines else (1, 10**9)
    for f in files(a.path):
        try:
            with open(f, encoding="utf-8", errors="replace") as fh:
                blocks = Blocks()
                for i, raw in enumerate(fh, 1):
                    inside = blocks.step(raw)
                    if i < lo or i > hi or (pat and not pat.search(raw)):
                        continue
                    print(f"{f}:{i}: {inside or clean(raw.rstrip())[:300]}")
        except OSError:
            continue


if __name__ == "__main__":
    main()
