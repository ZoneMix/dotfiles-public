---
name: local-emulation-validation
description: Use when confirmed critical or high findings cannot be exploited live (no reachable host, missing test identity, RoE limits, passive mode) and need end-to-end proof against a local build of the vulnerable source, or when planning, running or reviewing a batch of such local emulations. Covers candidate selection, isolated Docker builds, the internal-repository build guard, secret stand-ins, the proof and evidence format, the not-feasible stop, and recording results without touching live-exploitation fields.
metadata:
  eval: planned
---

# Local emulation validation

Build the vulnerable app from the exact source a finding points at, run it in an isolated container,
and prove the finding's claimed impact end to end against that local copy. It turns a static true
positive into a demonstrated one when live testing isn't possible, and it often corrects the rating,
since a local run can come out stronger or weaker than the finding claimed.

Local proof is not live proof. Never record it as exploited on the real host.

## When to use

- Confirmed true positives, criticals and highs first, that have no live exploitation and are blocked
  from it: no public host, no test identity, internal-only, stage down, passive mode.
- A finding whose severity rests on a chain (auth bypass to write to secret) that source review alone
  can't settle.
- Batch work: work through the queue in groups of about 20 to 25 findings per worker, one build at a time.

## When not to use

- The bug can be tested live under an approved plan. Live evidence beats local evidence.
- The engagement's RoE forbids building or running the client's code locally. Check before starting.
- Decision-free busywork: if the result can't change the verdict, severity or fix guidance, skip it.

## Steps

1. **Select candidates.** Pick true-positive findings that are not exploited live, not duplicates,
   and have no local-emulation record yet, criticals first, then highs. Write the list to a TSV (id,
   severity, title) and split it into batches.
2. **Copy one repo, at the finding's commit.** Use `git archive <commit> | tar -x` into a per-bug work
   directory under a durable work root, `$HOME/e2e-lab/<label>/`. Never use `/tmp` or `$TMPDIR`: a
   reboot wipes them with the evidence, and the lab scripts refuse a `--src` there. Copy only the repo
   you need, never the whole tree.
3. **Run the build guard before any build that has network access.** `python3 -I
   scripts/strip_internal_repos.py <src> --internal-re '<regex for the client's domains>'` removes repository, mirror, registry and
   distribution entries that point at internal hosts (Maven, Gradle, npm, pip). Otherwise the build
   quietly resolves against the client's internal artifact server.
   Enforced by `scripts/lab_build.sh` and `scripts/lab_run.sh --net build`, which refuse unless the
   guard passed on `--src DIR` and nothing in it changed since.
   Both map each `--internal-host NAME` to 127.0.0.1 and refuse a mounted host cache such as `~/.m2`.
4. **Swap secrets and external services for stand-ins:**
   - a local database (H2, Postgres, SQLite);
   - local mocks for external APIs;
   - dummy keys.

   Never use a credential found in the repo against anything but your own container, and never print it.
5. **Build and run isolated.** Build images with `scripts/lab_build.sh <label> --src DIR`, which labels
   them for cleanup and refuses `--network host`. Run them with `scripts/lab_run.sh`:
   - labelled containers, a capped CPU and memory share, a non-root user
   - `--network none` or an internal-only Docker network at run time
   - outbound access only when the build needs a public registry or base image, and only after step 3.
6. **Prove the exact claimed impact.** Use the finding's own PoC where there is one. Use markers
   instead of real data, and never follow redirects out of the lab. Classify the result:
   - reproduced;
   - partial, when only one leg or layer reproduces (say which);
   - built but not reproduced;
   - not feasible.
7. **Stop at about 45 minutes.** If it can't be built or reproduced by then, record "not feasible"
   with the exact reason (see [the patterns reference](references/patterns.md)) and move on. Never fake or stretch a result.
8. **Record the evidence** on the finding:
   - a sanitized transcript: build and run commands, image digest, what was stubbed and why, the
     requests and responses;
   - a short comment that starts "local emulation, not live:";
   - an evidence artifact holding the transcript, plus a comment marking it as local emulation.

   Leave `exploited`, the verdict, the rating and the test plan alone; flag any rating change to the
   operator instead. Tag only a full reproduction of the headline impact as locally exploited; a
   partial gets the transcript and comment, but no tag.
9. **Record a PoC correction when the lab proves the PoC wrong.** A wrong PoC fails its checker and
   misleads whoever files the finding. If the PoC fails as written but a corrected version reproduces
   the impact:
   - save the corrected script and description under the work directory's `evidence/poc-new/`, and
     the old ones under `evidence/poc-old/`;
   - add a comment that names what was wrong, what changed, and which reproduction steps are now
     wrong;
   - hand the record update to the operator.

   Don't write the PoC yourself. Don't edit the reproduction section either, because that voids
   the filed score.
10. **Clean up** after each finding with `scripts/lab_cleanup.sh <label>`, which removes the label's
   containers, networks and images. Remove the work directory once the evidence is stored.
11. **Report each batch:** counts of reproduced, partial and not feasible; each finding stronger or
    weaker than its rating, with one line why; PoC corrections; and repo secrets seen, by file path only.

## Gotchas

- **Internal artifact servers leak traffic.** Builds pull from the client's own artifact server
  because poms and npmrc files declare it, so step 3 runs before every build that has network access.
  Many not-feasible results are private artifacts that exist only there.
- **Lab clients must not follow redirects.** An app's login redirect can point the lab client at the
  real identity provider. With `--network none` it fails safely; with network access it would leave
  the lab.
- **Passive or live mode matters.** While the engagement is passive, send nothing to real hosts or callback
  services. When live, any real-host traffic follows the live RoE, not this skill.
- **Never print secrets.** Repo secrets reach a transcript when an agent reads config files with
  `cat`, `grep` or `sed`, and the Read and Grep tools print file contents
  the same way. Read every file in a copied repo, source code included, with
  `python3 -I scripts/secret_safe_view.py <file|dir> [--grep RE] [--lines A-B]` instead. It masks values as `REDACTED(len, sha8)`. Record the file path and key name only, and
  list them for rotation.
- **Emulate the deployed runtime and the real code.** Most partials that recheck as full were our
  shortfall, not the finding's. The lab ran a default runtime where the repo's Dockerfile ships
  a different one, or a stub stood in for a service whose code is in the tree. Build from the repo's
  own Dockerfile and modules with `scripts/lab_build.sh`, and build sibling services when their source
  is available.
- **Partial is a result.** A reproduced auth gate or DAO layer without the full chain is still worth
  recording; say exactly which layer.
- **Severity drift is common.** Dead-code fallbacks, dev-branch-only routes and already-fixed deployed
  revisions make findings weaker. Unexpected extra sinks and debug consoles make them stronger. Report
  both directions.
