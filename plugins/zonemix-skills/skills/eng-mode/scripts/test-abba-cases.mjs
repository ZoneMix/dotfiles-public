import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

const contract = [["db/write", "passed"], ["db/read", "passed"], ["os/other", "skipped"]];
const report = rows => `printf "%s\\n" '${JSON.stringify(rows)}'`;

function run(t, a, b, expected = contract, args = [], output = "result.json") {
  const dir = mkdtempSync(join(tmpdir(), "case-check."));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  writeFileSync(join(dir, "expected.json"), JSON.stringify(expected));
  const child = spawnSync(process.execPath, [join(import.meta.dirname, "abba-bench.mjs"),
    "--a", a, "--b", b, "--metric", "wall", "--cases", "expected.json", "--json", output, ...args],
    { cwd: dir, encoding: "utf8", timeout: 15000 });
  return { dir, status: child.status, text: child.stdout + child.stderr };
}

test("an exit of 0 cannot hide missing, changed, skipped or repeated tests", t => {
  const [write, read, skip] = contract;
  for (const rows of [[write, skip], [read, read, skip], [write, ["db/delete", "passed"], skip],
    [write, ["db/read", "skipped"], ["os/other", "passed"]], [read, ["db/write", "failed"], skip]]) {
    const r = run(t, report(contract), report(rows), contract, ["--max-regression", "50"]);
    assert.equal(r.status, 1, r.text);
    assert.match(r.text, /first failure of B: in the warm-up, case report/);
    assert.match(r.text, /VERDICT: inconclusive/);
    assert.match(r.text, /GATE: fail/);
    const data = JSON.parse(readFileSync(join(r.dir, "result.json")));
    assert.equal(data.pass, false);
    assert.deepEqual(data.metrics, {});
  }
});

test("a full report cannot hide failure or a child holding stdout open", t => {
  const failed = run(t, `${report(contract)}; exit 7`, report(contract));
  assert.equal(failed.status, 1, failed.text);
  assert.match(failed.text, /in the warm-up, exit 7/);
  const late = run(t, `${report(contract)}; sleep 20 &`, report(contract), contract, ["--timeout", "1"]);
  assert.equal(late.status, 1, late.text);
  assert.match(late.text, /in the warm-up, stopped after 1 s/);
});

test("a measured command cannot reuse a warm-up report", t => {
  const r = run(t, `if test ! -f ran; then touch ran; ${report(contract)}; fi`, report(contract));
  assert.equal(r.status, 1, r.text);
  assert.match(r.text, /first failure of A: case report/);
  assert.match(r.text, /VERDICT: inconclusive/);
});

test("a baseline cannot approve its own missing work", t => {
  const partial = report(contract.slice(1));
  const r = run(t, partial, partial);
  assert.equal(r.status, 1, r.text);
  assert.match(r.text, /first failure of A: in the warm-up, case report/);
});

test("each side can complete the same cases in a different order", t => {
  const r = run(t, report(contract), report([...contract].reverse()));
  assert.match(r.text, /failures: A 0, B 0/);
  const data = JSON.parse(readFileSync(join(r.dir, "result.json")));
  assert.equal(data.cases.passed, 2);
  assert.equal(data.cases.skipped, 1);
  assert.match(data.cases.sha256, /^[a-f0-9]{64}$/);
  for (const samples of Object.values(data.samples)) assert.equal(samples.length, 12);
});

test("a duplicate or empty workload is rejected before dispatch", t => {
  for (const invalid of [[], [contract[2]], [contract[0], contract[0]], [["", "passed"]]]) {
    const r = run(t, "exit 2", "exit 2", invalid);
    assert.equal(r.status, 64, r.text);
    assert.match(r.text, /invalid expected cases/);
  }
});

test("the output cannot replace the independent manifest", t => {
  const r = run(t, "exit 2", "exit 2", contract, [], "./expected.json");
  assert.equal(r.status, 64, r.text);
  assert.match(r.text, /cannot overwrite --cases/);
  assert.deepEqual(JSON.parse(readFileSync(join(r.dir, "expected.json"))), contract);
});
