-- Recenter after a jump, but only when the target landed near the window edge.
--
-- WHY (2026-12-12): scrolloff is 0 (config/options.lua) so <C-e>/<C-y> and the
-- wheel leave the cursor in place while reading. The cost is that a jump to a
-- target just off-screen lands on the first or last visible line with no
-- context. Every jump family below calls `if_edge()` afterwards.
--
-- Edge-only, VS Code style ("reveal in center if outside viewport"): a target
-- already comfortably on screen does not move the view, so stepping through
-- matches/hunks/diagnostics that sit on one screen does not jolt it on every
-- press. Set EDGE to a large number (e.g. 999) to recenter after every jump.
--
-- Cost: a few window API reads, run once per jump keypress. Never on
-- CursorMoved or any other hot path.
local M = {}

-- Rows from the top/bottom that count as "too close to the edge".
M.EDGE = 5

function M.if_edge()
  local height = vim.api.nvim_win_get_height(0)
  local row = vim.fn.winline()
  if row > M.EDGE and row <= height - M.EDGE then
    return
  end
  -- Near the end of the buffer, zz would leave the lower half of the window
  -- empty. Let the view stay put there.
  if row > height - M.EDGE and vim.fn.line("$") - vim.fn.line(".") < height / 2 then
    return
  end
  vim.cmd("normal! zz")
end

-- For string mappings: append to the motion's keys. Double quotes inside on
-- purpose: this text can end up inside a Vimscript '...' string, where a single
-- quote would end the string early (E488: Trailing characters, 2026-12-12).
M.keys = '<Cmd>lua require("config.center").if_edge()<CR>'

return M
