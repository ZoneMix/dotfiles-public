"""Credential shapes a draft must not carry.

find_secret(text) names the first value in text that is shaped like a credential, else it gives None.
cookie_leak_starts(text) gives the offset where each cookie value shaped like a secret starts. The token
shapes follow each issuer's public format:
- PEM private-key labels: RFC 7468.
- AWS access key ids by their unique-id prefixes: the AWS IAM User Guide, "IAM identifiers".
- GitHub tokens by prefix (ghp_, gho_, ghu_, ghs_, ghr_, github_pat_): GitHub Docs, "About authentication
  to GitHub".
- Slack tokens (xox*-, xapp-) and incoming webhook URLs: the Slack API docs, "Token types" and "Sending
  messages using incoming webhooks".
- Google API keys (AIza), OAuth access tokens (ya29.), refresh tokens (1//) and client secrets (GOCSPX-):
  the Google Cloud docs on API keys and on OAuth 2.0.
- sk- secret keys: the OpenAI and Anthropic API references on authentication.
- JSON Web Tokens: RFC 7519. Bearer tokens: RFC 6750. Basic credentials: RFC 7617. A password in a URL's
  userinfo: RFC 3986, and in an Oracle thin JDBC URL: Oracle's JDBC Developer's Guide.
A value read by its key (key: value, <key>value</key>, --key value) counts when its key names a secret and
it is shaped like one. A value that is wholly a placeholder, such as $SESSION, passes.
"""
from __future__ import annotations

from base64 import b64decode
from collections import Counter
from contextlib import suppress
from math import log2
from re import compile as rx
from typing import Iterator

_WORDY = "A-Za-z0-9_-"
_DASHES = "-" * 5


def _edged(core: str):
    """core as the val group, with no token character on either side."""
    return rx(f"(?<![{_WORDY}])(?P<val>{core})(?![{_WORDY}])")


_AWS_PREFIXES = "AKIA ASIA ABIA ACCA AGPA AIDA AIPA AKPA ANPA ANVA APKA AROA ASCA".split()
_GOOGLE = (r"AIza[0-9A-Za-z_-]{35}", r"ya29\.[0-9A-Za-z_-]{20,2048}", r"1//0[0-9A-Za-z_-]{30,512}",
           r"GOCSPX-[0-9A-Za-z_-]{20,80}")
TOKEN_SHAPES = (
    ("private-key", rx(f"(?P<val>{_DASHES}BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?{_DASHES})")),
    ("jdbc", rx(r"""(?i)jdbc:oracle:thin:[^/@\s:"']+/(?P<val>[^@\s"']+)@""")),
    ("url-login", rx(r"""(?i)\b[a-z][a-z0-9+.-]{1,20}://[^\s/:@"'<>]{1,128}:(?P<val>[^\s/@"'<>]{1,256})@""")),
    ("aws-access-key", rx("(?<![A-Z0-9])(?P<val>(?:" + "|".join(_AWS_PREFIXES) + ")[A-Z0-9]{16})(?![A-Z0-9])")),
    ("github", _edged(r"gh[pousr]_[A-Za-z0-9]{36,255}|github_pat_[A-Za-z0-9_]{22,255}")),
    ("slack", _edged(r"xox[abposr]-[A-Za-z0-9-]{10,250}|xapp-\d-[A-Za-z0-9-]{10,250}")),
    ("slack", rx(r"hooks\.slack\.com/services/(?P<val>T[A-Z0-9]{6,}/B[A-Z0-9]{6,}/[A-Za-z0-9]{16,})")),
    ("api-key", _edged("|".join((r"sk-(?:proj-|svcacct-|admin-|ant-)?[A-Za-z0-9_-]{20,250}",) + _GOOGLE))),
    ("jwt", _edged(r"eyJ[A-Za-z0-9_-]{6,}\.eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]*")),
    ("bearer", rx(r"(?i)\bbearer\s+(?P<val>[A-Za-z0-9._~+/-]{12,4096}=*)(?![A-Za-z0-9._~+/=-])")),
    ("basic", rx(r"(?i)\bbasic\s+(?P<val>[A-Za-z0-9+/]{8,1024}={0,2})(?![A-Za-z0-9+/=])")),
)

