# Comments: Drop the Italic

## Status

Done 2026-11-08: comments are upright, colour kept. Live as
`styles.comments = { italic = false }` in `lua/colorschemes/solarized-osaka/init.lua`.
Keywords went upright too on 2026-11-20. (Validated 2026-12-10.)

Original status, kept for the record: open, filed 2026-10-07, deferred because the
palette was closed at the time.

## The Idea

Comments are dim and italic, a double de-emphasis that reads poorly in long,
documentation-style comment blocks. Remove the italic and keep the colour.

Likely change: `styles.comments = { italic = false }` in the theme setup in
`lua/colorschemes/solarized-osaka/init.lua`.

## Related

Same idea as E6 option 1 in [`theme-enhancements.md`](theme-enhancements.md).
Decide them together at the checkpoint.
