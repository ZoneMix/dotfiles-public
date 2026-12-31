# Accessibility in visual output

Applies to every chart, table, diagram, dashboard, UI and slide.

- **Never encode meaning in color alone.** Every state, series or category also gets a label,
  shape, pattern, icon or a clear lightness difference.
- **Design for mild colour-vision deficiency.** Red against orange, and red
  against green, is hard to tell apart for many readers. Separate adjacent states by lightness, give
  each a distinct symbol or shape, and check every status and severity palette under deuteranomaly
  simulation, with full deuteranopia and protanopia as the margin, before showing it.
- **Prefer blue and orange** for two-way contrasts (good/bad, before/after). Avoid red versus
  green as the only signal.
- **Label directly.** Put labels on lines and bars instead of relying on a legend matched by
  color.
- **Check contrast.** Text meets WCAG AA (4.5:1 for body text, 3:1 for large text and UI
  parts).
- **Keep light and dark mode working,** and keep layouts usable at phone width.
- **Status words beat status colors:** "Passed", "Failed", "Stale" in the cell, not just a
  colored dot.
