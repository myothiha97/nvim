-- K on a code line with inline debug values: show them in full in a float.
--
-- The inline values (nvim-dap-virtual-text, plugins/ui.lua) sit at the end of
-- the line and are cut to 60 cells, and on a long line they run past the
-- window edge. K on that line while stopped opens a float with every value on
-- the line in full, VS Code-style `name = type value`, one per variable. On a
-- line without inline values K says so; <leader>k is always the LSP hover.
-- With no stopped session K is the normal LSP hover (plugins/lsp.lua,
-- config/keymaps.lua).
--
-- How: the virtual-text `display_callback` calls M.record() with the
-- variable (kept as is, formatted only on K), keyed by buffer, row and name.
-- M.peek() reads the plugin's own extmarks on the cursor row to learn which
-- names are shown there right now, and takes their full text from that record. So the float never shows a
-- value that is not on screen, and a value missing from the record (should
-- not happen) falls back to the inline text itself.
--
-- The float closes when the cursor moves; K twice enters it (like LSP hover).
-- <C-e>/<C-y> scroll it from the code window (config/keymaps.lua,
-- LSP_DOC_FOCUS_IDS). K on a Variables / Watches row opens the same float
-- (debugging/copy.lua).
--
-- Cost: M.record() is one table write per inline value per render (on stop /
-- step / frame switch); formatting (M.full_text, M.pretty) runs only on K.
-- The record is cleared at every stop and at session end, so it never holds
-- more than one stop.
--
-- Layout: a value that fits the float stays on one line; a struct / map /
-- list that does not opens onto one field per line, indented (M.pretty).

local api = vim.api

local M = {}

M.FOCUS_ID = "debug_inline_values"
M.NO_VALUES = "No debug values on this line (<leader>k: LSP hover)"

local full = {} ---@type table<integer, table<integer, table<string, table>>> buf -> row -> name -> DAP variable

-- An anonymous struct type as the code writes it. Go qualifies each unexported
-- field with its full package path: `struct { app/internal/api.name string; … }`
-- -> `struct { name string; … }`. Embedded types (`sync.Mutex`) have no field
-- name in front and stay as they are.
local function short_fields(typ)
  typ = typ:gsub("(struct { )[^%s;{}]*%.([%w_]+ [^}])", "%1%2")
  return (typ:gsub("(; )[^%s;{}]*%.([%w_]+ [^}])", "%1%2"))
end

-- `name = type value` with nothing cut (same reading as debugging/hover.lua).
-- Also used by K in the Variables / Watches panels (debugging/copy.lua).
function M.full_text(variable)
  local values = require("debugging.values")
  local typ = short_fields(values.type_text(variable.type, math.huge, variable.value))
  local value = values.value_text(variable.type, variable.value, math.huge, (variable.variablesReference or 0) > 0)
  return variable.name .. " = " .. (typ ~= "" and (typ .. " ") or "") .. value
end

-- Text size of the float: it fits its content, up to these limits (and the
-- screen). 100 cells is about the longest line that still reads comfortably.
local MAX_WIDTH = 100
local MAX_HEIGHT = 30
local MAX_PRETTY = 20000 -- bytes; measured ~4 ms at that size, 0.04 ms for a typical struct

local CLOSER = { ["{"] = "}", ["["] = "]", ["("] = ")" }
local QUOTE = { ['"'] = true, ["'"] = true, ["`"] = true }

