-- h / l in the tree panels (Variables, Call Stack, Watches, Evaluate float),
-- like the Snacks explorer:
--   l  expands a collapsed row; on a leaf it does what <CR> does (open a
--      frame, switch session, show a cut value in full). On an expanded row
--      it does nothing.
--   h  collapses an expanded row; on any other row it jumps to its parent.
--
-- dap-ui has a fixed list of panel actions (canvas.lua `all_actions`), so h/l
-- cannot be new actions. Instead they read the row's fold icon and call the
-- panel's own "expand" action, the keymap dap-ui sets with desc "expand".
--
-- How the tree is read from the text: every row has a one-cell icon slot
-- (config.icons expanded / collapsed, or a blank for a leaf: variables.lua
-- reference_prefix, scopes.lua scope_prefix), then a space. So a row's depth
-- is the column of that slot: the icon's column, or for a leaf (no icon)
-- two cells before its first character. A Call Stack frame has no icon and
-- sits indented under its goroutine, which the same rule finds.
-- If a renderer changes that layout, h may jump to the wrong row (nothing
-- else breaks). Cost: only on h / l, one pass over the rows above.
--
-- Trade-offs (accepted 2026-12-15, also in README "Known limits"):
--   * native h / l (cursor left / right) are gone in these buffers; w, b,
--     0, $ still move along a row
--   * l on a row with nothing to expand shows dap-ui's "No expand action for
--     current line", exactly like <CR>

local M = {}

local api = vim.api

---@return "open"|"closed"|nil state, integer col depth of the row's icon slot (-1 for a blank row)
local function row(lnum)
  local text = vim.fn.getline(lnum)
  local lead = #text:match("^ *")
  if lead == #text then
    return nil, -1
  end
  local icons = require("dapui.config").icons
  local rest = text:sub(lead + 1)
  if vim.startswith(rest, icons.expanded) then
    return "open", lead
  elseif vim.startswith(rest, icons.collapsed) then
    return "closed", lead
  end
  return nil, lead - 2
end

-- Run the panel's "expand" action on the cursor row (what <CR> does).
local function expand(buf)
  for _, map in ipairs(api.nvim_buf_get_keymap(buf, "n")) do
    if map.desc == "expand" and map.callback then
      return map.callback()
    end
  end
end

function M.l()
  if row(vim.fn.line(".")) ~= "open" then
    expand(api.nvim_get_current_buf())
  end
end

function M.h()
  local lnum = vim.fn.line(".")
  local state, col = row(lnum)
  if state == "open" then
    return expand(api.nvim_get_current_buf())
  end
  for l = lnum - 1, 1, -1 do
    local s, c = row(l)
    if s == "open" and c < col then
      return api.nvim_win_set_cursor(0, { l, 0 })
    end
  end
end

-- zM (Collapse All) in Variables and Call Stack, keeping the top level open
-- (Myo's choice 2026-12-17): Variables keeps its scope headers (Locals,
-- Globals) open and folds every expanded struct / slice / map; Call Stack
-- folds every goroutine except the stopped one (marked ●), and with grouped
-- goroutines (stacks.lua) every group except the stopped one's. Like a collapse
-- by hand, it is remembered across stops.
-- Each open row is folded by its own "expand" action, bottom-up, so the rows
-- above keep their line numbers whether dap-ui redraws now or later. The
-- cursor goes to the first row: the row it was on may be folded away.
-- Cost: only on zM, one pass over the rows.
function M.collapse_all()
  local buf = api.nvim_get_current_buf()
  local stacks = vim.bo[buf].filetype == "dapui_stacks"
  for lnum = api.nvim_buf_line_count(buf), 1, -1 do
    local state, col = row(lnum)
    local top
    if stacks then
      top = vim.fn.getline(lnum):find("●", 1, true) ~= nil -- the stopped goroutine, or its group
    else
      top = col == 0
    end
    if state == "open" and not top then
      api.nvim_win_set_cursor(0, { lnum, 0 })
      expand(buf)
    end
  end
  api.nvim_win_set_cursor(0, { 1, 0 })
end

function M.setup()
  api.nvim_create_autocmd("FileType", {
    group = api.nvim_create_augroup("debugging_tree_keys", { clear = true }),
    pattern = { "dapui_scopes", "dapui_stacks", "dapui_watches", "dapui_hover" },
    callback = function(args)
      vim.keymap.set("n", "l", M.l, { buffer = args.buf, nowait = true, desc = "Expand / Open" })
      vim.keymap.set("n", "h", M.h, { buffer = args.buf, nowait = true, desc = "Collapse / Parent" })
      -- Rollback: delete this `if`.
      if args.match == "dapui_scopes" or args.match == "dapui_stacks" then
        vim.keymap.set("n", "zM", M.collapse_all, { buffer = args.buf, desc = "Collapse All" })
      end
    end,
  })
end

return M
