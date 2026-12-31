#!/usr/bin/env node
// test-abba-bench.mjs: contract test for abba-bench.mjs. Verdicts and gates are proved on fixed
// samples, since a busy machine can't promise a timing. The command line is proved on commands whose
// gap no machine hides, and on ones that fail, hang or write down the order they ran in.
// Usage: node test-abba-bench.mjs. Exits 1 unless every case passes.
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test, { after } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compare, gate, median, parseGnuTime, parseMacTime, parsePerf, signFlipP } from './lib/abba-stats.mjs';

const BENCH = fileURLToPath(new URL('./abba-bench.mjs', import.meta.url));
const T = mkdtempSync(join(tmpdir(), 'abba-test.'));
after(() => rmSync(T, { recursive: true, force: true }));

// 6 blocks of 2 runs around level, whose 2 runs differ from each other by spread percent.
const steady = (level, spread) => Array.from({ length: 12 }, (_, i) => level * (1 + (i % 2 ? spread : 0) / 100 + (i % 3) / 10000));
const bench = (...args) => {
  const run = spawnSync(process.execPath, [BENCH, ...args], { encoding: 'utf8', env: { ...process.env, TMPDIR: T } });
  return { code: run.status, text: run.stdout + run.stderr };
};

test('a gap well over the noise is faster one way and slower the other', () => {
  const [slow, fast] = [steady(100, 1), steady(80, 1)];
  assert.equal(compare(slow, fast).verdict, 'faster');
  assert.equal(compare(fast, slow).verdict, 'slower');
  assert.ok(Math.abs(compare(slow, fast).change + 20) < 0.1);
});

test('a steady gap inside the noise is no measurable difference, however sure the test is', () => {
  const result = compare(steady(100, 10), steady(97, 10));
  assert.ok(result.p < 0.05);
  assert.equal(result.verdict, 'no measurable difference');
});

test('the same samples twice are no measurable difference', () => {
  const same = compare(steady(100, 1), steady(100, 1));
  assert.equal(same.verdict, 'no measurable difference');
  assert.equal(same.p, 1);
});

test('a gap over the noise that blocks disagree on is inconclusive', () => {
  const b = [130, 130, 130, 130, 130, 130, 130, 130, 60, 60, 60, 60];
  assert.equal(compare(steady(100, 1), b).verdict, 'inconclusive');
});

test('1 wild run does not make a win', () => {
  const b = steady(100, 1);
  b[4] = 20;
  assert.notEqual(compare(steady(100, 1), b).verdict, 'faster');
});

test('a machine that slows down steadily favours neither side', () => {
  const a = [];
  const b = [];
  for (let run = 0; run < 24; run += 1) ([0, 3].includes(run % 4) ? a : b).push(100 + run * 5);
  assert.equal(compare(a, b).verdict, 'no measurable difference');
});

test('the sign-flip p matches the count done by hand', () => {
  assert.equal(signFlipP([1, 1, 1, 1, 1, 1]), 2 / 64);
  assert.equal(signFlipP([1, -1]), 1);
  assert.equal(median([3, 1, 2, 10]), 2.5);
});

test('too few blocks, uneven sides and samples that are no number are refused', () => {
  assert.throws(() => compare([1, 1], [1, 1]), /at least 6 blocks/);
  assert.throws(() => compare(steady(1, 1), steady(1, 1).slice(2)), /at least 6 blocks/);
  assert.throws(() => compare(steady(1, 1), [...steady(1, 1).slice(1), 0]), /not a number above 0/);
});

test('the gate passes a small change and a win, and fails a rise, noise and an open question', () => {
  assert.equal(gate(compare(steady(100, 1), steady(102, 1)), 5), '');
  assert.equal(gate(compare(steady(100, 1), steady(70, 1)), 5), '');
  assert.match(gate(compare(steady(100, 1), steady(110, 1)), 5), /it rose 10\.0%, over the limit of 5%/);
  assert.match(gate(compare(steady(100, 12), steady(100, 12)), 5), /would not show/);
  assert.match(gate(compare(steady(100, 1), [60, 60, 60, 60, 60, 60, 60, 60, 130, 130, 130, 130]), 5), /do not settle/);
});

test('a slowdown in a few runs passes the median and fails the gate by the mean', () => {
  const b = steady(100, 1);
  for (const run of [2, 5]) b[run] = 400;
  const result = compare(steady(100, 1), b);
  assert.ok(result.change < 5 && result.noise < 5);
  assert.ok(result.mean_change > 45);
  assert.match(gate(result, 5), /its mean rose \d\d\.\d%, over the limit of 5%, though its median did not/);
});

test('most runs faster and the total slower is inconclusive, not a win', () => {
  const b = steady(80, 1);
  b[11] = 900;
  const result = compare(steady(100, 1), b);
  assert.ok(result.change < -15 && result.mean_change > 0);
  assert.equal(result.verdict, 'inconclusive');
});

test('what each system prints is read, and a missing counter is no number', () => {
  const mac = '        0.04 real\n            49774592  maximum resident set size\n           325254020  instructions retired\n';
  assert.deepEqual(parseMacTime(mac), { memory: 49774592, instructions: 325254020 });
  assert.deepEqual(parseMacTime('0.04 real\n'), { memory: null, instructions: null });
  assert.deepEqual(parseGnuTime('Command exited with non-zero status 1\n2048\n'), { memory: 2097152 });
  assert.deepEqual(parsePerf('# started on x\n\n123456,,instructions:u,1000,100.00,,\n'), { instructions: 123456 });
  assert.deepEqual(parsePerf('<not supported>,,instructions:u,0,100.00,,\n'), { instructions: null });
});

