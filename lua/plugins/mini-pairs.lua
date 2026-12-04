-- mini.pairs: auto-close brackets and quotes in insert mode only.
--
-- LazyVim turns it on in the command line too (`modes.command = true`). There a typed `(`
-- becomes `()`, so `/foo(` searched for `foo()` and found nothing, with no hint why, and
-- `:s/(x)/y/` patterns needed the extra closer deleted by hand. Found by the 2026-12-03 E2E run
-- (scripts/e2e/suite_realdev.py, `cmdline searches that needed a pairs closer deleted`).
--
-- `opts` is a table, so lazy.nvim deep-merges it into LazyVim's spec: only this one key
-- changes, and skip_next / skip_ts / markdown stay as LazyVim sets them.
return {
  "nvim-mini/mini.pairs",
  opts = {
    modes = { command = false },
  },
}
