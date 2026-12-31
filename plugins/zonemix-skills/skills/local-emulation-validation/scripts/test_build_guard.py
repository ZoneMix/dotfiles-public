"""The build guard must run, and pass, before lab_run.sh or lab_build.sh starts a build with network access.

Regressions it catches: a build that starts after a skipped or failed guard and resolves against a private
artifact server (SKILL.md step 3), an internal host left in a lockfile, a Gradle wrapper or a requirements `-i`
line, a `docker build` that never meets the guard, and a lab copy kept under the temp folder. Every docker here is
a fake on a temp PATH, and the hosts below are invented.
Run: python3 -I test_build_guard.py
"""
import os
import re
import subprocess
import sys
import shutil
import tempfile
import time

HERE = os.path.dirname(os.path.realpath(__file__))
SKILL_MD = os.path.join(os.path.dirname(HERE), "SKILL.md")
GUARD = os.path.join(HERE, "strip_internal_repos.py")
LAB_RUN = os.path.join(HERE, "lab_run.sh")
LAB_BUILD = os.path.join(HERE, "lab_build.sh")
LAB_CLEANUP = os.path.join(HERE, "lab_cleanup.sh")
INTERNAL_RE = r"artifacts\.corp\.example"
POM = ("<project>\n  <repositories>\n    <repository>\n      <id>corp</id>\n"
       "      <url>https://artifacts.corp.example/maven</url>\n    </repository>\n  </repositories>\n</project>\n")
LOCK = ('{\n  "packages": {\n    "node_modules/left-pad": {\n'
        '      "resolved": "https://artifacts.corp.example/npm/left-pad-1.3.0.tgz?token=SYNTHETIC0000"\n'
        "    }\n  }\n}\n")
WRAPPER = "distributionUrl=https\\://artifacts.corp.example/gradle/gradle-8.5-bin.zip\n"
FAILURES = []
BASE = os.path.realpath(tempfile.mkdtemp(prefix="guard-test-"))
TEMP = os.path.join(BASE, "temp")
HOME = os.path.join(BASE, "home")
FAKE_IMAGE = "sha256fakeimage0001"


def check(name: str, ok: bool, detail: str = "") -> None:
    print(f"{'ok  ' if ok else 'FAIL'} {name}")
    if not ok:
        FAILURES.append(name)
        if detail:
            print("     " + detail.replace("\n", "\n     "))


def tree(files: dict, under: str = BASE) -> str:
    os.makedirs(under, exist_ok=True)
    root = tempfile.mkdtemp(dir=under)
    for rel, text in files.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
    return root


def guard(src: str) -> subprocess.CompletedProcess:
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    return subprocess.run([sys.executable, "-I", GUARD, src, "--internal-re", INTERNAL_RE],
                          capture_output=True, text=True, env=env)


def guarded(files: dict) -> str:
    src = tree(files)
    guard(src)
    return src


def run_with_fake_docker(script: str, *args: str) -> tuple:
    """Runs SCRIPT by its own path, as SKILL.md tells an agent to, with a fake docker on PATH, the temp folder at
    TEMP and the home at HOME; returns (process, the docker calls, 1 per line). The fake lists 1 labelled image for
    `docker images`."""
    bindir = tempfile.mkdtemp(dir=BASE)
    called = os.path.join(bindir, "called")
    fake = os.path.join(bindir, "docker")
    with open(fake, "w", encoding="utf-8") as f:
        f.write(f'#!/bin/sh\necho "$@" >> "{called}"\n[ "$1" = images ] && echo {FAKE_IMAGE}\nexit 0\n')
    os.chmod(fake, 0o755)
    os.makedirs(TEMP, exist_ok=True)
    env = dict(os.environ, PATH=bindir + os.pathsep + os.environ["PATH"], TMPDIR=TEMP, HOME=HOME)
    proc = subprocess.run([script, *args], capture_output=True, text=True, env=env)
    calls = open(called, encoding="utf-8").read().splitlines() if os.path.exists(called) else []
    return proc, calls


def lab_run(*args: str) -> tuple:
    """Runs lab_run.sh with a fake docker on PATH; returns (process, whether docker was started)."""
    proc, calls = run_with_fake_docker(LAB_RUN, *args)
    return proc, bool(calls)


