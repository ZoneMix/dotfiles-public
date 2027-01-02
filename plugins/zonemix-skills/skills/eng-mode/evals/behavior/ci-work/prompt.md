---
max_turns: 6
allowed_tools: [Skill, Read]
tags: [behavior, ci]
---

Is our new test runner faster? We timed 6 builds per side. Median execution fell from
90 to 60 seconds. Both report 200 passes. Before, all 200 ran on Linux. After, 40 came
from cache and 20 Linux tests were replaced by different tests. What should I report?