-- Parse a value into items split at the commas of the bracket that holds
-- them. An item is a list of tokens: text, or a group { open, close, items,
-- closed }. Quoted strings are opaque. `closer` nil = the top level, which is
-- one item (its commas, as in `len:3, cap:3 [...]`, are not split).
local function parse(s, i, closer)
  local items, item, buf = {}, {}, {}
  local function flush()
    if #buf > 0 then
      item[#item + 1] = table.concat(buf)
      buf = {}
    end
  end
  while i <= #s do
    local ch = s:sub(i, i)
    if QUOTE[ch] then
      local j = i + 1
      while j <= #s and s:sub(j, j) ~= ch do
        j = j + (s:sub(j, j) == "\\" and 2 or 1)
      end
      buf[#buf + 1] = s:sub(i, j)
      i = j + 1
    elseif CLOSER[ch] then
      flush()
      local group = { open = ch, close = CLOSER[ch] }
      group.items, i, group.closed = parse(s, i + 1, CLOSER[ch])
      item[#item + 1] = group
    elseif closer and ch == closer then
      flush()
      items[#items + 1] = #item > 0 and item or nil
      return items, i + 1, true
    elseif closer and ch == "," then
      -- Delve's nested slices read `[]T len: 2, cap: 2, [...]`: one field.
      local keep = table.concat(buf):match("len: %d+$") and s:match("^, cap: %d+, ", i)
      if keep then
        buf[#buf + 1] = keep
        i = i + #keep
      else
        flush()
        items[#items + 1] = item
        item = {}
        i = i + (s:sub(i + 1, i + 1) == " " and 2 or 1)
      end
    else
      buf[#buf + 1] = ch
      i = i + 1
    end
  end
  flush()
  items[#items + 1] = #item > 0 and item or nil
  return items, i, false -- unclosed: a value the adapter cut
end

local width_of = vim.fn.strdisplaywidth

local function flat(item)
  local out = {}
  for _, t in ipairs(item) do
    if type(t) == "string" then
      out[#out + 1] = t
    else
      local parts = {}
      for _, it in ipairs(t.items) do
        parts[#parts + 1] = flat(it)
      end
      out[#out + 1] = t.open .. table.concat(parts, ", ") .. (t.closed and t.close or "")
    end
  end
  return table.concat(out)
end

-- True when no element holds a group: a list of plain values.
local function all_text(items)
  for _, it in ipairs(items) do
    for _, t in ipairs(it) do
      if type(t) ~= "string" then
        return false
      end
    end
  end
  return true
end

-- Lines for `item` at `indent`: on one line when it fits, else every group
-- that does not fit opens onto one field per line (prettier-style).
local function layout(item, indent, suffix, lines, width)
  local pad = string.rep(" ", indent)
  local one = flat(item)
  if indent + width_of(one) + #suffix <= width then
    lines[#lines + 1] = pad .. one .. suffix
    return
  end
  local cur = pad
  for k, t in ipairs(item) do
    if type(t) == "string" then
      cur = cur .. t
    else
      local g = flat({ t })
      local tail = k == #item and suffix or ""
      if #t.items == 0 or width_of(cur) + width_of(g) + #tail <= width then
        cur = cur .. g
      elseif all_text(t.items) then
        -- Plain elements (numbers, short strings): fill each line, as gofmt
        -- does for a long literal list, instead of one element per line.
        lines[#lines + 1] = cur .. t.open
        local row, inner = nil, pad .. "  "
        for j, it in ipairs(t.items) do
          local cell = flat(it) .. (j < #t.items and "," or "")
          if row and width_of(row) + 1 + width_of(cell) <= width then
            row = row .. " " .. cell
          else
            lines[#lines + 1] = row
            row = inner .. cell
          end
        end
        lines[#lines + 1] = row
        cur = pad .. (t.closed and t.close or "")
      else
        lines[#lines + 1] = cur .. t.open
        for j, it in ipairs(t.items) do
          layout(it, indent + 2, j < #t.items and "," or "", lines, width)
        end
        cur = pad .. (t.closed and t.close or "")
      end
    end
  end
  if vim.trim(cur) ~= "" or suffix ~= "" then
    lines[#lines + 1] = cur .. suffix
  end
end

-- `text` (one value line) laid out for the float. Strings are never broken;
-- a string wider than the float wraps there.
---@param width? integer text width (default MAX_WIDTH)
function M.pretty(text, width)
  width = width or MAX_WIDTH
  -- Parsing walks the text a character at a time; past this size (a huge
  -- string or slice) the float shows the value as it is, wrapped.
  if #text > MAX_PRETTY then
    return { text }
  end
  local items = parse(text, 1, nil)
  local lines = {}
  if items[1] then
    layout(items[1], 0, "", lines, width)
  end
  return #lines > 0 and lines or { text }
end

-- Size and place a new float on the whole screen. open_floating_preview limits a
-- cursor float to the window it is opened from, which in the 46-cell sidebar
-- wraps every struct and leaves only the panel's height.
local function fit_to_screen(win, blocks, max_width)
  local width = 1
  for _, block in ipairs(blocks) do
    for _, line in ipairs(block) do
      width = math.max(width, width_of(line))
    end
  end
  -- The left gutter config/keymaps.lua adds is for wrapped lines only.
  local gutter = width > max_width and tonumber(vim.wo[win].foldcolumn) or 0
  vim.wo[win].foldcolumn = tostring(gutter)
  width = math.min(width, max_width) + gutter

  local pos = api.nvim_win_get_cursor(0)
  local cursor = vim.fn.screenpos(0, pos[1], pos[2] + 1)
  local above = cursor.row - 1 - 2 -- rows over the cursor line, minus the border
  local below = vim.o.lines - vim.o.cmdheight - 1 - cursor.row - 2 -- 1: statusline
  local config = {
    relative = "editor",
    anchor = "NW",
    width = width,
    height = 1,
    row = cursor.row,
    col = math.max(0, math.min(cursor.col - 1, vim.o.columns - width - 2)),
  }
  api.nvim_win_set_config(win, config) -- the width first: it decides the height
  local height = math.min(MAX_HEIGHT, api.nvim_win_text_height(win, {}).all)
  local under = height <= below or below >= above
  config.height = math.max(1, math.min(height, under and below or above))
  if not under then
    config.row = cursor.row - 1 - config.height - 2
  end
  api.nvim_win_set_config(win, config)
end

-- The float: each value laid out by M.pretty, in a fenced `ft` block so it
-- gets the code's syntax colours. Closes when the cursor moves; K twice
-- enters it, q or <Esc> closes it (LSP hover style).
function M.show(texts, ft)
  -- Screen width minus the border (2) and the wrap gutter (3).
  local width = math.max(20, math.min(MAX_WIDTH, vim.o.columns - 5))
  local blocks, tall = {}, false
  for _, text in ipairs(texts) do
    local block = {}
    for _, line in ipairs(vim.split(text, "\n", { plain = true })) do
      vim.list_extend(block, M.pretty(line, width))
    end
    blocks[#blocks + 1] = block
    tall = tall or #block > 1
  end
  -- Several values, one of them over several lines: a blank line between
  -- values, so each reads as its own block.
  local md = { "```" .. (ft or "") }
  for i, block in ipairs(blocks) do
    if i > 1 and tall then
      md[#md + 1] = ""
    end
    vim.list_extend(md, block)
  end
  md[#md + 1] = "```"
  local open = vim.b.lsp_floating_preview
  local _, win = vim.lsp.util.open_floating_preview(md, "markdown", {
    border = "rounded",
    max_width = width,
    max_height = MAX_HEIGHT,
    focus_id = M.FOCUS_ID,
  })
  -- A second K enters the float that is already open: leave that one in place.
  if win and win ~= open and api.nvim_win_is_valid(win) then
    fit_to_screen(win, blocks, width)
  end
end

---@param variable table DAP variable passed to display_callback
---@param buf integer
---@param node TSNode the name the value is shown for
function M.record(variable, buf, node)
  local row = node:start()
  full[buf] = full[buf] or {}
  full[buf][row] = full[buf][row] or {}
  full[buf][row][variable.name] = variable -- formatted only on K
end

function M.reset()
  full = {}
end

-- Lines for the float on buffer row `row` (0-based), or nil when no inline
-- value is shown there. Second result: the lines whose value Delve cut
-- (debugging/hover.lua M.is_cut), { [line index] = variable }.
function M.lines(buf, row)
  local ns = api.nvim_get_namespaces()["nvim-dap-virtual-text"]
  if not ns then
    return nil
  end
  local marks = api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, { details = true })
  local recorded = full[buf] and full[buf][row] or {}
  local out, seen, cut = {}, {}, {}
  for _, mark in ipairs(marks) do
    for _, chunk in ipairs(mark[4].virt_text or {}) do
      -- Inline text is `name: value` plus ", " between values on one line;
      -- the plugin's error / info marks (exception message) have no name.
      local text = vim.trim(chunk[1]):gsub(",$", "")
      local name = text:match("^([^%s:]+): ")
      local variable = name and recorded[name]
      local line = variable and M.full_text(variable) or text
      if line ~= "" and not seen[line] then
        seen[line] = true
        out[#out + 1] = line
        if variable and variable.evaluateName and require("debugging.hover").is_cut(variable.value) then
          cut[#out] = variable
        end
      end
    end
  end
  if #out == 0 then
    return nil
  end
  return out, cut
end

-- K on a code line. Returns false when no session is stopped, so the caller
-- does the LSP hover. While stopped, a line without inline values says so
-- (Myo, 2026-12-16) instead of falling back to LSP: <leader>k is the LSP
-- hover there.
function M.peek()
  local s = require("dap").session()
  if not (s and s.stopped_thread_id) then
    return false
  end
  local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
  local cursor = api.nvim_win_get_cursor(0)
  local lines, cut = M.lines(buf, cursor[1] - 1)
  if not lines then
    vim.notify(M.NO_VALUES, vim.log.levels.INFO)
    return true
  end
  -- Values Delve cut are fetched in full first (one request each, usually
  -- none); the float opens only if the cursor is still where K was pressed.
  local pending = vim.tbl_count(cut)
  local function done()
    pending = pending - 1
    if pending > 0 then
      return
    end
    if api.nvim_get_current_win() == win and api.nvim_win_get_buf(win) == buf then
      local now = api.nvim_win_get_cursor(win)
      if now[1] == cursor[1] and now[2] == cursor[2] then
        M.show(lines, vim.bo[buf].filetype)
      end
    end
  end
  if pending == 0 then
    M.show(lines, vim.bo[buf].filetype)
    return true
  end
  for i, variable in pairs(cut) do
    require("debugging.hover").full(s, variable.evaluateName, function(value)
      if value then
        lines[i] = M.full_text(vim.tbl_extend("force", variable, { value = value }))
      end
      done()
    end)
  end
  return true
end

-- K in a code window: while stopped, the line's inline values (or a message
-- that it has none); otherwise `fallback` (the LSP hover). Loads nothing when
-- nvim-dap is not loaded yet.
function M.hover_or(fallback)
  if package.loaded["dap"] and M.peek() then
    return
  end
  return fallback()
end

return M
