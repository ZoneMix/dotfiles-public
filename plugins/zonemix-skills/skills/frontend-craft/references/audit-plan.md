# Design plan template

Read this at step 7 of [audit.md](audit.md), for each change the user chose. The executor has only the plan, so
write out every path, command and value.

```markdown
# <Outcome>

Written against: <commit or unavailable>

## Evidence chain

- Surface: `<path, route, or rendered state>`
- Problem: <direct observation>
- Verified by: <source read, gate command, or rendered at WxH>
- What the user suffers: <what they misread, miss or cannot do>
- Design evidence: `<documentation, style, token, component, pattern, or rendered surface>`
- Owner: `<path or surface>`
- Scope and affected surfaces: `<paths or surfaces>`
- Uncertainty: <none, or what requires validation>

## Design decision

<State the appropriately scoped change and why it resolves the root problem.>

## Reuse

- `<token, variable, component, variant, or composition>`
- Exemplar: `<path>`

If a new primitive is required, state why the existing system cannot express the decision, where the primitive belongs, and which consumers should share it.

## Changes

1. `<exact path or surface>`
   - Change: <implementation-ready behavior or structure>
   - Preserve: <valid behavior or identity>
   - Verify: <observable result>

## Scope

- Inherit: <consumers that receive the change>
- Verify: <consumers that may be affected>
- Exclude: <valid exceptions and unrelated work>

## Validation

- Product: <task and expected outcome>
- Interface: <relevant routes, states, content extremes, interactions, and viewports>
- System: <confirm appropriate reuse and absence of an unintended parallel pattern>

## Gate proof

- Gates at: <frontend-craft commit the audit ran, from `git -C <frontend-craft folder> log -1 --format=%h`>
- Before: `<exact gate command, every folder written out>` prints `<the exact finding line>`
- After: the same command prints no `<rule id>` line for `<file, or route@WxH>`
- Baseline: `<project path>/<file>` lowers `<rule id>` for `<key>` from <N> to <M>. After the fix,
  rerun with `--baseline "<project path>/<file>" --write-baseline`, because the gate exits 1 until
  a fallen count is lowered.
- Inherited: no new `<rule id>` finding on `<consumer paths>`

Run Before first, to show the gate sees the defect. Drop the Baseline line when the project commits
no baseline for that gate. When no gate found the defect, replace the block with 1 line:
`- Check: <exact command> prints <expected result>`.

## Stop conditions

- Stop if <a key assumption fails, ownership changes, or scope must widen>.

## Design documentation

- After acceptance and validation: <exact decision to record and its destination, or none>
```
