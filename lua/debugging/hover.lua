-- Mouse hover while stopped: show the variable's value (VS Code / GoLand).
--
-- config/mouse-hover.lua calls M.request() before its LSP request, only when
-- nvim-dap is already loaded. If no session is stopped, or the adapter can't
-- evaluate the word (keyword, package name, out of scope), it falls back to
-- the normal LSP hover.
--
-- Expression: the hovered word plus any `a.b.` chain to its left on the same
-- line, so hovering `count` in `cfg.limits.count` evaluates the whole path.
-- Context "hover" tells the adapter not to run side effects (Delve doesn't
-- call functions for it).
--
-- Delve cuts a composite value at 256 bytes plus "..." in every context but
-- "clipboard" (maxVarValueLen, Delve 1.27.2), so a big struct ended
-- mid-field. A value cut that way is asked for again in the "clipboard"
-- context, which Delve fills in full and runs no functions for (M.full, also
-- used by K on a code line, debugging/inline.lua).
--
-- Cost: one DAP `evaluate` request per hover that already passed
-- mouse-hover's delay, two when the value was cut; nothing per mouse move. To dig into nested values use
-- right-click -> Evaluate (expandable dap-ui float).

local M = {}

local function stopped_session()
  local s = require("dap").session()
  if s and s.stopped_thread_id and s.current_frame then
    return s
  end
end

-- True when (row, col), 0-based, is on a name: variable, field, package,
-- type. Keywords, operators and literals (`for`, `:=`, `0`) are not. The
-- tree-sitter node there decides; without a parser, the character must start
-- a name. Also used by debugging/menu.lua (right-click, <leader>de).
function M.is_name(bufnr, row, col)
  local ok, node = pcall(vim.treesitter.get_node, { bufnr = bufnr, pos = { row, col } })
  if ok and node then
    local t = node:type()
    return t:find("identifier", 1, true) ~= nil or t == "self" or t == "this"
  end
  local text = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ""
  return text:sub(col + 1, col + 1):match("[%a_]") ~= nil
end

-- True for a value Delve cut: exactly 256 bytes + "...". The exact length
-- keeps other adapters' own previews ("…", other lengths) out of it.
function M.is_cut(value)
  return type(value) == "string" and #value == 259 and value:sub(-3) == "..."
end

-- The full value of `expr` in the current frame: on_done(result), or
-- on_done(nil) when the adapter has no "clipboard" context or fails.
function M.full(session, expr, on_done)
  if not (session.capabilities or {}).supportsClipboardContext then
    on_done(nil)
    return
  end
  session:evaluate({ expression = expr, context = "clipboard" }, function(err, resp)
    vim.schedule(function()
      on_done(not err and resp and resp.result or nil)
    end)
  end)
end

local function expression(text, s, e)
  while s > 2 and text:sub(s - 1, s - 1) == "." and text:sub(s - 2, s - 2):match("[%w_]") do
    s = s - 2
    while s > 1 and text:sub(s - 1, s - 1):match("[%w_]") do
      s = s - 1
    end
  end
  return text:sub(s, e)
end

---@param bufnr integer
---@param line integer 1-based
---@param s integer word start column (1-based, byte)
---@param e integer word end column
---@param on_result fun(lines: string[]|nil) nil = adapter couldn't evaluate; fall back
---@return boolean handled false when no session is stopped (caller does LSP now)
function M.request(bufnr, line, s, e, on_result)
  local session = stopped_session()
  if not session or not M.is_name(bufnr, line - 1, s - 1) then
    return false -- not stopped, or a keyword/operator/literal: LSP hover
  end
  local text = vim.api.nvim_buf_get_lines(bufnr, line - 1, line, false)[1] or ""
  local expr = expression(text, s, e)
  local ft = vim.bo[bufnr].filetype
  local function render(resp)
    -- Same reading as the panel rows (debugging/values.lua), VS Code-style
    -- `expr = type value`: the type only when Delve's value carries it, an
    -- error shows its message, slices len/cap. Not cut: the float wraps,
    -- and the whole value is what a hover is for.
    local values = require("debugging.values")
    local typ = values.type_text(resp.type, 200, resp.result)
    local value = values.value_text(resp.type, resp.result, math.huge, (resp.variablesReference or 0) > 0)
    -- Values can span lines (strings, some adapters' structs).
    local lines = vim.split(expr .. " = " .. (typ ~= "" and (typ .. " ") or "") .. value, "\n", { plain = true })
    table.insert(lines, 1, "```" .. ft)
    table.insert(lines, "```")
    on_result(lines)
  end
  session:evaluate({ expression = expr, context = "hover" }, function(err, resp)
    vim.schedule(function()
      if err or not resp or not resp.result or resp.result == "" then
        on_result(nil)
        return
      end
      if not M.is_cut(resp.result) then
        render(resp)
        return
      end
      M.full(session, expr, function(full)
        render(vim.tbl_extend("force", resp, { result = full or resp.result }))
      end)
    end)
  end)
  return true
end

return M
