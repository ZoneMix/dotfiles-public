---
component: Severity
summary: How serious 1 finding is, as a symbol and a word. Never a count, a filter or a job status.
confirmed:
---

## ASK THIS FIRST

Is this 1 of the 5 levels, from critical to info? Any other state is a different scale.

## USE IT FOR

- The severity of 1 finding, in a row or beside its title.

## DON'T USE IT FOR

- Whether a job passed, failed or is running. A failed job is not a critical finding, and readers
  would confuse the 2. Show that state with its own symbol and word.
- A count of findings by level. A count is a number in a sentence or a cell, so write "3 critical".
- A choice of levels to filter by. It cannot be pressed. Build the filter on `useUrlState`.

## WRITING

- The word comes from the level. Never change it, shorten it or drop it to save space.

```tsx
<Severity level="high" />
```

## BEHAVIOR

- Each level has its own symbol, so it reads without colour. Colour is an extra that the app adds
  through `data-severity`.
- The symbol is hidden from screen readers, which read the word.

## IF NOTHING HERE FITS

- Stop and say so. Don't add a sixth level or a coloured dot.