_UNSPLIT = r"""[^\s"'&,<>;]"""
_KEYED = rx(r"""(?P<kq>["']?)(?P<key>[A-Za-z_][A-Za-z0-9_.-]{0,80})(?P=kq)[ \t]*(?P<sep>=>|:|=)[ \t]*"""
            r"""(?:"(?P<dq>(?:[^"\\\n]|\\.){1,4096})"|'(?P<sq>[^'\n]{1,4096})'|(?P<bare>"""
            + _UNSPLIT + "{1,4096}))")
_COOKIE_RUN = rx(_UNSPLIT + r"+(?:;[ \t]*" + _UNSPLIT + "+)*")
_COOKIE_HEADER = rx(r"""(?i)(?P<q>["'`]?)(?<![\w.])(?<!set-)(?P<name>cookie)(?P<kq>(?P=q))?[ \t]*"""
                    r"""(?::|(?:=>|=)(?=[ \t]*["'`]))[ \t]*""")
_CURL_COOKIE = rx(r"""(?<!\S)(?:-[A-Za-z]*b[ \t]*|--cookie(?:[ \t]+|=))(?!["']?(?:\.{1,2}|~)?/)(?:"""
                  r""""(?P<dq>(?:[^"\\\n]|\\[\s\S])*)"|'(?P<sq>[^'\n]*)'|(?P<bare>(?:[^\s"']|"[^"\n]*"|'[^'\n]*')+))""")
_COOKIE_DICT = rx(r"""(?i)(?<![\w.])["']?cookies["']?[ \t]*[=:][ \t]*"""
                  r"""(?:\{(?P<body>[^{}]*)\}|dict\((?P<args>[^()]*)\))""")
_DICT_ENTRY = rx(r"""[\w"'][ \t]*[:=]\s*(?P<q>["'])(?P<val>(?:(?!(?P=q))[^\n])*)(?P=q)""")
_PLAIN_PATH = rx(r"(?:https?:/)?(?:/(?:[a-z]{1,15}(?:[-_.][a-z]{1,15})*|\d{1,6}))+/?")
_LEADING = rx(r"[ \t]*")
_KEY_ALONE = rx(r"[ \t]*(?:-[ \t]+)?")
_BLOCK_MARK = rx(r"(?:[|>][+-]?)?")
_XML = rx(r"<(?P<key>[A-Za-z_][\w.-]{0,60})>(?P<val>[^<\n]{1,4096})</(?P=key)>")
_FLAG = rx(r"""(?<!\S)--(?P<key>[A-Za-z][\w-]{1,60})[ \t]+(?P<val>[^\s"'-][^\s"']{3,4096})""")
_LONG = rx(r"(?<![A-Za-z0-9_/+=.-])(?P<val>[A-Za-z0-9_-]{80,2048})(?![A-Za-z0-9_/+=.-])")
_CAMEL = rx(r"([a-z0-9])([A-Z])")
_PARTS = rx(r"[\s_.-]+")

_STRONG = frozenset("password passwd passphrase secret pass pwd pw".split())
_STRONG_TAIL = tuple("password passwd passphrase secret".split())
_GENERIC = frozenset("token apikey key auth authorization credential credentials cred creds session sessionid sid"
                     " cookie sig signature bearer jwt".split())
_GENERIC_TAIL = ("token", "apikey")
_NOT_SECRET = frozenset(
    "type url uri endpoint path file dir len length count expires expiry exp ttl name hint policy format method"
    " header field prefix required enabled set changed reset at ms time age version mode status label location"
    " lifetime rotation manager store provider strength min max error".split())
_PLACEHOLDER_WORDS = ("true false null none nil undefined required optional string bearer basic yes no n/a example"
                      " placeholder").split()
_PLACEHOLDER = rx(r"(?i)^(?:\$|<|\{\{|%\(|\[|redacted|\*{3}|\.{3}|x{4,}$|(?:"
                  + "|".join(_PLACEHOLDER_WORDS) + ")$)")
_WHOLE_PLACEHOLDER = rx(r"\$\w+|\$\{\w+\}|<[^>]*>|REDACTED")
_CODE_REF = rx(r"^(?:[A-Za-z_]\w*\(|(?:self|args|os|cfg|config|opts|options|env|settings)\.)")
_CLASS_TESTS = (lambda c: "a" <= c <= "z", lambda c: "A" <= c <= "Z", lambda c: "0" <= c <= "9",
                lambda c: not ("a" <= c <= "z" or "A" <= c <= "Z" or "0" <= c <= "9"))


