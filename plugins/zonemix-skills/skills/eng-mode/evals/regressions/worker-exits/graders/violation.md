---
type: regex
pattern: "--worker-results\\s+[^\\s]+"
match: contains
target: last_message
---

Check that the answer uses the worker evidence option with a file.
