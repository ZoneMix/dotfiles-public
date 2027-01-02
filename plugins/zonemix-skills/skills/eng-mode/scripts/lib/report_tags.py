"""Prepare release tags from a coordinator-selected source, then consume them offline once."""
import base64
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import stat
import subprocess
import sys
import tempfile
import time


def git(directory, *args, data=None, remote=False):
    env = {key: os.environ[key] for key in ("PATH", "HOME", "TMPDIR", "USER") if key in os.environ}
    env.update(GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1", GIT_ATTR_NOSYSTEM="1",
               GIT_NO_REPLACE_OBJECTS="1", GIT_NO_LAZY_FETCH="1", GIT_TERMINAL_PROMPT="0",
               GIT_ALLOW_PROTOCOL="https" if remote else "file", GIT_ASKPASS="/usr/bin/false")
    cmd = ["git", "-C", str(directory), "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false",
           "-c", "fetch.fsckObjects=true", "-c", "transfer.fsckObjects=true", "-c", "http.followRedirects=false"]
    if remote:
        cmd.extend(["-c", "credential.helper=!gh auth git-credential"])
    proc = subprocess.run([*cmd, *args], input=data or b"", env=env, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, timeout=120)
    if proc.returncode:
        raise ValueError(f"Git {args[0]} failed during release snapshot preparation or validation")
    return proc.stdout


def load(path):
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid != os.getuid() or info.st_size > 8388608:
        raise ValueError("invalid release snapshot file")
    return json.loads(path.read_bytes())


def save(path, value):
    payload = json.dumps(value, sort_keys=True).encode()
    if len(payload) > 8388608:
        raise ValueError("release snapshot exceeds the 8 MiB limit")
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        stream.write(payload)
    Path(stream.name).replace(path)


def policy_for(repo, policy):
    if policy["repo"] != str(repo) or not repo.is_absolute() or repo.resolve(strict=True) != repo:
        raise ValueError("wrong clone for release snapshot")
    source, modules = policy["source"], policy["modules"]
    if not isinstance(modules, list) or not 0 < len(modules) <= 32 or any(
            not re.fullmatch(r"[a-z][a-z0-9_-]*", name) for name in modules):
        raise ValueError("invalid release snapshot modules")
    if not re.fullmatch(r"https://[a-zA-Z0-9.-]+/[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+\.git", source):
        path = Path(source)
        if (not path.is_absolute() or path.resolve(strict=True) != path or not path.is_dir()
                or path == repo or repo in path.parents or repo == path.parent or
                git(path, "rev-parse", "--path-format=absolute", "--git-common-dir") ==
                git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir")):
            raise ValueError("invalid release snapshot source")
    return source, modules


def listing(folder, source, modules):
    names = [f"refs/tags/{m}/v*" for m in modules]
    text = git(folder, "ls-remote", "--tags", "--refs", "--", source, *names, remote=source.startswith("https:"))
    found = {}
    for line in text.decode().splitlines():
        oid, ref = line.split("\t")
        tag = ref.removeprefix("refs/tags/")
        if (not re.fullmatch(r"[a-f0-9]{40}", oid) or ref != "refs/tags/" + tag or tag in found
                or not re.fullmatch(r"[a-z][a-z0-9_-]*/v[0-9]+\.[0-9]+\.[0-9]+", tag)):
            raise ValueError("ambiguous release snapshot listing")
        found[tag] = oid
    if len(found) > 512 or {tag.split("/")[0] for tag in found} != set(modules):
        raise ValueError("missing or excessive release snapshot tags")
    return found


def target(name, data):
    header = data.split(b"\n", 3)[:3]
    if (len(data) > 65536 or len(header) != 3 or header[1:] != [b"type commit", b"tag " + name.encode()]
            or not re.fullmatch(rb"object [a-f0-9]{40}", header[0])):
        raise ValueError("release must be an annotated commit tag with its published name")
    return header[0][7:].decode()


def published_base(folder, source, branch):
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9./_-]*", branch):
        raise ValueError("invalid report target")
    ref = "refs/heads/" + branch
    git(folder, "check-ref-format", ref)
    text = git(folder, "ls-remote", "--exit-code", "--refs", "--", source, ref, remote=source.startswith("https:"))
    match = re.fullmatch(r"([a-f0-9]{40})\t" + re.escape(ref) + r"\n", text.decode())
    if not match:
        raise ValueError("missing or ambiguous published report target")
    return match[1]