def test_guard_rescans_the_whole_tree() -> None:
    src = tree({"pom.xml": POM, "web/package-lock.json": LOCK,
                "gradle/wrapper/gradle-wrapper.properties": WRAPPER})
    proc = guard(src)
    out = proc.stdout + proc.stderr
    check("guard exits nonzero when an internal host survives the rewrite", proc.returncode != 0, out)
    check("guard names each file and line that still matches",
          "web/package-lock.json:4" in out and "gradle/wrapper/gradle-wrapper.properties:1" in out, out)
    check("guard never prints the matching line", "SYNTHETIC0000" not in out, out)
    check("guard cites the skill step it enforces", "SKILL.md step 3" in out, out)
    check("a failed guard writes no marker", not os.path.exists(os.path.join(src, ".lab-guard-ok")))


def test_the_cited_step_still_holds_the_rule() -> None:
    proc = guard(tree({"web/package-lock.json": LOCK}))
    quoted = re.search(r"SKILL\.md step 3: '([^']+)'", proc.stderr)
    with open(SKILL_MD, encoding="utf-8") as f:
        step = re.search(r"^3\. (.*?)^4\. ", f.read(), re.S | re.M)
    text = " ".join(step.group(1).split()) if step else ""
    check("SKILL.md step 3 still holds the sentence the guard quotes", bool(quoted) and quoted.group(1) in text,
          proc.stderr)


def test_guard_passes_a_tree_it_cleaned() -> None:
    src = tree({"pom.xml": POM, "src/App.java": "class App {}\n"})
    proc = guard(src)
    check("guard exits 0 once every internal entry is gone", proc.returncode == 0, proc.stdout + proc.stderr)
    check("a clean guard writes the marker", os.path.exists(os.path.join(src, ".lab-guard-ok")))


def test_lab_run_refuses_a_build_without_the_guard() -> None:
    proc, started = lab_run("t1", "build", "--net", "build", "--", "maven:3")
    check("--net build without --src never starts docker", proc.returncode != 0 and not started, proc.stderr)
    check("the refusal cites the skill step", "SKILL.md step 3" in proc.stderr, proc.stderr)
    src = tree({"pom.xml": POM})
    proc, started = lab_run("t1", "build", "--net", "build", "--src", src, "--", "maven:3")
    check("--net build on an unguarded tree never starts docker", proc.returncode != 0 and not started, proc.stderr)
    check("the refusal gives the guard command for this tree",
          f"strip_internal_repos.py {src} --internal-re" in proc.stderr, proc.stderr)


def test_lab_run_builds_a_guarded_tree() -> None:
    src = guarded({"pom.xml": POM})
    proc, started = lab_run("t1", "build", "--net", "build", "--src", src, "--", "maven:3")
    check("--net build on a guarded tree starts docker", proc.returncode == 0 and started, proc.stderr)
    later = time.time() + 10
    os.utime(os.path.join(src, "pom.xml"), (later, later))
    proc, started = lab_run("t1", "build", "--net", "build", "--src", src, "--", "maven:3")
    check("a file changed after the guard blocks the build", proc.returncode != 0 and not started, proc.stderr)
    check("the refusal names the changed file", "pom.xml" in proc.stderr, proc.stderr)


def test_lab_run_offline_needs_no_guard() -> None:
    proc, started = lab_run("t1", "app", "--", "app:latest")
    check("--net none still runs without a guard", proc.returncode == 0 and started, proc.stderr)


def test_a_source_under_the_temp_folder_is_refused() -> None:
    src = tree({"pom.xml": POM}, under=TEMP)
    guard(src)
    for script, args in ((LAB_RUN, ("t1", "build", "--net", "build", "--src", src, "--", "maven:3")),
                         (LAB_BUILD, ("t1", "--src", src))):
        proc, calls = run_with_fake_docker(script, *args)
        name = os.path.basename(script)
        check(f"{name} refuses a guarded --src under the temp folder", proc.returncode == 65 and not calls,
              proc.stderr)
        check(f"{name} names the durable work root", "durable work root" in proc.stderr, proc.stderr)


def test_lab_build_refuses_an_unguarded_tree() -> None:
    proc, calls = run_with_fake_docker(LAB_BUILD, "t1", "--src", tree({"pom.xml": POM}), "--", "-t", "lab/app")
    check("lab_build.sh on an unguarded tree starts no docker", proc.returncode == 65 and not calls, proc.stderr)
    check("its refusal cites the skill step", "SKILL.md step 3" in proc.stderr, proc.stderr)


