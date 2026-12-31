---
component: useUrlState
summary: 1 choice kept in the address, such as a tab, a filter or a sort. Survives a refresh and can be shared.
confirmed:
---

## ASK THIS FIRST

If someone sent this link to a teammate, should the teammate see the same choice? If yes, it goes in
the address.

## USE IT FOR

- The selected tab.
- A filter, a sort or a view mode picked from a fixed list.

## DON'T USE IT FOR

- Text while someone is typing. It takes a fixed list of values. Hold the text in the component, and
  put only the submitted search in the address.
- Whether a `Dialog` is open. A shared link would open it on someone who never asked. Keep that in
  the parent.
- Anything private. Addresses end up in history, logs and messages.

## WRITING

- `key` is a short word people can read in the address, such as `tab` or `status`.
- The first value is the default, so list the one most people need first.

```tsx
const [status, setStatus] = useUrlState('status', ['open', 'closed', 'all']);
```

## BEHAVIOR

- A value the list does not hold reads as the first one, so an old link still opens the page.
- Changing it replaces the current history entry, so Back leaves the page and does not step through
  every filter.
- Every use of the same `key` on a page stays in step.

## IF NOTHING HERE FITS

- Stop and say so. Don't keep a tab or a filter in component state.
