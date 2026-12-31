---
component: Tooltip
summary: 1 short hint on hover. Nothing to press,
  nothing essential.
confirmed: tooltip.tsx@51273eee2b97
---

ASK THIS FIRST

Would someone get stuck without it?

USE IT FOR

- Naming a button that shows only an icon.
- Explaining a term in a few words.

DON’T USE IT FOR

- Anything with a link inside. It closes as the pointer leaves. Use `Popover`.
- Text already on the screen. Drop it, or give the control an `aria-label`.

WRITING

- Under 10 words.

```tsx
<Tooltip text="Download invoice" />
```

```tsx bad
<button className="p-[13px]">Submit</button>
```

BEHAVIOR

- It opens on focus too.

IF NOTHING HERE FITS

- Stop and say so.