def test_lab_build_labels_a_guarded_build_and_maps_internal_hosts() -> None:
    src = guarded({"pom.xml": POM})
    proc, calls = run_with_fake_docker(LAB_BUILD, "t1", "--src", src, "--internal-host", "artifacts.corp.example",
                                       "--", "-t", "lab/app")
    want = f"build --label e2e-lab=t1 --add-host artifacts.corp.example:127.0.0.1 -t lab/app {src}"
    check("lab_build.sh builds the guarded tree with the label and the host map", calls == [want],
          proc.stderr + "\n".join(calls))
    proc, calls = run_with_fake_docker(LAB_RUN, "t1", "app", "--internal-host", "artifacts.corp.example", "--",
                                       "app:latest")
    check("lab_run.sh maps an internal host to 127.0.0.1",
          len(calls) == 1 and "--add-host artifacts.corp.example:127.0.0.1 app:latest" in calls[0],
          proc.stderr + "\n".join(calls))


def test_host_network_and_host_caches_are_refused() -> None:
    src = guarded({"pom.xml": POM})
    for flags in (("--network", "host"), ("--network=host",)):
        proc, calls = run_with_fake_docker(LAB_BUILD, "t1", "--src", src, "--", *flags)
        check(f"lab_build.sh refuses {' '.join(flags)}", proc.returncode == 65 and not calls, proc.stderr)
    cache = os.path.join(HOME, ".m2")
    proc, calls = run_with_fake_docker(LAB_RUN, "t1", "app", "--", "-v", f"{cache}:/root/.m2", "maven:3")
    check("lab_run.sh refuses a mounted host ~/.m2", proc.returncode == 65 and not calls, proc.stderr)
    proc, calls = run_with_fake_docker(LAB_BUILD, "t1", "--src", src, "--", "--cache-from", "type=local,src=~/.npm")
    check("lab_build.sh refuses a host ~/.npm cache source",
          proc.returncode == 65 and not calls and "mounts the host's .npm cache" in proc.stderr, proc.stderr)


def test_a_dockerfile_or_context_outside_the_source_is_refused() -> None:
    src = guarded({"pom.xml": POM, "Dockerfile.lab": "FROM maven:3\n"})
    outside = tree({"Dockerfile": "FROM maven:3\n"})
    for flags in (("-f", f"{outside}/Dockerfile"), (f"--file={outside}/Dockerfile",),
                  ("--build-context", f"deps={outside}")):
        proc, calls = run_with_fake_docker(LAB_BUILD, "t1", "--src", src, "--", *flags)
        check(f"lab_build.sh refuses {flags[0].split('=')[0]} outside --src and names the path",
              proc.returncode == 65 and not calls and outside in proc.stderr, proc.stderr)
    for label, flags in (("-qf PATH", ("-qf", f"{outside}/Dockerfile")), ("-qfPATH", (f"-qf{outside}/Dockerfile",))):
        proc, calls = run_with_fake_docker(LAB_BUILD, "t1", "--src", src, "--", *flags)
        check(f"lab_build.sh refuses {label} outside --src and names the path",
              proc.returncode == 65 and not calls and outside in proc.stderr, proc.stderr)
    proc, calls = run_with_fake_docker(LAB_BUILD, "t1", "--src", src, "--", "-f", f"{src}/Dockerfile.lab")
    check("lab_build.sh builds with a Dockerfile under --src", proc.returncode == 0 and len(calls) == 1,
          proc.stderr)


def test_cleanup_removes_the_labels_images() -> None:
    proc, calls = run_with_fake_docker(LAB_CLEANUP, "t1")
    check("lab_cleanup.sh removes the images labelled e2e-lab=t1",
          "images -q --filter label=e2e-lab=t1" in calls and f"rmi -f {FAKE_IMAGE}" in calls,
          proc.stderr + "\n".join(calls))


if __name__ == "__main__":
    test_guard_rescans_the_whole_tree()
    test_the_cited_step_still_holds_the_rule()
    test_guard_passes_a_tree_it_cleaned()
    test_lab_run_refuses_a_build_without_the_guard()
    test_lab_run_builds_a_guarded_tree()
    test_lab_run_offline_needs_no_guard()
    test_a_source_under_the_temp_folder_is_refused()
    test_lab_build_refuses_an_unguarded_tree()
    test_lab_build_labels_a_guarded_build_and_maps_internal_hosts()
    test_host_network_and_host_caches_are_refused()
    test_a_dockerfile_or_context_outside_the_source_is_refused()
    test_cleanup_removes_the_labels_images()
    shutil.rmtree(BASE)
    sys.exit(1 if FAILURES else 0)
