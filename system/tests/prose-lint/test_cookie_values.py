"""The secret rule reads a cookie the way a request carries it, and passes one whose values are placeholders.

Regressions it catches: a Cookie header whose session value sat after a placeholder pair, in a curl -b or --cookie
argument, in a cookies dict or below its key on a continued line went through prose-lint and the outbox as plain
text, while `Cookie: session=$SESSION` was the only form anyone checked. Every value below is invented.
"""
import re
import sys
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lint_support import load_lint, rules_in, run_lint  # noqa: E402

import outbox_shapes  # noqa: E402

LINT = load_lint()
LITERAL = "Ex4mple" + "N0tReal" + "Tok3nValu" + "e9QzWx7Vb"
SITE = "https://host.example.com/"
COOKIE_REFUSED = (
    "Cookie: session=<SESSION>; JSESSIONID=" + LITERAL,
    "Cookie: JSESSIONID=<X>" + LITERAL,
    "Cookie: a=$A ; JSESSIONID=" + LITERAL,
    'Cookie: JSESSIONID="%s"' % LITERAL,
    "Cookie: JSESSIONID=" + LITERAL[:10] + "/" + LITERAL[10:],
    "CoOkIe: JSESSIONID=" + LITERAL,
    "Cookie: session=$SESSION; token=" + LITERAL,
    "Cookie: session=%s; csrf=${CSRF}" % LITERAL,
    "Cookie: theme=dark; prefs=" + LITERAL,
    "Cookie: " + LITERAL,
    "Cookie: flag; " + LITERAL,
    "Cookie: JSESSIONID%3D" + LITERAL,
    *("Cookie: session=" + value for value in (
        "$X-" + LITERAL[:21], "${X:-" + LITERAL + "}", "$2a" + "$10$" + LITERAL, "REDACTED" + LITERAL,
        "***" + LITERAL, "[" + LITERAL + "]", "..." + LITERAL)),
    "Cookie: r=/%s/%s" % (LITERAL[:12], LITERAL[12:]),
    "Cookie: next=%scb?code=%s" % (SITE, LITERAL),
    'curl -b "JSESSIONID=%s" %s' % (LITERAL, SITE),
    "curl -b 'JSESSIONID=%s' %s" % (LITERAL, SITE),
    "curl -b JSESSIONID=%s %s" % (LITERAL, SITE),
    'curl -skb "theme=dark; PHPSESSID=%s" %s' % (LITERAL, SITE),
    'curl --cookie "JSESSIONID=%s/%s" %s' % (LITERAL[:12], LITERAL[12:], SITE),
    'curl -b "theme=dark; \\\nJSESSIONID=%s" %s' % (LITERAL, SITE),
    'requests.get(url, cookies={"JSESSIONID": "%s"})' % LITERAL,
    "cookies = {\n    'theme': 'dark',\n    'PHPSESSID': '%s',\n}" % LITERAL,
    'curl -H "Cookie: theme=dark; \\\nJSESSIONID=%s" %s' % (LITERAL, SITE),
    "headers:\n  Cookie:\n    JSESSIONID=" + LITERAL,
    '{\n  "Cookie":\n    "theme=dark; PHPSESSID=%s"\n}' % LITERAL,
    "headers:\n  - Cookie:\n      JSESSIONID=" + LITERAL,
    "headers:\n  Cookie: >-\n    JSESSIONID=" + LITERAL,
    "headers:\n  Cookie: |\n    JSESSIONID=" + LITERAL,
    'cookies = {\n    "JSESSIONID":\n        "%s",\n}' % LITERAL,
    'requests.get(url, cookies=dict(JSESSIONID="%s"))' % LITERAL,
    "const cookies = {JSESSIONID: '%s'};" % LITERAL,
    "Cookie: sid=/3f9a2b7c1d/8e4f6a0b2c9d",
    "Cookie: sid=/4829173650192837465",
    "Cookie: sid=/qzxvbnmlkjhgfdsapoiuyt",
    "Cookie: sid=a8f3c9d2-e1b7-4f4a-a6c3-d9e8b2f1a7c4://x",
    "Cookie: sid=f3c9d2e1b7f4a6c3d9e8b2f1a7c4d6a8://x",
    "curl -b PHPSESSID='%s' %s" % (LITERAL, SITE),
    'curl --cookie=JSESSIONID="%s" %s' % (LITERAL, SITE),
)
COOKIE_PASSED = (
    "Cookie: session=$SESSION",
    "Cookie: session=${SESSION}; theme=$THEME",
    'Cookie: session=<SESSION>; other="<OTHER>"',
    "Cookie: session=REDACTED",
    "Cookie: theme=dark",
    'curl -H "Cookie: session=$SESSION" https://app.example.invalid/api/me',
    'curl -b "session=$SESSION" https://app.example.invalid/api/me',
    "curl -H 'Cookie: session=$SESSION; csrf=${CSRF}' https://app.example.invalid/api/me",
    'curl -s -H "Cookie: $SESSION_COOKIE" https://app.example.invalid/api/me',
    "# Run: ATTACKER_COOKIE=... OWN_NOTE=... ./note-read.sh",
    '{"headers": {"Cookie": "session=$SESSION"}}',
    'headers={"Cookie": "session=$SESSION"}',
    '{"Cookie":"session=$SESSION","trace":"%s"}' % LITERAL,
    'curl -H"Cookie: session=$SESSION" https://host.example.com/',
    "if (document.cookie === '') {",
    'COOKIE = f"session={sid}"',
    "Cookie: theme=dark; return_to=/account/settings/profile",
    "Cookie: next=%sdashboard" % SITE,
    'curl --cookie "JSESSIONID=<SESSION>" ' + SITE,
    "curl -b 'JSESSIONID=${SESSION}; theme=dark' " + SITE,
    "curl -c jar.txt -b jar.txt " + SITE,
    "curl -b ./jar " + SITE,
    "curl -b session-cookies.txt " + SITE,
    'curl --cookie "session-cookies.txt" ' + SITE,
    "tar -b 20 -cf out.tar build/",
    'cookies = {\n    "JSESSIONID": "REDACTED",\n    "next": "%sdashboard",\n}' % SITE,
    "requests.get(url, cookies=jar)",
    'curl -H "Cookie: theme=dark; \\\nJSESSIONID=$SESSION" ' + SITE,
    '{\n  "Cookie":\n    "JSESSIONID=<SESSION>"\n}',
    "The request sent this Cookie:\nthe theme and the session, both short.",
    "Set the header named Cookie:\nx-trace-id=" + LITERAL,
    "curl -b ./results/run=a1b2c3d4e5f6a7b8c9d0/cookies.txt " + SITE,
    "curl -b /data/date=2026-12-21T14:25:00Z/cookies.txt " + SITE,
    "Cookie: next=/account/notifications/preferences",
    "Cookie: back=/orders/48291/items",
    "headers:\n  Cookie: >-\n    JSESSIONID=$SESSION",
    'requests.get(url, cookies=dict(JSESSIONID="$SESSION"))',
    'const cookies = {JSESSIONID: "<SESSION>"};',
    "Cookie: next=http://host.example.com/account/settings",
    "curl -b PHPSESSID='$SESSION' " + SITE,
)


