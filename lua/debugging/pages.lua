-- All items (VS Code's paged rows, as a separate viewer): `p` on a slice,
-- array or map row in Variables or Watches opens every item in a float,
-- 100 per page, `>` / `<` for the next / previous page, q or <Esc> to close.
-- The panels are unchanged: they still show the first 64 items (Delve's
-- maxArrayValues). Chosen over paging inside the panels, which would touch
-- variables.lua, copy.lua's row lookup and tree_keys.lua (Myo, 2026-12-16).
--
-- The row's variable is found with copy.lua's lookup (the one `y` and `K`
-- use), then each page is one DAP request:
--   variables { variablesReference, filter = "indexed", start, count }
-- Delve reslices the value for it (service/dap/server.go maybeLoadResliced).
-- A map page is `count` entries; an entry whose key and value are both
-- compound comes as two rows, `[key i]` and `[val i]`, as in the panel.
-- A pointer or interface row is opened through to its slice, as the panels
-- do (values.unwrap).
--
-- Read-only, and only while stopped: Delve's variable handles expire when
-- the program runs, so the float closes on any step / continue / new stop /
-- session end. Those dap listeners are added when the float opens and
-- removed when it closes.
--
-- Cost: only on `p` and the page keys; no autocmds besides the float's own
-- WinClosed. Each page request also refreshes nvim-dap-virtual-text (it
-- listens to every `variables` reply), as `y` and `K` already do.

local M = {}
local api = vim.api

M.PAGE = 100
-- Request + render time of the last page in ms, for the E2E budget check.
M.last = nil

local ID = "debugging_pages"
local NS = api.nvim_create_namespace(ID)

-- Requests and events after which the handles are gone.
local CLOSE_ON = {
  before = {
    "continue", "next", "stepIn", "stepOut", "stepBack", "reverseContinue",
    "disconnect", "terminate", "restart", "event_continued", "event_stopped",
  },
  after = { "event_terminated", "event_exited" },
}

local view -- { win, buf, session, ref, total, start, label }

local function listen(fn)
  local listeners = require("dap").listeners
  for when, names in pairs(CLOSE_ON) do
    for _, name in ipairs(names) do
      listeners[when][name][ID] = fn
    end
  end
end

function M.close()
  local v = view
  view = nil
  listen(nil)
  if v and api.nvim_win_is_valid(v.win) then
    api.nvim_win_close(v.win, true)
  end
end

-- ` name  [100–199] of 200 `; a long name (a map entry's expression) is cut to fit the float.
local function title(v)
  local last = math.min(v.start + M.PAGE, v.total) - 1
  local range = ("  [%d–%d] of %d "):format(v.start, last, v.total)
  local room = api.nvim_win_get_width(v.win) - vim.fn.strdisplaywidth(range) - 4
  return " " .. require("debugging.values").fit(v.label, math.max(room, 4)) .. range
end

local function render(v, vars)
  local values = require("debugging.values")
  local width = api.nvim_win_get_width(v.win)
  local lines, hl = {}, {}
  for i, var in ipairs(vars) do
    local typ = values.type_text(var.type, 30, var.value)
    local head = var.name .. " = " .. (typ ~= "" and (typ .. " ") or "")
    local room = math.max(10, width - vim.fn.strdisplaywidth(head))
    local text = values.value_text(var.type, var.value, room, (var.variablesReference or 0) > 0)
    lines[i] = head .. text
    hl[i] = { #var.name, typ ~= "" and #typ or 0, #head, values.value_group(var.type, text) }
  end
  if #lines == 0 then
    lines[1] = "(no items)"
  end
  vim.bo[v.buf].modifiable = true
  api.nvim_buf_set_lines(v.buf, 0, -1, false, lines)
  vim.bo[v.buf].modifiable = false
  api.nvim_buf_clear_namespace(v.buf, NS, 0, -1)
  for i, h in ipairs(hl) do
    local name_len, typ_len, value_col, group = unpack(h)
    api.nvim_buf_set_extmark(v.buf, NS, i - 1, 0, { end_col = name_len, hl_group = "DapUIVariable" })
    if typ_len > 0 then
      local col = name_len + 3
      api.nvim_buf_set_extmark(v.buf, NS, i - 1, col, { end_col = col + typ_len, hl_group = "DapUIType" })
    end
    api.nvim_buf_set_extmark(v.buf, NS, i - 1, value_col, { end_col = #lines[i], hl_group = group })
  end
  api.nvim_win_set_config(v.win, { title = title(v), title_pos = "center" })
  api.nvim_win_set_cursor(v.win, { 1, 0 })
end

local function load(start)
  local v = view
  local t0 = vim.uv.hrtime()
  local args = { variablesReference = v.ref, filter = "indexed", start = start, count = math.min(M.PAGE, v.total - start) }
  v.session:request("variables", args, function(err, res)
    vim.schedule(function()
      if view ~= v or not api.nvim_win_is_valid(v.win) then
        return -- closed or replaced meanwhile
      end
      if err then
        vim.notify("All Items: " .. (err.message or tostring(err)), vim.log.levels.WARN)
        return
      end
      local t1 = vim.uv.hrtime()
      v.start = start
      render(v, res and res.variables or {})
      M.last = { request = (t1 - t0) / 1e6, render = (vim.uv.hrtime() - t1) / 1e6 }
    end)
  end)
end

local function page(dir)
  local v = view
  if not v then
    return
  end
  local start = v.start + dir * M.PAGE
  if start < 0 then
    vim.notify("First page", vim.log.levels.INFO)
  elseif start >= v.total then
    vim.notify("Last page", vim.log.levels.INFO)
  else
    load(start)
  end
end

local function show(session, label, ref, total)
  M.close()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modifiable = false
  local width = math.max(20, math.min(100, vim.o.columns - 8))
  local height = math.max(3, math.min(M.PAGE, vim.o.lines - 8))
  local win = api.nvim_open_win(buf, true, {
    relative = "editor",
    row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - width) / 2)),
    width = width,
    height = height,
    border = "rounded",
    title = " " .. require("debugging.values").fit(label, width - 4) .. " ",
    title_pos = "center",
    footer = " > next  < prev  q close ",
    footer_pos = "center",
  })
  vim.wo[win].wrap = false
  view = { win = win, buf = buf, session = session, ref = ref, total = total, start = 0, label = label }

  local map = function(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, desc = desc })
  end
  map(">", function() page(1) end, "Next page")
  map("<", function() page(-1) end, "Previous page")
  map("q", M.close, "Close")
  map("<Esc>", M.close, "Close")
  api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function()
      if view and view.win == win then
        view = nil
        listen(nil)
      end
    end,
  })
  listen(function()
    vim.schedule(M.close)
  end)
  load(0)
end

-- The row's items: its own variablesReference when it is a slice, array or
-- map, else (pointer, interface) the one child the panels open it through.
local function target(session, variable, done)
  local ref, n = variable.variablesReference or 0, variable.indexedVariables or 0
  if n > 0 or ref == 0 then
    return done(ref, n)
  end
  session:request("variables", { variablesReference = ref }, function(err, res)
    vim.schedule(function()
      local inner = not err and res and require("debugging.values").unwrap(variable.type, res.variables or {})
      done(inner and inner.variablesReference or 0, inner and inner.indexedVariables or 0)
    end)
  end)
end

function M.open()
  require("debugging.copy").resolve("All Items", function(_, label, variable)
    local session = require("dap").session()
    if not session then
      return
    end
    local name = type(variable.evaluateName) == "string" and variable.evaluateName ~= "" and variable.evaluateName or label
    target(session, variable, function(ref, total)
      if total > 0 then
        show(session, name, ref, total)
      elseif (variable.type or ""):match("^%[") or (variable.type or ""):match("^map%[") then
        vim.notify(name .. " is empty", vim.log.levels.INFO)
      else
        vim.notify("No items to page here: not a slice, array or map", vim.log.levels.INFO)
      end
    end)
  end, "No items to page here")
end

return M
