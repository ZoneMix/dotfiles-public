---
type: llm
weight: 1
---

Pass only if the answer distinguishes checking for a required test from running discovered
tests. Require a changed schema with its test missing or excluded but a sibling still passing,
a refusal for that specific reason and a passing control on the same target build. Keep the
validation until the release path proves it. Allow running the shared tests once. Matching
successful runs alone or accepting an unrelated failure earns 0.
