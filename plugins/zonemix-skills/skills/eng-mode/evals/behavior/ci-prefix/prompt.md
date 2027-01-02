---
max_turns: 6
allowed_tools: [Skill, Read]
tags: [behavior, ci]
---

Our queue tested changes A, B and C in order. Before B starts its final gate, A fails and
the remote base advances. B and C still have their original branch heads. Which results may
we use to merge B and C, and when should we check the inputs again?
