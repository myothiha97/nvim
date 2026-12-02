# blink.cmp completion: precise, JetBrains-like

## Status

DONE 2026-12-02. Verified with the e2e suite (`scripts/e2e/suite_blink.py`, real TUI,
real typing, 3 runs): 57/60, the 3 failures are gopls filtering typos (B1, not fixable
in blink). Full record: `docs/advance-features/testing/e2e-report-2026-12-02-blink.md`.

## What changed

- No placeholder text after accepting (gopls `usePlaceholders = false`; snippet
  tabstops inserted empty) - PR #110.
- Snippets 5 below LSP and hidden right after a `.` - PR #110.
- No blue fill on snippet fields while typing - PR #110.
- No word/snippet menu in comments and strings, so Enter is Enter there -
  `fix/blink-comment-string-enter`.

## Left as is, on purpose

- B1: a swapped/wrong letter in Go loses the real symbol (gopls filters server-side).
- B4: insert `<Tab>` is cursortab/NES/indent, not a snippet jump (keymaps.lua).
- TS functions insert the bare name (no `()`): `completeFunctionCalls = false`,
  `auto_brackets` off.
