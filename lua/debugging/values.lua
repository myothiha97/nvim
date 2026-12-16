-- How a variable reads in the debug panels (Variables, Watches, Evaluate,
-- hover) and inline, modelled on VS Code: `name = type value`, one line per
-- variable, the value cut with "…" to the panel width.
--
--   buf = bytes.Buffer {buf: []uint8 len: 0, cap: 0, [], off: 0, lastRead: 0}
--   n = 8
--
-- The type is shown only when Delve's value starts with it (compound values,
-- nil pointers, interfaces): Delve prints `n = 8`, not `int 8`, and so does
-- VS Code. It is split off so it can be dimmed (DapUIType), and Delve's noise
-- is dropped: unsigned integers lose ` = 0x…` (decimal, as VS Code shows),
-- channels read `len:3, cap:8`, an error reads as its message. The children
-- (expand) still hold every detail, and a cut value opens in full with
-- double-click / <CR> (debugging/variables.lua).
--
-- Until 2026-12-15 rows were GoLand-style `name = {type} value` with a cut
-- struct collapsed to `{…}`: the type in braces on every row and no preview.
--
-- Pure string functions: no state, no requests. Called once per rendered
-- variable when a panel re-renders (on stop / expand), never on keystrokes.
-- Non-Go adapters pass through unchanged: their values don't start with
-- their type, so nothing is stripped and no type is shown.

local M = {}

-- The concrete type of an interface type, or nil:
-- `context.Context(*context.timerCtx)` -> `*context.timerCtx`. Only
-- `Name(Concrete)`: a func type such as `func(int) string` has a space or a
-- second paren and is left alone.
function M.concrete_type(t)
  return t and t:match("^[%w_%./]+%((%*?[%w_%./%[%]{}]+)%)$")
end

