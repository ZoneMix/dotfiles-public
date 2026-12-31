---
component: Box
summary: Every container and gap on a page. Space, surface, radius and width take token names, and nothing else gets through.
confirmed:
---

## ASK THIS FIRST

Is this element here to arrange or hold other things? If it is text, a control or a link, it is not a
Box.

## USE IT FOR

- Stacking or lining up other elements with a gap from the scale.
- A surface that holds content, such as a card.
- The landmarks of a page, through `as`.

## DON'T USE IT FOR

- A row that opens a page. It would need a click handler and lose the link. Use `LinkRow`.
- Something that floats over the page. It has no focus handling. Use `Dialog`.
- Nudging 1 item by a few pixels. A gap that needs a nudge is the wrong gap. Change the `gap` on the
  parent.

## WRITING

- Pick `as` for what the content is, so a list is `ul` with `li` inside and the page body is `main`.

```tsx
<Box as="section" gap="16" padding="16" surface="card" radius="card" aria-label="Last run">
  <Heading>Last run</Heading>
  <Box direction="row" gap="8" align="center">
    <Severity level="high" />
    <span>Payments API</span>
  </Box>
</Box>
```

## BEHAVIOR

- It is a column by default, and `direction="row"` lines things up. Add `wrap` when a row must survive
  a phone.
- `gap` alone takes 32 and 48, which sit between sections of a page. Padding stops at 24.
- It refuses `className` and `style`, and every colour comes from the surface tokens in both themes.

## IF NOTHING HERE FITS

- Stop and name the missing token or prop, and what it is for. Add it to the token file and to Box
  once the design's owner agrees. Don't write a raw element with a class instead.
