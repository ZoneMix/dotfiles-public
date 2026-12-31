# Measuring against the jobs and critiquing screenshots

Start with the problem the user noticed. Compare the same data, viewport, permissions and
start state. Pick checks that can disprove the improvement. A measured difference in click
count tells you little if users now have to guess what will happen.

## The scorecard

Choose relevant measures from these console examples. Set targets for this product.

| Measure | How | Gate |
| --- | --- | --- |
| Steps per job | Run selected tasks from the same start and count clicks, keystrokes and chords | Remove unnecessary steps while keeping safeguards |
| Context at decision | For each decision job, count navigations needed to see everything in its `context_needed` | Zero |
| Keyboard coverage | Run each job keyboard-only in a driven browser test | Every frequent job passes |
| Inventory coverage | Tick every inventory action against a place in the new design | Zero dropped actions |
| Mode parity | Compare capabilities for each role and interface | Preserve human-only boundaries |
| Gates | Every gate in SKILL.md's "Run the gates", the browser ones at the viewport matrix | 0 findings over the baseline |
| Hierarchy | Identify what attracts attention first and which action follows | Matches the task |
| Clutter | Compare secondary text and controls before and after | Less rereading or detouring |
| First view | Time from data ready to first meaningful paint on the target machine | Meet the product's performance budget |
| Interaction | Time from input to feedback | Timely feedback without unconfirmed success |
| Long lists | Scroll and filter at realistic volume (tens of thousands of feed or log rows) | No dropped frames a user would notice |
| Idle CPU | Profile with live updates paused for a minute | Near zero, nothing animating |
| Soak | The busiest page open for an hour over the real network path | No freeze, growth or lost stream |
| Accessibility | axe, greyscale and colour-vision simulations. The gates own contrast, colour alone, status lightness and reduced motion | Review each axe and simulation issue |
| Viewports | The viewport matrix plus 200% text | No overflow, clipping or overlap |
| Type | Smallest computed font size and number of families | Legible hierarchy at the target size |
| Chrome | Height above the first data row at the main design width | At or under the product's target |
| Rows visible | Rows on the first screen at the main design width | At or above the product's target |

Keep methods with the reported numbers so anyone can rerun them. State what you observed
and separate it from expectations.

### Running the jobs

For recurring flows, encode the acceptance tests in the project's existing runner.
For a one-off check, perform the steps directly. Each test starts at its real entry point, performs the job, and asserts the done
condition. Count steps from the test itself, not from memory. Run the same tests against the
current product where possible, so the comparison is real.

### Stating regressions

Check for regressions job by job. If a safety step adds friction, state which mistake it
prevents and why that tradeoff fits. Report unresolved defects.

## The screenshot set

For changed screens, choose captures that test the claim. Use synthetic data.

- The main path at the default and constrained viewport.
- Relevant themes, large text, a wide workspace or a resized detail pane.
- A difficult state such as an interrupted edit or a failed submission.
- Before and after at the same sizes when the old design is available.

Keep the actual viewport height for sticky controls and scrolling. A full page capture
can supplement this view. Inspect the images yourself, including at actual size.

## Critique protocol

Inspect the relevant points, fix observed defects and repeat until the task passes. Stop
when more changes would reflect preference alone. Report blockers and limits.

1. Walk the jobs on the screenshots. For each top job, find on the image where it starts, what
   the user sees, where the next action is, and what they would still need to open. Write the
   answer down.
2. Run the gates and fix every finding they report, since a gate's finding needs no judgment.
3. List each sentence, count, badge, border and control the user can act without, and delete
   it. Then do 1 more pass over what is left.
4. Check state. Is freshness shown where it matters? Are limits stated? Is anything
   truncated without a way to recover it?
5. Compare with the current product and any available reference screenshots at the same
   width. Where an exemplar shows more useful information in the same space with less on
   screen, find out why.

Write each round's findings as a short list of changes, make them, and capture again.

## Independent review

For risky or broad changes, give an available reviewer the jobs, the screenshots and the scorecard, but
not your reasoning or conclusions, and ask them to perform the jobs on the screenshots and list
what slows them down. A reviewer handed your conclusion tends to confirm it. Treat their
findings like a test failure: fix them or record why not.
