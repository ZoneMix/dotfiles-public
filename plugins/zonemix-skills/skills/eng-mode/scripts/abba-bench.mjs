#!/usr/bin/env node
// abba-bench.mjs: says whether command B is faster or slower than command A, or that it can't tell.
// Usage: abba-bench.mjs --a '<command>' --b '<command>' [--a-dir DIR] [--b-dir DIR] [--blocks N]
//          [--warmup N] [--timeout SECONDS] [--metric wall,memory,instructions]
//          [--max-regression PERCENT] [--json FILE] [--cases FILE]
// --cases pins a trusted JSON array of [unique case ID, "passed" or "skipped"] pairs.
// Each invocation, warm-ups included, prints only its own results in this format on stdout (16 MiB max).
// Order may change. At least 1 case must pass. This checks the report, not its producer.
// To compare 2 commits, point --a-dir and --b-dir at a worktree of each and pass 1 command twice.
// Run it as heavy-slot.sh run -- node abba-bench.mjs ... and check for competing load.
// It runs the 2 in ABBA order, 1 at a time, for --blocks blocks (6 to 20, default 6, so 12 runs a
// side) after --warmup runs of each (default 1), through sh -c, ignoring stdout unless --cases is set. It
// measures wall time, peak memory where /usr/bin/time reports it, and instructions retired where
// macOS time or Linux perf does. --metric picks some, and the first one gives the verdict line.
// On macOS the instructions are the command's own process only, so give a single program, not a
// script that starts others. Linux perf counts its children too.
// B is faster or slower only when the gap is larger than the noise, which is how much 1 command
// differs from itself inside a block, a sign-flip test over the blocks gives p below 0.05, and the
// mean moved the same way. A gap over the noise that fails either is inconclusive. A smaller one is
// no measurable difference, never a win. Any failed or timed-out run makes everything inconclusive.
// --max-regression makes it a gate: every measured metric must be conclusive, rise by at most
// PERCENT in its median and in its mean, since a slowdown in a few runs shows only in the mean, and
// have noise below PERCENT, since a noisier run could not show such a rise.
// Exit: 0 for a verdict, or a passed gate; 1 when inconclusive, or the gate failed; 64 for bad usage.
import { spawn, spawnSync } from 'node:child_process';
import { createHash } from "node:crypto";
import { closeSync, existsSync, mkdtempSync, openSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { constants, cpus, loadavg, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { compare, gate, MAX_BLOCKS, MIN_BLOCKS, parseGnuTime, parseMacTime, parsePerf, WORDS } from './lib/abba-stats.mjs';

const TIME = '/usr/bin/time';
const MAX_REPORT = 16 * 1024 * 1024;
let running = null;

function usage(message) {
  process.stderr.write(`abba-bench: ${message}\n`);
  process.exit(64);
}

function whole(name, text, low, high) {
  const n = Number(text);
  if (!Number.isInteger(n) || n < low || n > high) usage(`--${name} must be a whole number from ${low} to ${high}, not '${text}'`);
  return n;
}

function caseSummary(bytes) {
  const rows = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  if (!Array.isArray(rows)) throw new Error("expected an array");
  const ids = new Set();
  let passed = 0;
  for (const row of rows) {
    if (!Array.isArray(row) || row.length !== 2) throw new Error("expected [id, outcome] pairs");
    const [id, outcome] = row;
    if (typeof id !== "string" || !id || id !== id.trim() || /\p{Cc}/u.test(id)) throw new Error("invalid case ID");
    if (ids.has(id)) throw new Error("duplicate case ID");
    ids.add(id);
    if (outcome === "passed") passed++;
    else if (outcome !== "skipped") throw new Error("expected passed or skipped");
  }
  if (!passed) throw new Error("no passing cases");
  rows.sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
  const sha256 = createHash("sha256").update(JSON.stringify(rows)).digest("hex");
  return { passed, skipped: rows.length - passed, sha256 };
}

function captureCases(stream, expected) {
  const chunks = [];
  let size = 0;
  stream.on("data", chunk => {
    size += chunk.length;
    if (size <= MAX_REPORT) chunks.push(chunk);
  });
  return () => {
    if (size > MAX_REPORT) return "case report exceeds 16 MiB";
    try {
      if (caseSummary(Buffer.concat(chunks)).sha256 !== expected.sha256) {
        return "case report differs from expected IDs or outcomes";
      }
    } catch (error) {
      return error instanceof SyntaxError ? "case report is missing or invalid JSON" : `case report: ${error.message}`;
    }
  };
}

function readOptions() {
  let values;
  const text = { type: 'string' };
  try {
    ({ values } = parseArgs({ options: { a: text, b: text, 'a-dir': text, 'b-dir': text, blocks: text, warmup: text, timeout: text, metric: text, 'max-regression': text, json: text, cases: text } }));
  } catch (error) {
    usage(error.message);
  }
  if (!values.a || !values.b) usage("pass both commands, as --a '<command>' --b '<command>'");
  const metrics = (values.metric ?? 'wall,memory,instructions').split(',');
  const unknown = metrics.find((m) => !Object.hasOwn(WORDS, m));
  if (unknown !== undefined) usage(`--metric knows wall, memory and instructions, not '${unknown}'`);
  const limit = values['max-regression'] === undefined ? null : Number(values['max-regression']);
  if (limit !== null && !(limit > 0 && Number.isFinite(limit))) usage('--max-regression must be a percentage above 0, such as 5');
  const sides = { A: { command: values.a, dir: resolve(values['a-dir'] ?? '.') }, B: { command: values.b, dir: resolve(values['b-dir'] ?? '.') } };
  for (const { dir } of Object.values(sides)) if (!existsSync(dir) || !statSync(dir).isDirectory()) usage(`${dir} is not a folder`);
  let cases;
  if (values.cases !== undefined) {
    try {
      const source = statSync(values.cases);
      if (!source.isFile() || source.size > MAX_REPORT) throw new Error();
      if (values.json && existsSync(values.json)) {
        const target = statSync(values.json);
        if (target.dev === source.dev && target.ino === source.ino) usage("--json cannot overwrite --cases");
      }
      cases = caseSummary(readFileSync(values.cases));
    } catch {
      usage("invalid expected cases: supply a JSON file of unique [id, passed or skipped] pairs with at least 1 pass");
    }
  }
  return {
    sides, metrics, limit, picked: values.metric !== undefined, json: values.json, cases,
    blocks: whole('blocks', values.blocks ?? '6', MIN_BLOCKS, MAX_BLOCKS),
    warmup: whole('warmup', values.warmup ?? '1', 0, 20),
    timeout: whole('timeout', values.timeout ?? '600', 1, 86400),
  };
}

// The programs that measure a command, as { wrap(command) -> argv, read() -> samples }, for this OS.
function meter(scratch) {
  const timeFile = join(scratch, 'time');
  const perfFile = join(scratch, 'perf');
  const read = (file, parse) => (existsSync(file) ? parse(readFileSync(file, 'utf8')) : {});
  const clear = () => [timeFile, perfFile].forEach((file) => rmSync(file, { force: true }));
  if (process.platform === 'darwin') {
    return { clear, wrap: (command) => [TIME, '-l', '-o', timeFile, 'sh', '-c', command], read: () => read(timeFile, parseMacTime) };
  }
  const time = existsSync(TIME) ? [TIME, '-f', '%M', '-o', timeFile] : [];
  const perf = ['perf', 'stat', '-x,', '-e', 'instructions:u', '-o', perfFile];
  const counts = spawnSync(perf[0], [...perf.slice(1), 'true']).status === 0 && read(perfFile, parsePerf).instructions > 0;
  return {
    clear,
    wrap: (command) => [...time, ...(counts ? perf : []), 'sh', '-c', command],
    read: () => ({ ...read(timeFile, parseGnuTime), ...read(perfFile, parsePerf) }),
  };
}

function stopRunning(signal) {
  if (running === null) return;
  try {
    process.kill(-running, signal);
  } catch {
    running = null;
  }
}

// Runs 1 command to its end and resolves to its samples, or to why it failed.
function runOnce(side, how, options, scratch) {
  const errors = join(scratch, 'stderr');
  const fd = openSync(errors, 'w');
  how.clear();
  const [program, ...args] = how.wrap(side.command);
  return new Promise((done) => {
    let late = false;
    const from = process.hrtime.bigint();
    const child = spawn(program, args, { cwd: side.dir, stdio: ["ignore", options.cases ? "pipe" : "ignore", fd], detached: true });
    const check = child.stdout && captureCases(child.stdout, options.cases);
    running = child.pid ?? null;
    const timer = setTimeout(() => {
      late = true;
      stopRunning('SIGKILL');
      child.stdout?.destroy();
    }, options.timeout * 1000);
    const finish = (failure) => {
      const wall = Number(process.hrtime.bigint() - from) / 1e6;
      clearTimeout(timer);
      closeSync(fd);
      running = null;
      if (failure) return done({ failure: `${failure}: ${readFileSync(errors, 'utf8').trim().slice(-300) || 'no error output'}` });
      const mismatch = check?.();
      if (mismatch) return done({ failure: mismatch });
      done({ wall, ...how.read() });
    };
    let problem;
    child.once("error", error => { problem = error.message; });
    child.stdout?.once("error", () => { problem = "case report read failed"; });
    child.once("close", (code, signal) => {
      if (problem) finish(problem);
      else if (late) finish(`stopped after ${options.timeout} s`);
      else finish(code === 0 ? '' : `exit ${code ?? signal}`);
    });
  });
}

async function measure(options, how, scratch) {
  const runs = { A: [], B: [] };
  const failures = { A: [], B: [] };
  for (let i = 0; i < options.warmup; i += 1) {
    for (const name of ['A', 'B']) {
      const { failure } = await runOnce(options.sides[name], how, options, scratch);
      if (failure) return { runs, failures: { ...failures, [name]: [`in the warm-up, ${failure}`] } };
    }
  }
  for (let block = 0; block < options.blocks; block += 1) {
    for (const name of ['A', 'B', 'B', 'A']) {
      const sample = await runOnce(options.sides[name], how, options, scratch);
      if (sample.failure) failures[name].push(sample.failure);
      else runs[name].push(sample);
    }
  }
  return { runs, failures };
}

const units = {
  wall: (v) => `${v.toFixed(1)} ms`,
  memory: (v) => `${(v / 1048576).toFixed(1)} MiB`,
  instructions: (v) => `${(v / 1e6).toFixed(1)} M`,
};

function line(metric, r) {
  const show = units[metric];
  const side = (s) => `${show(s.median)} (${show(s.min)} to ${show(s.max)})`;
  const signed = (v) => `${v > 0 ? '+' : ''}${v.toFixed(1)}%`;
  return `${metric}: A ${side(r.a)}, B ${side(r.b)}, B ${signed(r.change)} by median and ${signed(r.mean_change)} by mean, with noise ${r.noise.toFixed(1)}% and p ${r.p.toFixed(3)}: ${WORDS[metric][r.verdict] ?? r.verdict}`;
}

// Each metric's comparison, null for one this machine does not report on every run.
function results({ metrics, picked }, runs) {
  const out = {};
  for (const metric of metrics) {
    const [a, b] = [runs.A, runs.B].map((side) => side.map((sample) => sample[metric]));
    const reported = [...a, ...b].every((v) => typeof v === 'number' && v > 0);
    if (!reported && picked) usage(`this machine does not report ${metric} for these commands, so leave it out of --metric`);
    out[metric] = reported ? compare(a, b) : null;
  }
  return out;
}

function verdict(options, { runs, failures }, say) {
  const failed = failures.A.length + failures.B.length;
  say(`failures: A ${failures.A.length}, B ${failures.B.length}`);
  for (const name of ['A', 'B']) if (failures[name].length) say(`  first failure of ${name}: ${failures[name][0]}`);
  if (failed) return { verdict: 'inconclusive', why: 'a run failed, so no number counts', metrics: {} };
  const metrics = results(options, runs);
  for (const [metric, r] of Object.entries(metrics)) say(r ? line(metric, r) : `${metric}: not reported on this machine`);
  const first = options.metrics[0];
  const head = metrics[first];
  if (!head) return { verdict: 'inconclusive', why: `${first} was not reported`, metrics };
  const why = options.limit === null ? [] : Object.entries(metrics).filter(([, r]) => r)
    .map(([metric, r]) => [metric, gate(r, options.limit)]).filter(([, reason]) => reason).map(([metric, reason]) => `${metric}: ${reason}`);
  return { verdict: WORDS[first][head.verdict] ?? head.verdict, why: why.join('. '), metrics };
}

async function main() {
  const options = readOptions();
  const scratch = mkdtempSync(join(tmpdir(), 'abba-bench.'));
  process.on('exit', () => {
    stopRunning('SIGKILL');
    rmSync(scratch, { recursive: true, force: true });
  });
  for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.on(signal, () => process.exit(128 + constants.signals[signal]));
  const say = (text) => process.stdout.write(`${text}\n`);
  const load = loadavg()[0];
  say(`A: ${options.sides.A.command}\nB: ${options.sides.B.command}`);
  const measured = await measure(options, meter(scratch), scratch);
  const machine = { cores: cpus().length, load_before: load, load_after: loadavg()[0] };
  if (measured.runs.A.length || measured.runs.B.length) {
    say(`${options.blocks} ABBA blocks, ${2 * options.blocks} runs a side, on ${machine.cores} cores with load ${load.toFixed(1)} before and ${machine.load_after.toFixed(1)} after`);
  } else say("No successful measured runs");
  if (options.cases) say(`expected cases: ${options.cases.passed} passed, ${options.cases.skipped} skipped, sha256 ${options.cases.sha256}`);
  const result = verdict(options, measured, say);
  const conclusive = result.verdict !== 'inconclusive';
  const pass = conclusive && !(options.limit !== null && result.why);
  say(`VERDICT: ${result.verdict}${conclusive ? ` (B against A, by ${options.metrics[0]})` : ''}${!conclusive && result.why ? `, ${result.why}` : ''}`);
  if (options.limit !== null) say(pass ? `GATE: pass, no metric rose more than ${options.limit}%` : `GATE: fail, ${result.why || 'the verdict is inconclusive'}`);
  if (options.json) {
    writeFileSync(options.json, `${JSON.stringify({ sides: options.sides, cases: options.cases, blocks: options.blocks, machine, max_regression: options.limit, pass, ...result, failures: measured.failures, samples: measured.runs }, null, 2)}\n`);
  }
  process.exitCode = pass ? 0 : 1;
}

await main();
