---
component: popover
summary: Extra detail or a few controls beside the thing they belong to.
confirmed: popover.css@6202d1953f55, popover.tsx@513a18fd2517
---

## ASK THIS FIRST

Does it need more than a hint?

## USE IT FOR

- Explaining a term with a link to read more.
- Naming a view before saving it.

## DON'T USE IT FOR

- A short hint. It takes a press to open. Use a `Tooltip`.
- Dates of any kind. See `Dates`.

## WRITING

- Start with the answer.

```tsx
<Popover><p className="bg-card p-4 text-ink">Paid on the 1st of each month</p></Popover>
```

## BEHAVIOR

- It closes on Escape.

## IF NOTHING HERE FITS

- Stop and say so.
