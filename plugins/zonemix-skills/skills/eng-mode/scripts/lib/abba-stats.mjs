// abba-stats.mjs: the pure half of abba-bench.mjs. It reads what the operating system measured, and
// turns the samples of 2 commands run in ABBA blocks into a verdict and a gate result.
// A block runs A, B, B, A, so a machine that slows down steadily adds the same to both sides.

export const MIN_BLOCKS = 6; // the fewest whose sign-flip test can reach p below 0.05
export const MAX_BLOCKS = 20; // the test tries every one of 2^blocks sign patterns
const ALPHA = 0.05;

export const WORDS = {
  wall: { faster: 'faster', slower: 'slower' },
  memory: { faster: 'lower', slower: 'higher' },
  instructions: { faster: 'lower', slower: 'higher' },
};

export function median(values) {
  const sorted = [...values].sort((x, y) => x - y);
  const mid = sorted.length >> 1;
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

const mean = (values) => values.reduce((sum, v) => sum + v, 0) / values.length;
const describe = (values) => ({ median: median(values), min: Math.min(...values), max: Math.max(...values) });

// The share of sign patterns whose mean is at least as far from 0 as the one measured: how often
// chance alone would give this gap if A and B were the same.
export function signFlipP(diffs) {
  const seen = Math.abs(mean(diffs)) * diffs.length * (1 - 1e-12);
  const patterns = 2 ** diffs.length;
  let extreme = 0;
  for (let bits = 0; bits < patterns; bits += 1) {
    let sum = 0;
    for (let i = 0; i < diffs.length; i += 1) sum += (bits >> i) & 1 ? diffs[i] : -diffs[i];
    if (Math.abs(sum) >= seen) extreme += 1;
  }
  return extreme / patterns;
}

const percent = (logRatio) => (Math.exp(logRatio) - 1) * 100;

// compare(a, b): each side's samples in the order they ran, 2 a block. change is B against A in
// percent, below 0 when B took less, by the median block. mean_change compares the 2 means, which a
// slowdown in a few runs moves and the median does not. noise is the median gap, in percent, between
// the 2 runs of one side in one block, so what the same command differs by from itself. A clear gap
// whose mean went the other way is inconclusive, since most runs and the total disagree.
export function compare(a, b) {
  if (a.length !== b.length || a.length % 2 || a.length < 2 * MIN_BLOCKS) {
    throw new Error(`compare needs 2 runs a side in each of at least ${MIN_BLOCKS} blocks, got ${a.length} and ${b.length}`);
  }
  if (![...a, ...b].every((v) => Number.isFinite(v) && v > 0)) throw new Error('a sample is not a number above 0');
  const la = a.map(Math.log);
  const lb = b.map(Math.log);
  const gaps = [];
  const within = [];
  for (let i = 0; i < la.length; i += 2) {
    gaps.push((lb[i] - la[i] + (lb[i + 1] - la[i + 1])) / 2);
    within.push(Math.abs(la[i] - la[i + 1]), Math.abs(lb[i] - lb[i + 1]));
  }
  const gap = median(gaps);
  const noise = median(within);
  const p = signFlipP(gaps);
  const meanChange = (mean(b) / mean(a) - 1) * 100;
  const clear = Math.abs(gap) > noise;
  const settled = p < ALPHA && Math.sign(meanChange) === Math.sign(gap);
  let verdict = 'no measurable difference';
  if (clear) verdict = !settled ? 'inconclusive' : gap < 0 ? 'faster' : 'slower';
  return { a: describe(a), b: describe(b), change: percent(gap), mean_change: meanChange, noise: percent(noise), p, verdict };
}

// gate(result, limit): why the change can't be shown to stay within limit percent, or '' when it can.
export function gate(result, limit) {
  if (result.verdict === 'inconclusive') return 'the runs do not settle whether it changed; run more --blocks on a quieter machine';
  if (result.change > limit) return `it rose ${result.change.toFixed(1)}%, over the limit of ${limit}%`;
  if (result.mean_change > limit) {
    return `its mean rose ${result.mean_change.toFixed(1)}%, over the limit of ${limit}%, though its median did not, so some runs are far slower`;
  }
  if (result.noise > limit) {
    return `the same command differs from itself by ${result.noise.toFixed(1)}%, more than the limit of ${limit}%, so a regression that size would not show; quiet the machine or raise the limit`;
  }
  return '';
}

const number = (match) => (match ? Number(match[1]) : null);

// What macOS /usr/bin/time -l wrote: bytes, and the instructions of the command's own process.
export const parseMacTime = (text) => ({
  memory: number(/(\d+)\s+maximum resident set size/.exec(text)),
  instructions: number(/(\d+)\s+instructions retired/.exec(text)),
});

// What GNU time -f %M wrote: kilobytes on the last line, after a line on a failed command.
export function parseGnuTime(text) {
  const kb = number(/^(\d+)$/.exec(text.trim().split('\n').at(-1)));
  return { memory: kb === null ? null : kb * 1024 };
}

// What perf stat -x, -e instructions:u wrote. A counter the machine does not have is no number.
export const parsePerf = (text) => ({ instructions: number(/^(\d+),[^,]*,instructions/m.exec(text)) });