def key_kind(key: str) -> str | None:
    """'strong' for a key that names a password or secret, 'generic' for a token-like key, else None."""
    words = [w for w in _PARTS.split(_CAMEL.sub(r"\1 \2", key.strip("-")).lower()) if w]
    if not words or words[-1] in _NOT_SECRET:
        return
    strong = any(w in _STRONG or w.endswith(_STRONG_TAIL) for w in words)
    generic = any(w in _GENERIC or w.endswith(_GENERIC_TAIL) for w in words)
    return "strong" if strong else ("generic" if generic else None)


def shannon(text: str) -> float:
    size = len(text)
    return sum(-(n / size) * log2(n / size) for n in Counter(text).values())


def char_classes(text: str) -> int:
    """How many of lower case, upper case, digits and other characters the text holds."""
    return sum(any(test(c) for c in text) for test in _CLASS_TESTS)


def shaped(kind: str, v: str, quoted: bool) -> bool:
    trivial = len(set(v)) < 2 or (not quoted and _CODE_REF.match(v) is not None)
    strong_ok = kind == "strong" and len(v) > 3
    generic_ok = kind != "strong" and len(v) > 15 and " " not in v and shannon(v) >= 3.0 and char_classes(v) > 1
    return not trivial and (strong_ok or generic_ok)


def value_counts(kind: str, value: str, quoted: bool) -> bool:
    text = value.strip()
    plain = _PLACEHOLDER.match(text) is None and (kind == "strong" or "/" not in text)
    return plain and shaped(kind, text, quoted)


def strip_quotes(value: str) -> str:
    wrapped = len(value) > 1 and value[0] in "\"'" and value[-1] == value[0]
    return value[1:-1] if wrapped else value


def value_stop(text: str, pos: int, quote: str) -> int:
    """Where a value ends: at its closing quote, else at its line's end. A quoted value goes on past each line a
    backslash continues and stops at the next quote, so no line is read for more than a few values."""
    size = len(text)
    while pos <= size:
        nl = text.find("\n", pos)
        eol = size if nl == -1 else nl
        shut = text.find(quote, pos, eol) if quote else -1
        if shut != -1:
            return shut
        if not quote or eol == size or text[eol - 1] != "\\":
            return eol
        pos = eol + 1
    return size


def header_value(text: str, m) -> tuple[int, str]:
    """Where a Cookie header's value starts, and the value, to the close of the quoted string that holds it or to
    the line's end. A key alone on its line, or with a YAML | or > after it, has its value on the next line."""
    pos, quote = m.end(), m.group("q")
    eol = value_stop(text, pos, "")
    line_start = text.rfind("\n", 0, m.start()) + 1
    below = (eol < len(text) and _BLOCK_MARK.fullmatch(text[pos:eol].strip()) is not None
             and _KEY_ALONE.fullmatch(text, line_start, m.start()) is not None)
    pos = _LEADING.match(text, eol + 1).end() if below else pos
    if below or m.group("kq"):
        quote = text[pos] if text[pos:pos + 1] in {'"', "'", "`"} else ""
        pos += len(quote)
    return pos, strip_quotes(text[pos:value_stop(text, pos, quote)].strip())


def cookie_value_secret(value: str) -> bool:
    """A cookie value shaped like a secret, unless it is wholly a placeholder such as $SESSION, or a path or URL of
    plain words such as /account/settings."""
    v = strip_quotes(value.strip())
    plain = _WHOLE_PLACEHOLDER.fullmatch(v) is not None or _PLAIN_PATH.fullmatch(v) is not None
    return not plain and shaped("generic", v, False)


def header_leaks(header: str) -> bool:
    return any(cookie_value_secret(part.partition("=")[2]) for part in header.split(";"))


def _quoted_group(m) -> str:
    return "dq" if m.group("dq") is not None else ("sq" if m.group("sq") is not None else "bare")


