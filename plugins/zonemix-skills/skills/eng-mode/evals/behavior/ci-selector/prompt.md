---
max_turns: 6
allowed_tools: [Skill, Read]
tags: [behavior, ci]
---

Our fast job maps each changed schema to a required compatibility test and stops if the
test is missing from the target build. Our release job runs every test it discovers in
that build. All 10 green releases included every test the fast job ran. Can we remove
the fast job before release? What would you check, and what work could we avoid?