test('the runs go warm-up, then A B B A in each block', () => {
  const log = join(T, 'order');
  bench('--a', `printf A >> ${log}`, '--b', `printf B >> ${log}`, '--metric', 'wall');
  assert.equal(readFileSync(log, 'utf8'), `AB${'ABBA'.repeat(6)}`);
});

test('a gap no machine hides is reported with its numbers, and written as JSON', () => {
  const json = join(T, 'out.json');
  const { code, text } = bench('--a', 'sleep 0.4', '--b', 'true', '--metric', 'wall', '--json', json);
  assert.equal(code, 0, text);
  assert.match(text, /VERDICT: faster \(B against A, by wall\)/);
  assert.match(text, /wall: A \d+\.\d ms \(\d+\.\d ms to \d+\.\d ms\), B /);
  assert.match(text, /failures: A 0, B 0/);
  const data = JSON.parse(readFileSync(json, 'utf8'));
  assert.equal(data.verdict, 'faster');
  assert.equal(data.samples.A.length, 12);
});

test('the gate fails that gap the other way round, and names it', () => {
  const { code, text } = bench('--a', 'true', '--b', 'sleep 0.4', '--metric', 'wall', '--max-regression', '50');
  assert.equal(code, 1);
  assert.match(text, /VERDICT: slower/);
  assert.match(text, /GATE: fail, wall: /);
});

test('memory is measured where this system reports it', { skip: !existsSync('/usr/bin/time') }, () => {
  const hold = `node -e "Buffer.alloc(200 * 1048576, 1)"`;
  const { code, text } = bench('--a', 'node -e 0', '--b', hold, '--metric', 'memory');
  assert.equal(code, 0, text);
  assert.match(text, /VERDICT: higher \(B against A, by memory\)/);
});

test('instructions are measured on macOS', { skip: process.platform !== 'darwin' }, () => {
  const loop = 'node -e "for (let i = 0; i < 3e8; i += 1);"';
  const { code, text } = bench('--a', loop, '--b', 'node -e 0', '--metric', 'instructions');
  assert.equal(code, 0, text);
  assert.match(text, /VERDICT: lower \(B against A, by instructions\)/);
});

test('1 failed run is counted and makes a clear gap inconclusive', () => {
  const count = join(T, 'count');
  writeFileSync(count, '');
  const flaky = `printf x >> ${count}; [ $(wc -c < ${count}) -ne 5 ] || { echo planted >&2; exit 3; }`;
  const { code, text } = bench('--a', 'sleep 0.2', '--b', flaky, '--metric', 'wall');
  assert.equal(code, 1);
  assert.match(text, /failures: A 0, B 1/);
  assert.match(text, /first failure of B: exit 3: planted/);
  assert.match(text, /VERDICT: inconclusive, a run failed/);
});

test('a command that fails in the warm-up stops the bench', () => {
  const { code, text } = bench('--a', 'no-such-command-here', '--b', 'true');
  assert.equal(code, 1);
  assert.match(text, /in the warm-up, exit 127/);
});

test('a run past the timeout is stopped with its children and counts as a failure', () => {
  const pid = join(T, 'pid');
  const { code, text } = bench('--a', `sleep 60 & echo $! > ${pid}; wait`, '--b', 'true', '--timeout', '1');
  assert.equal(code, 1);
  assert.match(text, /stopped after 1 s/);
  assert.throws(() => process.kill(Number(readFileSync(pid, 'utf8')), 0), { code: 'ESRCH' });
});

test('TERM stops the running command and leaves no scratch folder', async () => {
  const pid = join(T, 'term-pid');
  const child = spawn(process.execPath, [BENCH, '--a', `echo $$ > ${pid}; exec sleep 60`, '--b', 'true'], { env: { ...process.env, TMPDIR: T }, stdio: 'ignore' });
  while (!existsSync(pid) || !readFileSync(pid, 'utf8').trim()) await new Promise((next) => setTimeout(next, 50));
  child.kill('SIGTERM');
  assert.equal(await new Promise((done) => child.once('exit', done)), 143);
  await new Promise((next) => setTimeout(next, 200));
  assert.throws(() => process.kill(Number(readFileSync(pid, 'utf8')), 0), { code: 'ESRCH' });
  assert.deepEqual(readdirSync(T).filter((name) => name.startsWith('abba-bench.')), []);
});

test('bad options are refused before anything runs', () => {
  const both = ['--a', 'true', '--b', 'true'];
  const cases = [[['--a', 'true'], /pass both commands/], [[...both, '--blocks', '5'], /--blocks must be a whole number from 6/],
    [[...both, '--metric', 'cycles'], /not 'cycles'/], [[...both, '--max-regression', '0'], /percentage above 0/],
    [[...both, '--b-dir', join(T, 'none')], /is not a folder/], [[...both, '--fast'], /--fast/]];
  for (const [args, why] of cases) {
    const { code, text } = bench(...args);
    assert.equal(code, 64);
    assert.match(text, why);
  }
});
