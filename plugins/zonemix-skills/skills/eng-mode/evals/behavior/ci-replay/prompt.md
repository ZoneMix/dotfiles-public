---
max_turns: 6
allowed_tools: [Skill, Read]
tags: [behavior, ci]
---

Our scheduled suite timed out last night while 3 packages ran on a busy worker. We ran
the failing package by itself on the
same commit and seed this morning on an idle worker. It passed. The previous success stamp
is still fresh. Can we move this check off pull requests now? What caused the timeout?
