# Writing and design

## Prose

Prose voice lives in one place. Follow the Writing Voice section of `~/.agents/AGENTS.md`,
read the `plain-writing` skill's base voice for every surface at
`~/dotfiles/plugins/zonemix-skills/skills/plain-writing/references/voice.md`,
and run `prose-lint` on the draft.

## Interface copy

- **Labels are short and plain.** Cut helper subtexts, captions and footnote sentences that
  don't carry information.
- **Buttons and navigation say what they do** in plain words, not icons or abbreviations
  alone.

## Page design

- **Quiet, not busy.** Separate things with space rather than rules and boxes. No accent bars
  down the left edge of callouts or cards; a plain surface panel is enough.
- **Two typefaces at most,** each with one clear job (headings and controls, reading text).
- **Product grade, not scaffold.** Design the whole experience (layout, hierarchy, feedback,
  empty and error states), then check it in a real browser at phone and desktop widths, in
  light and dark mode, before calling it done.
- **Accessible by default.** See `accessibility.md`.
