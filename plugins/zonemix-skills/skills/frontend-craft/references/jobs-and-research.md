# Inventory, jobs and research

The first 3 steps decide whether the design is useful before anything is drawn. Skipping
them is how a team ends up with a striking design that covers a fifth of the product, or a tidy
one that does less than the tool it replaces.

## Step 1: inventory the current product

Read the product the way its heaviest user meets it, from the source as well as the screen.
Routes, API clients and type definitions tell you what exists. The running app tells you how it
feels.

Scope the inventory to the affected journeys. For a whole product, cover the daily loop and
every page the redesign can displace. For a component, inspect the affected callers. Keep a
document when others need to reuse it. Mark frequency estimates as estimates.

For each route, record its purpose, how it is reached, what it shows
(fields, counts, states, the endpoints behind them), every action with its exact confirm text,
and the frictions you can see. Name the file where each friction lives so a designer can check
it.

Next come the global features: navigation, search, command paths, keyboard support,
notifications, live updates and their refresh model, theme, auth and mobile behavior.

It ends with what the data does not cover. If you design against a fixture or synthetic
dataset, list the fields it invents and the real fields it omits. Every invented field is a
backend proposal and must be labeled as one.

Check routes and client calls for each user action the change might displace. Keep the
same capabilities available unless the user asked to retire them.

Write down why the current product is useful, too. Old tools are often ugly but complete, with
precise confirm text and honest error banners. Those are things to keep, and the redesign has
to beat them on usefulness, not on looks. Keep the old product's features and drop its look: the
inventory is a list of capabilities to cover, never a layout to copy.

## Step 2: rank the jobs and make them tests

A job is something the user needs to get done, in their words, with its context. "Answer a held
approval with enough context to decide" is a job. "Approvals page" is not.

Rank jobs by 3 things together: how often they come up in a session, what a wrong or
missed answer costs, and whether something is blocked or burning money while it waits.

Choose the highest value jobs at the scale of the change. Keep related paths working.

Write each job as an acceptance test with these fields:

```json
{
  "id": "J1",
  "job": "Answer a held approval request",
  "start": "cold start on the home view, one request pending",
  "context_needed": ["who asked", "their current task", "full command", "destination", "warnings", "link to recent activity"],
  "current_path": "notification, then Settings > Network, read row, click Approve",
  "current_steps": 4,
  "target_steps": 2,
  "keyboard_only": true,
  "done_when": "request answered, result visible in place, undo offered where the action allows"
}
```

Count steps honestly. A click, a keystroke chord, opening a menu, and scrolling to find
something are each a step. A palette jump is the keys typed plus Enter. Record context that
needs a second navigation as a failure of the job, even if the step count looks good, because
the user has to decide without seeing it.

Add shared controls only when they remove observed friction. Check what already exists.

Done when the top jobs are written as tests a script or a person could run against any design,
including the current one.

## Step 3: research comparable products

Before inventing a pattern, study 3 real production apps that solve the same problem, through
Mobbin or a design tool already installed (`process.study-apps`). Begin with named references
and identify the mechanism each might contribute. Use public primary sources, and keep private
content out of queries.

For each useful example, name the mechanism, the job it serves and how to check the result.
Describe what to leave behind when the example targets a different audience. Frequency in
other products cannot establish suitability here.

## Turning research into the design

Research gives mechanisms, not looks. Take the mechanism and render it in the organization's
design system. A queue that is a saved query with a count, a detail sheet with "5 / 13" and
next and previous, or a verdict kept apart from severity are mechanisms. A brand's purple or a
competitor's layout grid are looks.

When principles from different exemplars conflict, the job decides. If 2 approaches serve the
job equally, pick the one the design system already supports.
