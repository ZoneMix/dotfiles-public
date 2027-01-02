---
skill: challenge-estimate
kinds: trigger, behavior
subject_model: opus
judge_model: sonnet
replicates: 3
max_cost_usd: 8
min_load_rate: 0.9
max_false_load_rate: 0.1
min_delta: 0.10
---

# Challenge a project estimate

Test whether the skill loads for a disputed timeline and stays quiet for adjacent requests.
Run 10 positive and 10 negative cases 3 times. Require at least 90% true loads and at most
10% false loads. If either misses, revise the description against the misses and retest once.
Report a second failure instead of adjusting the thresholds.

Remove only the estimation method for the comparison. Keep the same goal, reporting rules
and read-only scope. The 5 cases test work that can overlap, a shared reviewer, mandatory
observation, a mistaken throughput measure and missing evidence. Each numeric check tests a
necessary result. Its rubric judges the reasoning and whether the answer preserved scope.

Keep the method if the mean improvement is at least 0.10 and exceeds the spread between
replicates. Otherwise shorten it to the useful steps and retest once. Drop an unproven
revision after the second miss. No run is a pass until the results are scored.
