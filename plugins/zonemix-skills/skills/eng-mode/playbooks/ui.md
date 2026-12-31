# UI

For any change to a screen, a component, a page or a slide deck, and any check of one against the
UI rules. The rules, gates and primitives live in `zonemix-skills:frontend-craft`. Load it before
any other step. This file says only what never changes.

1. Load `zonemix-skills:frontend-craft`. For an audit that ends in findings or a plan, use its
   audit reference and change nothing.
2. Start from the user's daily jobs and what the screen does today. A redesign keeps every feature
   and beats the old screen on steps, density and clarity. Usefulness beats spectacle.
3. Show a mockup of a new page or a redesign, and wait for the user's answer before building it.
   Explore several variants, score them on the same jobs and gates, and keep each rework beside
   its original.
4. Build from the design system. Its real logo files and tokens are the floor. A missing value
   means adding a token named for its use, or asking for one, never a one-off.
5. Reach 0 findings over the baseline on every gate before showing a screen. No gate sees
   a second scrollbar, frames and left edges that differ between pages, or text that is cut off or
   overlaps, so check those yourself.
6. Drive it in a real browser, across the full viewport and theme matrix, in your own tab, closed
   afterwards. Run local services the way the project does. Parallel workers stay headless.
7. Review every delegated design yourself, against the screenshots, before the user sees it.
8. When the user rejects a round, fix `zonemix-skills:frontend-craft` so the same miss can't
   recur, then redo the work.

**Reply:** what changed for the person using it, the screenshots, the gate results, and what is
left to judge by eye.
