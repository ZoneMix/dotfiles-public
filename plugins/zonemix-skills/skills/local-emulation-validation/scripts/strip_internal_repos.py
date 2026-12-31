"""Build guard for local emulation: remove repository, mirror, registry and publish entries that point at the
client's internal hosts, so a build with network access resolves only from public registries.

Handles Maven (pom.xml, settings.xml), Gradle (build.gradle[.kts], settings.gradle[.kts]), npm and yarn
(.npmrc, .yarnrc[.yml]) and pip (pip.conf, requirements*.txt index lines). Rewrites files in place under
<src> and prints what it removed per file, never file contents. Then it rescans every file under <src> and exits 1
naming each file and line that still matches, since lockfiles, wrappers and Dockerfiles are not rewritten. Only a
clean rescan writes <src>/.lab-guard-ok, which `lab_run.sh --net build --src <src>` and `lab_build.sh --src <src>`
require.

Usage: python3 -I strip_internal_repos.py <src-dir> --internal-re 'corp\\.example'
"""
import argparse
import os
import re
import sys
import time

MAVEN_BLOCKS = ("repository", "pluginRepository", "mirror", "snapshotRepository")
MAVEN_WRAPPERS = ("distributionManagement",)
MARKER = ".lab-guard-ok"
RULE = ("local-emulation-validation/SKILL.md step 3: 'Run the build guard before any build that has network access.' "
        "Otherwise the build quietly resolves against the client's internal artifact server.")


def strip_maven(text: str, internal: re.Pattern) -> tuple:
    removed = 0
    for tag in MAVEN_BLOCKS:
        pat = re.compile(rf"\s*<{tag}>(?:(?!</{tag}>).)*?</{tag}>", re.S)
        for m in list(pat.finditer(text)):
            if internal.search(m.group(0)):
                text = text.replace(m.group(0), "", 1)
                removed += 1
    for tag in MAVEN_WRAPPERS:
        text, n = re.subn(rf"\s*<{tag}>.*?</{tag}>", "", text, flags=re.S)
        removed += n
    return text, removed


def strip_lines(text: str, internal: re.Pattern, keys: re.Pattern) -> tuple:
    out, removed = [], 0
    for line in text.splitlines(keepends=True):
        if keys.search(line) and internal.search(line):
            removed += 1
            continue
        out.append(line)
    return "".join(out), removed


def strip_gradle(text: str, internal: re.Pattern) -> tuple:
    pat = re.compile(r"maven\s*\{[^{}]*\}", re.S)
    removed = 0
    for m in list(pat.finditer(text)):
        if internal.search(m.group(0)):
            text = text.replace(m.group(0), "", 1)
            removed += 1
    text, n = strip_lines(text, internal, re.compile(r"\burl\b|maven\(|uri\("))
    return text, removed + n


def handler(name: str):
    if name in ("pom.xml", "settings.xml"):
        return strip_maven
    if re.fullmatch(r"(build|settings)\.gradle(\.kts)?", name):
        return strip_gradle
    if name in (".npmrc", ".yarnrc", ".yarnrc.yml"):
        return lambda t, i: strip_lines(t, i, re.compile(r"registry|npmRegistryServer|_auth|always-auth"))
    if name == "pip.conf" or re.fullmatch(r"requirements.*\.txt", name):
        return lambda t, i: strip_lines(t, i, re.compile(r"index-url|extra-index-url|trusted-host|find-links"))
    return None


def strip_tree(src: str, internal: re.Pattern) -> int:
    total = 0
    for root, dirs, files in os.walk(src):
        dirs[:] = [d for d in dirs if d not in (".git", "node_modules", "target", "build")]
        for name in files:
            fn = handler(name)
            if not fn:
                continue
            path = os.path.join(root, name)
            text = open(path, encoding="utf-8", errors="replace").read()
            new, n = fn(text, internal)
            if n:
                open(path, "w", encoding="utf-8").write(new)
                print(f"{os.path.relpath(path, src)}: removed {n} internal entr{'y' if n == 1 else 'ies'}")
                total += n
    return total


def remaining_matches(src: str, internal: re.Pattern) -> list:
    """Each line of any text file under src, build and dependency folders included, that still matches."""
    hits = []
    for root, dirs, files in os.walk(src):
        dirs.sort()
        for name in sorted(files):
            path = os.path.join(root, name)
            if os.path.islink(path) or not os.path.isfile(path):
                continue
            data = open(path, "rb").read()
            if b"\0" in data[:8192]:
                continue
            for no, line in enumerate(data.decode("utf-8", "replace").splitlines(), 1):
                if internal.search(line):
                    hits.append(f"{os.path.relpath(path, src)}:{no}")
    return hits


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("src")
    ap.add_argument("--internal-re", required=True, help="regex matching the client's internal host names")
    args = ap.parse_args()
    internal = re.compile(args.internal_re, re.I)
    marker = os.path.join(args.src, MARKER)
    if os.path.exists(marker):
        os.remove(marker)
    print(f"build guard: {strip_tree(args.src, internal)} internal entries removed")
    hits = remaining_matches(args.src, internal)
    if hits:
        print(f"build guard: FAILED, {len(hits)} lines still match --internal-re after rewriting:", file=sys.stderr)
        print("\n".join("  " + h for h in hits), file=sys.stderr)
        print(f"Rule: {RULE}\nRemove or rewrite each listed line in the lab copy, then run the guard again. "
              f"No {MARKER} was written, so lab_run.sh --net build and lab_build.sh refuse this tree.", file=sys.stderr)
        sys.exit(1)
    with open(marker, "w", encoding="utf-8") as f:
        f.write(f"build guard passed {time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}\n")
    print(f"build guard: rescan clean; wrote {marker}")


if __name__ == "__main__":
    main()