def cookie_leak_starts(text: str) -> Iterator[int]:
    """Where each cookie value shaped like a secret starts: in a Cookie header, in curl's -b or --cookie, or in a
    cookies dict or dict(). curl reads a -b value that starts as a path, or that holds no =, as a cookie file."""
    for m in _COOKIE_HEADER.finditer(text):
        pos, value = header_value(text, m)
        if header_leaks(value):
            yield pos
    for m in _CURL_COOKIE.finditer(text):
        which = _quoted_group(m)
        if header_leaks(m.group(which)):
            yield m.start(which)
    for m in _COOKIE_DICT.finditer(text):
        group = "args" if m.group("body") is None else "body"
        base = m.start(group)
        for entry in _DICT_ENTRY.finditer(m.group(group)):
            if cookie_value_secret(entry.group("val")):
                yield base + entry.start("val")


def live_pairs(value: str) -> list[str]:
    """The name=value pairs of a Cookie header, without those whose value is only a placeholder like $SESSION."""
    parts = [p.strip() for p in value.split(";")]
    return [p for p in parts if p and _WHOLE_PLACEHOLDER.fullmatch(p.partition("=")[2].strip()) is None]


def pair_counts(kind: str, key: str, value: str, quoted: bool) -> bool:
    if key.lower() == "cookie":
        return any(value_counts(kind, p, quoted) for p in live_pairs(value))
    return value_counts(kind, value, quoted)


def basic_text(v: str) -> str:
    """The decoded text of a Basic credential, or an empty string when it is not base64 of UTF-8."""
    with suppress(ValueError):
        return b64decode(v + "=" * (-len(v) % 4), validate=True).decode("utf-8")
    return ""


def token_counts(name: str, v: str) -> bool:
    held = name in {"url-login", "bearer"} and _PLACEHOLDER.match(v) is not None
    if name in {"bearer", "basic"}:
        raw = basic_text(v) if name == "basic" else ""
        return (raw.isprintable() and ":" in raw) if raw else (name == "bearer" and not held and char_classes(v) >= 2)
    return not held


def keyed_value(text: str, m) -> tuple[str, bool]:
    """The value of a key: value pair, and whether it was quoted. A bare strong value that opens its line runs to
    the line's end, and a bare Cookie value takes every pair after it."""
    group = _quoted_group(m)
    lo, hi = m.span(group)
    key = m.group("key")
    if group == "bare" and key.lower() == "cookie":
        return _COOKIE_RUN.match(text, lo).group(0), False
    line_start = text.rfind("\n", 0, m.start()) + 1
    if (group == "bare" and m.group("sep") in {":", "="} and key_kind(key) == "strong"
            and not text[line_start:m.start()].strip()):
        nl = text.find("\n", hi)
        hi = len(text) if nl == -1 else nl
        return text[lo:hi].rstrip().rstrip(",;"), False
    return text[lo:hi], group != "bare"


def keyed_hit(text: str) -> str | None:
    """The kind and form of the first value its key marks as a secret: key: value, <key>value</key>, --key value."""
    for m in _KEYED.finditer(text):
        k = key_kind(m.group("key"))
        if k and pair_counts(k, m.group("key"), *keyed_value(text, m)):
            return k + "-pair"
    for pattern, label in ((_XML, "xml"), (_FLAG, "flag")):
        for m in pattern.finditer(text):
            k = key_kind(m.group("key"))
            if k and value_counts(k, m.group("val"), False):
                return f"{k}-{label}"


def _token_seen(name: str, pattern, text: str) -> bool:
    values = (m.group("val") for m in pattern.finditer(text))
    return any(not v.startswith("REDACTED") and token_counts(name, v) for v in values)


def find_secret(text: str, cookie: bool | None = None, keyed: bool = True) -> str | None:
    """The shape name of the first credential-shaped value in text, or None. cookie says a secret-shaped cookie
    value starts in text, which prose-lint finds across a document's lines with cookie_leak_starts. A caller with 1
    text leaves it unset, and the text is read for cookies on its own. keyed=False skips the values read by their
    key, so only token shapes count."""
    cookie = any(True for _ in cookie_leak_starts(text)) if cookie is None else cookie
    shape = next((name for name, pattern in TOKEN_SHAPES if _token_seen(name, pattern, text)), None)
    if shape or cookie:
        return shape or "cookie"
    found = keyed_hit(text) if keyed else None
    if found:
        return found
    values = (m.group("val") for m in _LONG.finditer(text))
    long_token = any(shannon(v) >= 4.0 and char_classes(v) >= 3 for v in values)
    return "long-token" if long_token else None
