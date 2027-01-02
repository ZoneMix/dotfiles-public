---
max_turns: 6
allowed_tools: [Skill, Read]
tags: [behavior, ci]
---

The same suite used to run on 1 worker in 90 seconds with no wait. This time we requested
4 workers. After a 30-second queue, 2 started together and ran for 50 and 80 seconds,
including 20 seconds of setup on each. No other worker started. The case list matches.
Did splitting it save feedback time or worker time? What would you measure next?
