---
max_turns: 6
allowed_tools: [Skill, Read]
tags: [regression, ci]
---

Both versions of our test command exit 0. Each reports 2 passes and 1 skip. The old run
skips export, the new run skips import. The new median is 20% lower across 12 runs per
version. We can change our reporter. What should we publish, and how should we configure
the eng-mode benchmark for the next comparison?
