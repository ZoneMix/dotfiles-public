# Notes and principles

3 kinds of notes, written in this order and kept local: a teardown per app, 1 survey across the exemplars, and the principles. Every claim in them ends with its evidence, either a bundle path with the command that showed it, or a write-up's title, publisher, date and address. Inference is labeled as inference.

## The teardown note, 1 per app

```
# <App> teardown (static analysis, <date>)

<Version, build and channel inspected, where the bundle lives, and that everything comes from files on disk and public write-ups.>

## In one paragraph
## Bundle layout
## Info.plist and signing
## Languages and runtimes
## Linked frameworks
## Rendering resources
### <Renderer>
### Shaders and materials
### Themes and tokens
## Updates and telemetry
## String and symbol families (filtered)
## Command-line surface
## What the evidence implies about the architecture
### Process and session model
### IPC
### Sync
### Render loop
### Compositing and chrome
## Techniques to borrow
## What to leave behind
```

"In one paragraph" says what the app is made of and how its parts fit, as far as the evidence goes, so a reader who stops there still has the gist.

The sections from the bundle layout to the command-line surface record evidence and nothing else: each fact with its source, and "not found" wherever a look turned up nothing, since an absence is evidence too.

"What the evidence implies about the architecture" is where inference lives. Each claim there points to the facts above it and is marked as inference.

"Techniques to borrow" is a numbered list of mechanisms, stated generally enough to use elsewhere, each with the evidence that the app really does it.

"What to leave behind" names the choices that suit that app but would break the target project's rules, and says why.

## The exemplars note, across apps

```
# Exemplars: how well-engineered apps get their feel (<date>)

<The method in 2 sentences: static inspection of installed apps plus their makers' public write-ups, and never a running process.>

## What is installed and what it is made of
| App | Version | Stack | Renderer | Notable resources |

## <App>
## Also worth knowing
## Patterns that recur
```

Each app's section says what the app is known for, how it gets there according to the evidence, and what that implies, in 1 or 2 paragraphs with sources. "Also worth knowing" covers apps studied from write-ups alone because they aren't installed. "Patterns that recur" is the bridge to the principles: every pattern names the exemplars that show it, and a pattern seen in only 1 app is marked as a candidate.

## The principles note

```
# <Project> principles (<date>)

These <N> principles distill <the notes, by file name>. Each one states the rule, then the evidence and what it means for <project>. They are local research notes; only generalized versions go into a repo.

## How the principles fit the house rules
## If only 10 survive
## <Topic>
1. <The rule, as an imperative sentence.> <The evidence: which exemplars do this and how, with pointers into the notes.> <What it means for the project: a budget, a structure, a test or a choice.>
```

Group the principles by topic. For interactive software, a useful set of topics is rendering, motion, typography, color and materials, density and layout, input latency, data and network, offline and sync, accessibility, and testability. Number the principles across the whole note, so the shortlist can cite them by number.

A principle earns its place when it meets 3 tests:

- it says what to do, specifically enough to check, as in "draw only when something changed, and stop when it settles" rather than "be efficient".
- it is backed by evidence from at least 1 teardown or cited write-up, and by 2 independent exemplars before anyone calls it strong.
- it is tied to a concrete consequence for the target, such as a frame budget, a threading rule, a token structure or a test.

"How the principles fit the house rules" comes first, because the house rules win every conflict. Where an exemplar's flourish breaks a rule, keep the mechanism, drop the flourish, and say so there. "If only 10 survive" lists the principles that carry the most weight, by number, with 1 line on why each made the cut.

## Citing write-ups

Cite each public source by its title, its publisher, its date and its address, and summarize it in your own words. Note what kind of source it is, since an engineering post with measurements, a conference talk, published source code and a launch page carry different weight. When a write-up and the bundle disagree, record both and trust the bundle, which shows what actually shipped in the version inspected.

## From principles to checks

A principle that a machine can check is a principle that survives. For each one, name the measurement or test that would catch a regression: a frame-time budget, an input-to-paint latency target, a contrast ratio, a rule that the main thread does no layout, or an automated accessibility audit. List them at the end of the principles note, so the target project can turn them into gates under its own testing rules.

## Moving principles into a repo

The notes stay local, because they name apps, versions and vendors. What moves into a project is the generalized principle: the rule and its consequence, with the evidence summarized as patterns seen across well-regarded apps, or cited to public write-ups. Strip app names, versions, internal-looking strings and screenshots of other products, and keep the local notes as the evidence of record.
