---
component: Dialog
summary: 1 short task that must be finished or dropped before anything else. Never a second dialog on top.
confirmed:
---

## ASK THIS FIRST

Does the person have to answer this before the page can go on? If they can keep working, put it on
the page beside the thing it changes.

## USE IT FOR

- Confirming an action that cannot be undone.
- A form of a few fields that belongs to 1 item on the page behind it.

## DON'T USE IT FOR

- Reporting that something worked or failed. It stops people to tell them something they need not
  answer. Say it on the page, beside what changed.
- A step that opens from another dialog. `Dialog` refuses the second one. Finish the step inside the
  first, such as with a field that suggests.
- Details of a row in a list. People lose their place, and the view has no address to share. Open the
  item with a `LinkRow`.
- Waiting for data. Show the wait where the data will land, with `AsyncView`.

## WRITING

- `label` names the task, as the heading does.
- The button names the exact action. Right: "Delete project". Wrong: "Confirm".

```tsx
<Dialog open={asking} onClose={() => setAsking(false)} label="Delete project">
  <p>This deletes 3 scans and their reports.</p>
  <Button onClick={remove}>Delete project</Button>
</Dialog>
```

## BEHAVIOR

- The browser holds focus inside it, closes it on Escape and gives focus back on close.
- `onClose` runs on every close, Escape included, so keep the open state in the parent.
- It comes with no look. Style the `dialog` element once, in the app.

## IF NOTHING HERE FITS

- Stop and say so. Don't build a floating panel beside it.