-- Value text without the repeated type and Delve's noise.
function M.summary(t, value)
  value = value or ""
  if t and t ~= "" then
    -- Interfaces: Delve's type is `iface(*concrete)` and so is the value's
    -- prefix, followed by ` *{…}` for a pointer; drop both.
    if value:sub(1, #t + 1) == t .. " " then
      value = value:sub(#t + 2)
    elseif value:sub(1, #t + 1) == t .. "(" and not t:match("^[%w_%./]+%(") then
      -- Delve's built-in formats put the readable form in parens, then the
      -- raw struct: `time.Time(2026-11-26T18:59:51Z, +124590){wall: …}`.
      -- Keep the readable part; the fields are one expand away.
      local rest = value:sub(#t + 2)
      value = rest:match("^(.-)%){") or rest:match("^(.*)%)$") or value
    end
    local iface = t:match("^[%w_%./]+%(") and t
    if iface and value:sub(1, 2) == "*{" then
      value = value:sub(2)
    end
    -- Unsigned integers: `8 = 0x8` -> `8`.
    if t:match("^uint%d*$") or t == "uintptr" then
      value = value:gsub("^(%d+) = 0x%x+$", "%1")
    end
    -- Channels: Delve prints `len/cap`.
    if M.is_chan(t) then
      local len, cap = value:match("^(%d+)/(%d+)$")
      if len then
        value = ("len:%s, cap:%s"):format(len, cap)
      end
    end
  end
  -- Delve ends map previews with a stray separator: `["a": 1, "b": 2, ]`.
  value = value:gsub(", %]$", "]")
  -- Newlines would break the one-line row (multi-line strings are escaped by
  -- Delve already; other adapters may not).
  return (value:gsub("%s*\n%s*", " "))
end

-- Cut `text` to `width` display cells, ending in "…" when cut.
function M.fit(text, width)
  -- Fits first: with the width check first, a 1-cell column (single-digit
  -- goroutine ids in Call Stack) turned every "7" into "…".
  if vim.fn.strdisplaywidth(text) <= width then
    return text, false
  end
  if width <= 1 then
    return "…", true
  end
  local out = vim.fn.strcharpart(text, 0, width - 1)
  while vim.fn.strdisplaywidth(out) > width - 1 do
    out = vim.fn.strcharpart(out, 0, vim.fn.strchars(out) - 1)
  end
  return out .. "…", true
end

-- True when Delve's value starts with its type (`*main.Server {…}`,
-- `chan int 0/0`, `error(*errors.errorString) *{…}`, `time.Time(…)`): only
-- then is the type shown on the row. Scalars and strings never carry it.
function M.has_type(t, value)
  if not t or t == "" or not value then
    return false
  end
  local next_char = value:sub(#t + 1, #t + 1)
  return value:sub(1, #t) == t and (next_char == " " or next_char == "(")
end

-- The value part of a row, for `width` cells.
--   * scalars and strings: the value, cut with "…" if needed
--   * errors: the message (`{s: "boom"}` / `{msg: "boom", …}` -> "boom")
--   * slices / arrays: `len:3, cap:3 [1, 2, 3]`, cut with "…"
--   * channels: `len:3, cap:8`
--   * structs, maps, pointers, interfaces: a preview of the fields, cut with
--     "…" (VS Code). Expand for the full fields.
---@return string text, boolean cut
function M.value_text(t, value, width, expandable)
  local v = M.summary(t, value)
  if not expandable or M.is_chan(t) then
    return M.fit(v, width)
  end
  if t and t:match("^error%(") then
    local msg = v:match('^{s: (".-")}$') or v:match('^{msg: (".-")[,}]')
    if msg then
      return M.fit(msg, width)
    end
  end
  local loaded, rest = v:match("^(%(loaded %d+/%d+%) )(.*)$")
  rest = rest or v
  local len, cap, elems = rest:match("^len: (%d+), cap: (%d+), (.*)$")
  if len then
    return M.fit((loaded or "") .. ("len:%s, cap:%s %s"):format(len, cap, elems), width)
  end
  return M.fit(v, width)
end

-- Type label for a row, at most `max` cells, or "" when `value` doesn't carry
-- the type (M.has_type; pass no value to always get it). An interface first
-- (`error(*errors.errorString)`, as Delve and VS Code write it) drops its
-- interface name when it doesn't fit (`*errors.errorString`), then is cut.
function M.type_text(t, max, value)
  if value ~= nil and not M.has_type(t, value) then
    return ""
  end
  if not t or t == "" then
    return ""
  end
  local label = t
  if vim.fn.strdisplaywidth(label) > max then
    label = M.concrete_type(t) or label
  end
  return M.fit(label, math.max(max, 4))
end

-- Highlight group for a row's value, by what it is, so a row scans like code:
-- strings and numbers in the editor's own syntax colours (DebugValueString /
-- DebugValueNumber, linked in debugging/highlights.lua), nil dimmed, anything
-- compound in the plain value colour.
function M.value_group(t, text)
  if text == "nil" then
    return "DebugValueNil"
  end
  if text:match('^"') then
    return "DebugValueString"
  end
  if text == "true" or text == "false" or text:match("^%-?[%d.]+[%deE+%-]*$") then
    return "DebugValueNumber"
  end
  return "DapUIValue"
end

-- The level to skip when a variable is expanded, or nil. Delve puts a
-- pointer's target in one unnamed child (`srv` -> `` -> fields) and an
-- interface's value in one `data` child (`err` -> `data` -> `` -> `s`);
-- GoLand opens straight to the fields. Only a single child that has children
-- itself is skipped, so a pointer to a scalar still shows its value row.
function M.unwrap(parent_type, children)
  if not parent_type or #children ~= 1 or children[1].variablesReference == 0 then
    return nil
  end
  local child = children[1]
  if child.name == "" and parent_type:sub(1, 1) == "*" then
    return child
  end
  if child.name == "data" and parent_type:match("^[%w_%./]+%(") then
    return child
  end
  return nil
end

function M.is_chan(t)
  return t ~= nil and (t:match("^chan[ <]") ~= nil or t:match("^<%-chan ") ~= nil)
end

-- Details hidden by default (Myo, 2026-11-29), shown again with <leader>dH
-- (M.toggle_details) until Neovim restarts:
--   * rows Delve can't read: `~r0 = (unreadable could not find loclist …)`,
--     the unnamed return value before the function returns (GoLand: "Show
--     unreadable variables")
--   * scopes with no variables: an empty `Globals (package main):` header
--   * a channel's runtime bookkeeping (Go's hchan). An expanded channel keeps
--     what answers "what is in it, who is waiting": qcount (len), dataqsiz
--     (cap), closed, buf, recvq, sendq.
M.show_details = false

M.CHAN_INTERNALS = {
  elemsize = true,
  elemtype = true,
  sendx = true,
  recvx = true,
  lock = true,
  timer = true,
  bubble = true,
}

-- True when `variable` (a child of a value of type `parent_type`, or of a
-- scope when nil) is one of the details above.
function M.is_detail(parent_type, variable)
  if (variable.value or ""):match("^%(unreadable") then
    return true
  end
  return M.is_chan(parent_type) and M.CHAN_INTERNALS[variable.name] == true
end

function M.toggle_details()
  M.show_details = not M.show_details
  vim.notify(M.show_details and "Debug details shown" or "Debug details hidden", vim.log.levels.INFO)
  if package.loaded["dapui"] then
    require("dapui").update_render({}) -- re-renders every panel
  end
end

return M
