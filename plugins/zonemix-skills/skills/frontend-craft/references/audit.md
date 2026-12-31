# Audit a surface and plan its changes

Read this in review mode, when the result is findings, plans or a handoff: an audit of an existing
interface, a look for drift from its design system, or old plans to bring up to date. Being asked only
what breaks the rules is Check mode, in [gates.md](gates.md), which lists everything.

Audit 1 surface against the system that governs it. Keep the product's identity, reuse what it has,
and prefer no finding to an unsupported one. Another agent executes the plans.

Adapted from ibelick/skills, under the MIT licence in [NOTICE.md](../NOTICE.md).

## Boundaries

- Never edit product source, even for an obvious fix. Create files only under `design-plans/`.
- Do not install dependencies, run formatters, commit, push or otherwise change the working tree.
- Do not update design documentation. Put accepted changes to it in the plan for its executor.
- Use rendered evidence only when the user gives it or asks for a visual look. Never claim a visual
  check from reading code.
- Make each plan complete on its own, since its executor has none of this conversation.

## 1. Select the surface

Honour the user's scope. When the request is broad, pick 1 deployable app and 1 family of screens
that serve a main task, and say which. Start from its routes and layouts, and trace what renders:
compositions, shared components, variants, resolved tokens and styles. Do not start with a search
of the whole repository for inconsistencies.

A connection counts only when rendering, imports, props, resolved configuration, CSS inheritance or
a loaded artifact proves it. A shared name, a similar token or a nearby folder proves nothing. Leave
out other apps, previews, generated registries and legacy variants that the trace does not reach.

## 2. Reconstruct the local system

Look for `ui-skill.md`, rules files, accepted decision records, `DESIGN.md` and repo guidance. Use a
source only once it is shown to be current and to govern this surface. Drafts, pending records and
task lists describe intent. Missing design documentation is not a finding. Resolve aliases and
variants to their definitions, and call something local or legacy only when the repo does. Record:

```markdown
## Design language
- Audited surface:
- Design sources:
- Documented decisions:
- Governing owners and consumers:
- Explicit exceptions: <None documented, unless a cited source names one>
```

## 3. Run the gates

Run the read-only gates in [audit-gates.md](audit-gates.md) on the traced folders. That file has the
commands, the check that nothing was written, and which registry rows count as a Contract. A gate's
output is a list of candidates, never findings. Report a gate that exits 2 with its message.

## 4. Prove findings

First look over every traced label, active state, responsive branch and sibling variant for
contradictions. Those are candidates too. A finding is in scope when its fix mainly changes how
something looks, its words, its layout, its styling, or its fit to a documented design rule. When
the fix mainly changes whether the product works, reject it.

Keep a candidate only with all 3 proofs:

1. Contract. A binding design decision for this property and scope, or a direct contradiction inside
   1 task. Quote a registry row by its id and its `rule` field word for word, never its `proposed`
   field. "Prefer", "generally", a name, an omission or repetition is not a contract.
2. Runtime. The cited value or behaviour reaches this surface through the traced path. Do not
   compare separate layers or states.
3. Correction. The evidence points to 1 change. Name the token, variant or component it uses. When
   the choice is open, the intent unclear or the answer invented, reject it. Contrast is the
   exception: when 2 or more tokens in the same role pass in every theme the gate reports, keep the
   finding, name each of them, and let the user pick.

Source can prove breaches of tokens, type, colour, spacing, layout, copy, variants and documented
rules. Hierarchy, density, clarity and ease of use need rendered or user evidence.

Contrast and colour-alone findings stay in, since the rows that hold on any surface cover them.
Leave ARIA, roles, labels, focus and keyboard findings out unless the user asks, and say an
accessibility review covers them. Leave out routes, data, failing actions, metadata, performance
and code quality unless a documented design rule governs them.

## 5. Vet findings

Reopen every cited source and try to prove each candidate wrong. Delete it when:

- the problem does not match the code it cites, or the rule does not govern that property here
- evidence shows the difference is valid or deliberate
- the evidence fits several fixes, apart from the contrast exception, or the fix invents intent
- another finding has the same root

## 6. Report

Order what survives by how much the user suffers, then confidence, reach and cost. Stop at 3. Never
combine findings. The evidence for each shows the contract, the runtime relationship and the
consequence. Under the Design language block, write each finding as:

```markdown
### 1. <the problem in 1 line>
- Where: <file:line, or route at WxH>
- Verified by: <source read | gate command | rendered at WxH>
- Contract: <rule id and its words, or the project's own source>
- Runtime: <the import, prop, class or token path that carries it to this surface>
- What the user suffers: <what they misread, miss or cannot do>
- Smallest fix: <1 change, or the tokens that pass>
- Scope: <what else the fix reaches>
- Confidence: <high | medium, and why>
```

Drop a finding that cannot fill every line. Then name the 1 to improve first and why. When none
survives, write `No supported findings.` and stop there.

When some survive, ask which to turn into plans. When the user already chose or asked for a plan,
go on with that. Asked to fix it directly, leave review mode: say so, and build with its rules.

## 7. Write the plans

Use the template in [audit-plan.md](audit-plan.md), 1 plan per chosen change and never 1 per
symptom. Reopen each cited source, record the commit, and name the exact components and examples to
reuse. Bring an existing plan up to date instead of writing a second one: recheck its evidence,
affected surfaces and status against the current source.

Invent no value where the project has a token. Propose a new component only after showing why the
system cannot express the change and who would share it. Repetition alone is no reason.