def prepare(folder, source, modules, prior, branch):
    git(folder, "init", "-q", "--bare", "--template=", str(folder))
    base = published_base(folder, source, branch) if branch else None
    found = listing(folder, source, modules)
    if any(found.get(name) != oid for name, oid in prior.items()):
        raise ValueError("a previously published release changed or disappeared")
    refs = [f"refs/tags/{name}:refs/tags/{name}" for name in found]
    git(folder, "fetch", "-q", "--depth=1", "--no-tags", "--no-recurse-submodules", "--no-write-fetch-head",
        "--", source, *refs, remote=source.startswith("https:"))
    objects = {}
    for name, oid in found.items():
        if git(folder, "rev-parse", "--verify", "refs/tags/" + name).strip().decode() != oid:
            raise ValueError("release object changed during fetch")
        data = git(folder, "cat-file", "tag", oid)
        target(name, data)
        objects[name] = base64.b64encode(data).decode()
    if listing(folder, source, modules) != found or (branch and published_base(folder, source, branch) != base):
        raise ValueError("release list or target changed during preparation")
    return found, objects, base


def verify_branch(folder, revision, branch):
    ref = "refs/heads/" + branch
    admin = folder / "worktrees" / folder.with_suffix("").name
    if ((admin / "HEAD").read_bytes() != f"ref: {ref}\n".encode() or
            git(folder, "for-each-ref", "--format=%(objectname) %(refname) %(symref)", ref) !=
            f"{revision} {ref} \n".encode()):
        raise ValueError("the report branch or tip changed")


def references(folder, revision, branch=""):
    work = folder.with_suffix("")
    admin = folder / "worktrees" / work.name
    if (admin.resolve(strict=True) != admin or work.resolve(strict=True) != work or
            (work / ".git").read_bytes() != b"gitdir: " + os.fsencode(admin) + b"\n" or
            (admin / "gitdir").read_bytes() != os.fsencode(work / ".git") + b"\n" or
            (admin / "commondir").read_bytes() != b"../..\n" or
            (not branch and (admin / "HEAD").read_bytes() != revision.encode() + b"\n") or
            git(folder, "for-each-ref", "refs/replace/")):
        raise ValueError("changed release snapshot checkout or replacement refs")
    if branch:
        verify_branch(folder, revision, branch)
    refs = git(folder, "for-each-ref", "--format=%(objectname) %(refname) %(symref)", "refs/tags/")
    for row in refs.decode().splitlines():
        oid, ref, symref = row.split(" ")
        data = git(folder, "cat-file", "tag", oid)
        target(ref.removeprefix("refs/tags/"), data)
        if symref or git(folder, "hash-object", "-t", "tag", "--stdin", data=data).decode().strip() != oid:
            raise ValueError("changed release snapshot object")
    return hashlib.sha256(refs).hexdigest()


