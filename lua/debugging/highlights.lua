-- Colours of the debug panels (Variables, Call Stack, Watches, Evaluate).
--
-- dap-ui's defaults link its groups to broad theme groups: in solarized-osaka
-- that painted every type in the type yellow (`{*testing.T}` on every row),
-- every file name in the error red (`Define`) and every chevron in the
-- function blue, so the panels were louder than the code beside them.
--
-- Here every group is a LINK to an existing theme role, never a hex, so the
-- panels follow the theme and the palette has one source (one exception, the
-- inline values, see M.apply):
--   * variable names  -> field teal (@variable.member), as names read in code
--   * types, files, chevrons, status -> Comment: secondary, readable, quiet
--   * values          -> body text; strings and numbers in their syntax colours
--   * runtime frames  -> LineNr, dimmer than Comment (VS Code greys them)
--   * the stopped goroutine's marker and status -> DiagnosticWarn, the amber
--     of "stopped here", one mark per panel
--
-- Set without `default`, so they win over dap-ui's `hi default link`, and
-- re-applied on ColorScheme (a :colorscheme clears every group first).

local M = {}

local LINKS = {
  -- Variables / Watches / Evaluate
  DapUIVariable = "@variable.member",
  DapUIType = "Comment",
  DapUIValue = "Normal",
  DapUIDecoration = "Comment",
  DebugValueString = "@string",
  DebugValueNumber = "@number",
  DebugValueNil = "Comment",
  -- Call Stack (debugging/stacks.lua)
  DapUIThread = "Normal",
  DapUIFrameName = "Normal",
  DapUISource = "Comment",
  DapUILineNumber = "Comment",
  DebugStackSubtle = "LineNr",
  DebugStackStatus = "Comment",
  DebugStackStopped = "DiagnosticWarn",
}

function M.apply()
  for group, target in pairs(LINKS) do
    vim.api.nvim_set_hl(0, group, { link = target })
  end
  -- Inline values at the end of the line (nvim-dap-virtual-text): the warm
  -- neutral comment grey (Myo, 2026-12-16), read by ROLE from the palette, not
  -- Comment, which is the cooler `comment.dim`. The one non-link here: no
  -- theme group carries this grey. Plugin default (link Comment) when the
  -- palette is not there (another colorscheme).
  local ok, palette = pcall(require, "colorschemes.solarized-osaka.palette")
  local fg = ok and vim.tbl_get(palette, "variants", "comment", "neutral")
  vim.api.nvim_set_hl(0, "NvimDapVirtualText", fg and { fg = fg } or { link = "Comment" })
end

function M.setup()
  M.apply()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("debugging_highlights", { clear = true }),
    callback = M.apply,
  })
end

return M
