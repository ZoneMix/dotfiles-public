---
component: LinkRow
summary: 1 row of a list or table that opens 1 page. The whole row is the link, with a cue that shows before hover.
confirmed:
---

## ASK THIS FIRST

Does the whole row go to 1 place? If it holds 2 actions, the row itself is not a link.

## USE IT FOR

- A row in a list, table or grid that opens the item it names.

## DON'T USE IT FOR

- A row with its own buttons or menu. The link covers the full row and takes their clicks. Make the
  name the link and leave the row plain.
- A row that changes something on this page, such as a filter. A link that goes nowhere breaks the
  back button. Keep the choice in the address with `useUrlState`.
- A menu or navigation bar. Its items are plain links already.

## WRITING

- `label` is the name of the item, never "View" or "Open".
- `cue` is 1 quiet mark, such as an arrow. Hover may strengthen it and never introduces it.

```tsx
{hosts.map((h) => <LinkRow key={h.id} as="li" href={`/hosts/${h.id}`} label={h.name} cue="→" />)}
```

## BEHAVIOR

- It is 1 real link, so it opens in a new tab, takes focus once and reads as its label.
- `as` picks the element: `li` in a list, `tr` in a table, and `div` in a grid with roles.
- In a table it draws the first and last cells, and `children` are the cells between them.

## IF NOTHING HERE FITS

- Stop and say so. Don't put a click handler on the row.