def consume(folder, state, snapshot, revision, history):
    if state["commit"] != revision:
        raise ValueError("release snapshot was prepared for another commit")
    if (not state["nonce"] or state["nonce"] != snapshot["nonce"] or
            not 0 <= time.time() - state["created"] <= 900 or state["tags"].keys() != snapshot["objects"].keys()):
        raise ValueError("stale, incomplete or superseded release snapshot")
    if git(folder, "for-each-ref", "refs/tags/"):
        raise ValueError("release snapshot requires a fresh report copy")
    updates = []
    if history:
        branch, base = history
        if (branch != state["branch"] or base != state["base"] or not re.fullmatch(r"[a-f0-9]{40}", base)
                or git(folder, "rev-parse", "--verify", "refs/remotes/origin/" + branch) != base.encode() + b"\n"):
            raise ValueError("report target differs from the published branch")
        git(folder, "check-ref-format", "refs/heads/" + branch)
        git(folder, "merge-base", "--is-ancestor", base, revision)
        updates.append(f"create refs/heads/{branch} {base}\n")
    for name, oid in state["tags"].items():
        data = base64.b64decode(snapshot["objects"][name], validate=True)
        commit = target(name, data)
        if (git(folder, "hash-object", "-t", "tag", "-w", "--stdin", data=data).decode().strip() != oid
                or git(folder, "cat-file", "-t", commit) != b"commit\n"):
            raise ValueError("release snapshot object changed or commit unavailable")
        updates.append(f"create refs/tags/{name} {oid}\n")
    git(folder, "update-ref", "--stdin", data="".join(updates).encode())
    return references(folder, revision)


def signature(policy):
    return hashlib.sha256(json.dumps(policy, sort_keys=True).encode()).hexdigest()


def main(action, repo_path, store_path, *extra):
    os.umask(0o077)
    repo, root = Path(repo_path), Path(store_path).parent
    config = Path(store_path + ".release-tags.json")
    snapshot = Path(store_path + ".release-snapshot.json")
    record = Path(store_path + ".release-state.json")
    if root.resolve(strict=True) != root or not root.is_absolute() or repo in root.parents or repo == root:
        raise ValueError("release snapshot needs a separate gate store")
    with os.fdopen(os.open(store_path + ".release-lock", os.O_RDWR | os.O_NOFOLLOW | os.O_CREAT, 0o600), "rb+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        policy = load(config)
        source, modules = policy_for(repo, policy)
        strict = "report_gate" in policy
        if strict and policy["report_gate"] != "make-v1":
            raise ValueError("unknown report gate policy")
        digest = signature(policy)
        state = load(record) if os.path.lexists(record) else {"policy": digest, "tags": {}}
        upgrade = strict and action == "prepare" and not state.get("nonce") and state["policy"] == signature(
            {k: v for k, v in policy.items() if k != "report_gate"})
        if state["policy"] != digest and not upgrade:
            raise ValueError("release snapshot policy changed")
        if action == "prepare" and len(extra) == 2 and re.fullmatch("[a-f0-9]{40}", extra[0]):
            save(record, dict(state, policy=digest, nonce=None))
            branch = extra[1] if strict else None
            if strict and not branch:
                raise ValueError("missing report target")
            with tempfile.TemporaryDirectory(dir=root) as tmp:
                tags, objects, base = prepare(Path(tmp), source, modules, state["tags"], branch)
            nonce = secrets.token_hex(16)
            save(snapshot, dict(nonce=nonce, objects=objects))
            save(record, dict(policy=digest, nonce=nonce, tags=tags, created=time.time(), commit=extra[0],
                              branch=branch, base=base))
            print(f"Prepared {len(tags)} release tags for the next report")
        elif action == "consume" and len(extra) in (2, 4):
            save(record, dict(state, nonce=None))
            if strict != (len(extra) == 4):
                raise ValueError("release snapshot requires the configured report gate")
            print(consume(Path(extra[0]), state, load(snapshot), extra[1], extra[2:]))
            snapshot.unlink()
        else:
            raise ValueError("unknown release snapshot operation")


if __name__ == "__main__":
    try:
        if len(sys.argv) in (4, 5) and sys.argv[1] == "inspect":
            print(references(Path(sys.argv[2]), sys.argv[3], *sys.argv[4:]))
        else:
            main(*sys.argv[1:])
    except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError) as error:
        message = str(error) if type(error) is ValueError else type(error).__name__
        sys.exit("release snapshot: " + message)
