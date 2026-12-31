---
component: AsyncView
summary: Any part of a page that waits for data. Shows 1 skeleton, then the data, the empty state or the error.
confirmed:
---

## ASK THIS FIRST

Can this part be on screen before its data is? If the data is always there first, render it plainly.

## USE IT FOR

- A list, table or panel filled by 1 request.
- Content that can come back empty or fail.

## DON'T USE IT FOR

- Parts of 1 view that load from the same request. Skeletons in a chain make the page jump several
  times. Put 1 `AsyncView` around them all.
- A button that is saving. The page is already there, so nothing needs a skeleton. The button sets
  `aria-busy` and `disabled` on itself, and keeps its label and its width.
- The state of a job, such as running or failed. That is data, and it needs a word. Show the word
  beside its symbol, as `Severity` does.

## WRITING

- The empty state says what would be here, and offers an action only when the person can add it.
- The error says what failed and what to do next. Right: "Could not load runs. Try again."

```tsx
<AsyncView
  result={runs}
  skeleton={<RunRows rows={5} />}
  empty={<p>No runs yet</p>}
  error={() => <p>Could not load runs. Try again.</p>}
>
  {(data) => <RunTable runs={data} />}
</AsyncView>
```

## BEHAVIOR

- The empty state shows only after the data has arrived, so it never flashes while loading.
- An empty list counts as empty. Pass `isEmpty` for any other shape.
- Draw the skeleton at the size of the final layout, so nothing moves when the data lands.
- It writes `aria-busy` on its own box, and the marks the gates read. Leave them alone.

## IF NOTHING HERE FITS

- Stop and say so. Don't write a loading flag beside it.