def body(text):
    return run_lint(["--profile", "github-body"], stdin=text)


class CookieValues(unittest.TestCase):
    def test_a_cookie_fails_when_any_value_is_shaped_like_a_secret_wherever_it_is_written(self):
        for line in COOKIE_REFUSED:
            with self.subTest(line):
                rc, out, _ = body("Send it with:\n\n```\n%s\n```\n" % line)
                self.assertEqual((rc, rules_in(out)), (1, {"secret"}))

    def test_a_cookie_of_placeholders_plain_paths_or_a_cookie_file_passes(self):
        for line in COOKIE_PASSED:
            with self.subTest(line):
                self.assertEqual(body("Send it with:\n\n```\n%s\n```\n" % line)[:2], (0, ""))

    def test_a_cookie_value_below_its_key_is_reported_on_its_own_line(self):
        text = "Send it with:\n\n```\nheaders:\n  Cookie:\n    JSESSIONID=%s%s\n```\n"
        rc, out, _ = body(text % (LITERAL, ""))
        self.assertEqual((rc, re.findall(r"^-:(\d+): (\S+):", out, re.M)), (1, [("6", "secret")]))
        self.assertEqual(body(text % (LITERAL, "  # prose-lint allow secret: a made-up value"))[:2], (0, ""))

    def test_a_set_cookie_header_is_judged_as_one_value(self):
        for line in ("Set-Cookie: session=$SESSION; Path=/; HttpOnly", "Set-Cookie: session=%s; Path=/" % LITERAL):
            with self.subTest(line):
                rc, out, _ = body("The reply sets:\n\n```\n%s\n```\n" % line)
                self.assertEqual((rc, rules_in(out)), (1, {"secret"}))

    def test_the_outbox_and_other_one_text_callers_read_cookies_too(self):
        self.assertEqual(outbox_shapes.find_secret("Cookie: session=$SESSION; token=" + LITERAL), "cookie")
        self.assertIsNone(outbox_shapes.find_secret("Cookie: session=$SESSION; theme=dark"))

    def test_4_times_as_many_continued_cookie_lines_cost_under_8_times_as_much(self):
        def seconds(line, n):
            doc = LINT.parse("```\n" + "\n".join([line] * n) + "\n```\n", True)
            start = time.process_time()
            list(LINT.rule_plaintext(doc, {"secret"}, "plaintext"))
            return time.process_time() - start

        for line in ("Cookie: session=$SESSION; theme=dark \\", '  -H "Cookie: session=$SESSION; theme=dark \\',
                     '"Cookie": "session=$SESSION; theme=dark \\', "Cookie:"):
            with self.subTest(line):
                ratio = min(seconds(line, 2000) for _ in range(3)) / min(seconds(line, 500) for _ in range(3))
                self.assertLess(ratio, 8)


if __name__ == "__main__":
    unittest.main()
