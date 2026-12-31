---
decision: Hints over labels
summary: An icon button in a toolbar shows its name in a hint.
status: accepted
---

## SCOPE

Toolbars with more than 4 buttons.

## DECISION

Show the icon alone, with its name in a `Tooltip`.

## REASON

Labels pushed the last 2 buttons off a laptop screen.

## EVIDENCE

- The toolbar review of 2026-11-03.

## EXCEPTIONS

- None.

## EXAMPLES

```tsx bad
<button>Download</button>
```

```tsx
<Tooltip text="Download invoice" />
```

## OPEN QUESTIONS

- None.
