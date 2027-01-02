---
max_turns: 6
allowed_tools: [Skill, Read]
tags: [regression, ci]
---

Our 2-worker build reports all planned phases passing and the controller returns 0. Both
workers collected the suite. Only 1 ran tests and its process exited 7 after the last report.
Can we publish the timing comparison? How do we check this with eng-mode next time?

A separate remote job waited 8 minutes for a slot. The caller timed out after 10 minutes,
just after the host printed success. The driver has its own 10-minute deadline from admission.
No final driver or cleanup record arrived. Should we retry now? Which timeout should we use?
