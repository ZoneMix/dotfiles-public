# Speed

For slowness, memory, cost per run, a slow gate, or any claim that something got faster.

1. Write the sentence you hope to ship, with its number, dataset and percentile. Say what would
   make you drop the change.
2. Measure the path a user waits on, with real data sizes. Then profile it, and name what limits
   it: a core, the disk, the network, a lock, a query. A guess from reading code is not a limit.
3. Try these in order and stop when the goal is met: don't do the work, do it once, do it less
   often, do it later, do it while nobody waits, do it in parallel, do it cheaper.
4. Compare the 2 versions with [scripts/abba-bench.mjs](../scripts/abba-bench.mjs), which
   interleaves them so warm-up and drift favor neither, counts failures, and calls a gap inside
   the noise no difference.
   For tests, add `--cases expected.json` with independent pairs such as
   `[["unit/read","passed"],["unit/optional","skipped"]]`. Have each invocation print the
   observed pairs on stdout. Qualify IDs by suite and build mode. A changed skip or missing
   case invalidates the comparison. The script cannot detect a replayed report.
5. Check the number before you trust it:
   - Did every run do the work, return the right output and use the result?
   - Were both sides built and configured the way production runs them?
   - Is the gain possible? Removing a part that takes 10% of the time saves at most 10%.
   - Does it matter end to end, or only in the part you timed?
6. Keep the gain: add the comparison as a gate with `--max-regression` where the path matters, in
   the tier its cost allows. The limit covers the median and the mean, so rare slow runs count.
7. For a long climb on 1 metric, freeze the harness first. Then 1 change per round, kept only when
   it beats the noise, with each try and its number in a log. Review the harness, not just the
   score, since a climb will find any hole in it.

For CI, [verify the workload](../references/integration.md#evidence-per-build) first. Compare
matched cold and warm runs separately. Measure image pulls, layer misses and fixture setup.
Balance shards using observed durations. Count workers that actually ran tests, and verify
their final exits even when the controller reports success.

Measure feedback from request to verdict, including queue time and retries. Report the sample
size, median and p90, with total occupied worker time separately for cost. Concurrent waits
overlap. A smaller selection can save work without making a runner faster.

Use [cached-check.sh](../scripts/cached-check.sh) for local iteration with unchanged inputs.
Record the input versions. Always run the landing gate on the exact candidate.

**Reply:** faster, slower, no measurable difference or inconclusive, then the numbers with run
count and range, the limit, and how to rerun it.
