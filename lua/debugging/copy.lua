-- Copy Value (VS Code / JetBrains): `y` or right-click -> Copy Value on a row
-- of the Variables or Watches panel puts that value in the clipboard.
--
-- The value comes from the adapter, not from the panel text: the row's
-- variable is looked up again with DAP requests, and when the adapter
-- supports it (debugpy, js-debug, Delve) its full value is fetched with an
-- `evaluate` in the "clipboard" context, as VS Code does. That gives the
-- whole string or struct instead of the shortened form a panel shows.
--
-- Finding the row's variable: dap-ui gives no public way to ask which variable
-- a line shows, so this reads its rendering: the name is the text it
-- highlights as DapUIVariable, the parent is the nearest row above that is
-- indented less, the root is a DapUIScope row (Variables) or a watch
-- header (DapUIWatchesValue / DapUIWatchesError).
-- !! Depends on those dap-ui highlight groups and `dapui.render.canvas`
-- `.namespace` (README "Upstream internals"). If dap-ui changes them, `y`
-- reports "Nothing to copy here" and nothing else is affected.
--
-- Inspect: `K` on the same rows shows that full value in a float, VS Code
-- `name = type value` with the code's syntax colours (debugging/inline.lua
-- draws it, the same float as <leader>k on a code line with inline values).
--
-- Copy Stack (JetBrains): `y` or right-click in the Call Stack panel copies
-- the stopped thread's frames as text, one "function  file:line" per line,
-- runtime frames included (one DAP stackTrace request).
--
-- Cost: runs only on `y` / `K` / the menu entry; a few DAP requests each.

local M = {}
local api = vim.api

local ROOTS = { DapUIScope = "scope", DapUIWatchesValue = "watch", DapUIWatchesError = "watch" }

-- hl group -> { col, text } for the marks that start on `row` (0-based).
local function marks(buf, ns, row)
  local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
  local out = {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, { details = true })) do
    local d = m[4]
    if d.hl_group and d.end_col and not out[d.hl_group] then -- first (leftmost) per group
      out[d.hl_group] = { col = m[3], text = line:sub(m[3] + 1, d.end_col) }
    end
  end
  return out
end

-- The row's path: { root = "scope"|"watch", scope = name | index = n, names = {...} }
local function row_path(buf, row)
  local ok, canvas = pcall(require, "dapui.render.canvas")
  if not ok or not canvas.namespace then
    return nil
  end
  local ns = canvas.namespace

  -- A long value spans several lines: climb to the row that has the name.
  local m = marks(buf, ns, row)
  while row > 0 and not m.DapUIVariable and not m.DapUIScope and not m.DapUIWatchesValue and not m.DapUIWatchesError do
    row = row - 1
    m = marks(buf, ns, row)
  end

  -- Depth = where the row's expand icon starts (dap-ui indents one step per
  -- level); the name column itself shifts with the icon's byte width.
  local names, depth = {}, math.huge
  for r = row, 0, -1 do
    m = r == row and m or marks(buf, ns, r)
    local var = m.DapUIVariable
    local d = var and (m.DapUIDecoration and m.DapUIDecoration.col or var.col)
    if var and d < depth then
      table.insert(names, 1, var.text)
      depth = d
    else
      for group, kind in pairs(ROOTS) do
        if m[group] and (kind == "scope" or m[group].col == 0) then
          if kind == "scope" then
            return { root = "scope", scope = m[group].text, names = names }
          end
          local index = 0 -- watch headers from the top down to this row
          for h = 0, r do
            local hm = marks(buf, ns, h)
            if
              (hm.DapUIWatchesValue and hm.DapUIWatchesValue.col == 0)
              or (hm.DapUIWatchesError and hm.DapUIWatchesError.col == 0)
            then
              index = index + 1
            end
          end
          return { root = "watch", index = index, names = names }
        end
      end
    end
  end
end

local function request(session, command, args)
  local err, result = session:request(command, args) -- coroutine form (:h dap-session:request())
  if err then
    error(err.message or tostring(err), 0)
  end
  return result
end

-- The panels open a pointer or interface straight on its fields
-- (debugging/variables.lua), so the row path skips Delve's unnamed / `data`
-- level; skip it here too (values.unwrap, the same rule).
local function find(session, ref, name, parent_type)
  for _ = 1, 4 do
    local vars = request(session, "variables", { variablesReference = ref }).variables or {}
    for _, v in ipairs(vars) do
      if v.name == name then
        return v
      end
    end
    local inner = require("debugging.values").unwrap(parent_type, vars)
    if not inner then
      break
    end
    ref, parent_type = inner.variablesReference, inner.type
  end
  error("'" .. name .. "' is no longer in scope", 0)
end

local function put(value, label)
  vim.fn.setreg('"', value)
  if vim.fn.has("clipboard") == 1 then
    vim.fn.setreg("+", value) -- system clipboard (pbcopy on macOS)
  end
  local lines = select(2, value:gsub("\n", "")) + 1
  vim.notify(("Copied %s%s"):format(label, lines > 1 and (" (" .. lines .. " lines)") or ""), vim.log.levels.INFO)
end

-- The cursor row's variable, fetched again from the adapter, in full: calls
-- on_done(value, label, variable) on the main loop. `variable` is the DAP
-- variable (name, type, variablesReference), or for a watch header
-- { name = expression, type = evaluate's type }. `what` prefixes the messages;
-- `empty` replaces "Nothing to … here" on a row without a value.
local function resolve(what, on_done, empty)
  local session = package.loaded["dap"] and require("dap").session()
  local path = session and row_path(api.nvim_get_current_buf(), vim.fn.line(".") - 1)
  if not path or (path.root == "scope" and #path.names == 0) then
    vim.notify(empty or ("Nothing to " .. what:lower() .. " here"), vim.log.levels.INFO)
    return
  end
  local frame_id = session.current_frame and session.current_frame.id
  local clipboard = (session.capabilities or {}).supportsClipboardContext

  coroutine.wrap(function()
    local ok, err = pcall(function()
      local ref, expr, parent_type
      if path.root == "scope" then
        -- The frame's scopes as nvim-dap already holds them (`frame.scopes`,
        -- an nvim-dap internal), so no `scopes` request: dap-ui redraws
        -- Variables, Watches and Call Stack on every scopes reply, and that
        -- redraw closed the K float as soon as it opened. Requested only when
        -- missing (then K's float may close; `y` is unaffected).
        local scopes = session.current_frame and session.current_frame.scopes
        if type(scopes) ~= "table" or #scopes == 0 then
          scopes = request(session, "scopes", { frameId = frame_id }).scopes or {}
        end
        for _, s in ipairs(scopes) do
          if s.name == path.scope then
            ref = s.variablesReference
          end
        end
        if not ref then
          error("scope '" .. path.scope .. "' not found", 0)
        end
      else
        local watch = require("dapui").elements.watches.get()[path.index]
        if not watch then
          error("watch not found", 0)
        end
        expr = watch.expression
        if #path.names > 0 then
          local res = request(session, "evaluate", { expression = expr, frameId = frame_id, context = "watch" })
          ref, parent_type = res.variablesReference, res.type
        end
      end

      local value, label, variable = nil, expr, nil
      for i, name in ipairs(path.names) do
        local v = find(session, ref, name, parent_type)
        if i == #path.names then
          value, label, expr, variable = v.value, name, v.evaluateName, v
        else
          ref, parent_type = v.variablesReference, v.type
        end
      end
      if expr then
        local ctx = clipboard and "clipboard" or (value == nil and "watch" or nil)
        if ctx then
          local got, res = pcall(request, session, "evaluate", { expression = expr, frameId = frame_id, context = ctx })
          if got and res.result then
            value = res.result
            variable = variable
              or {
                name = expr,
                type = res.type,
                variablesReference = res.variablesReference or 0,
                indexedVariables = res.indexedVariables,
              }
          end
        end
      end
      if value == nil then
        error("no value", 0)
      end
      vim.schedule(function()
        on_done(value, label or "value", variable or { name = label or "value" })
      end)
    end)
    if not ok then
      vim.schedule(function()
        vim.notify(what .. ": " .. tostring(err), vim.log.levels.WARN)
      end)
    end
  end)()
end

-- Also used by debugging/pages.lua (`p`, All Items).
M.resolve = resolve

function M.copy()
  resolve("Copy Value", put)
end

-- K: the row's full value in a float, `name = type value` with the code's
-- syntax colours (the same float as <leader>k on a code line, debugging/inline.lua).
-- The language comes from the stopped frame's file.
function M.inspect()
  local session = require("dap").session()
  local frame = session and session.current_frame
  local path = frame and frame.source and frame.source.path
  local ft = path and vim.filetype.match({ filename = path }) or ""
  resolve("Inspect", function(value, _, variable)
    local inline = require("debugging.inline")
    inline.show({ inline.full_text(vim.tbl_extend("force", variable, { value = value })) }, ft)
  end, "No value to show on this row")
end

-- Copy as Expression (VS Code): `Y` on a row of Variables or Watches copies an
-- expression for it, e.g. `u.Tags[0]` or `u.Meta["a"]`, ready for Watch /
-- Evaluate / code. It is the adapter's `evaluateName` (Delve, debugpy and
-- js-debug send one), found with the same lookup as `y` / K. Without one, the
-- row path is joined (`[i]` rows attach directly, others with a dot), which
-- can be wrong for map keys. A watch header copies its own expression.
local function joined(path)
  local expr
  if path.root == "watch" then
    local watch = require("dapui").elements.watches.get()[path.index]
    expr = watch and watch.expression
  end
  for _, name in ipairs(path.names) do
    if not expr then
      expr = name
    elseif name:sub(1, 1) == "[" then
      expr = expr .. name
    else
      expr = expr .. "." .. name
    end
  end
  return expr
end

-- The cursor row's expression, passed to on_done. Shared by `Y` and `b`
-- (Break on Value Change, debugging/data_breakpoints.lua).
function M.expression(what, on_done, empty)
  local session = package.loaded["dap"] and require("dap").session()
  local path = session and row_path(api.nvim_get_current_buf(), vim.fn.line(".") - 1)
  if path and path.root == "watch" and #path.names == 0 then
    -- The header itself: no lookup, so it also works for a watch that errors.
    local expr = joined(path)
    if expr then
      on_done(expr)
      return
    end
  end
  resolve(what, function(_, _, variable)
    local expr = variable.evaluateName
    if type(expr) ~= "string" or expr == "" then
      expr = path and joined(path) or variable.name
    end
    on_done(expr)
  end, empty)
end

function M.copy_expression()
  M.expression("Copy as Expression", function(expr)
    put(expr, expr)
  end, "No expression to copy here")
end

function M.copy_stack()
  local session = package.loaded["dap"] and require("dap").session()
  local thread = session and session.stopped_thread_id
  if not thread then
    vim.notify("Copy Stack: not stopped", vim.log.levels.INFO)
    return
  end
  coroutine.wrap(function()
    local ok, res = pcall(request, session, "stackTrace", { threadId = thread })
    vim.schedule(function()
      if not ok then
        vim.notify("Copy Stack: " .. tostring(res), vim.log.levels.WARN)
        return
      end
      local lines = {}
      for _, f in ipairs(res.stackFrames or {}) do
        local path = f.source and (f.source.path or f.source.name)
        lines[#lines + 1] = path and ("%s  %s:%d"):format(f.name, vim.fn.fnamemodify(path, ":~:."), f.line) or f.name
      end
      put(table.concat(lines, "\n"), "call stack")
    end)
  end)()
end

-- `y` in the Variables, Watches and Call Stack panels, `K` / `<leader>k`, `Y`, `p` and `b` in Variables and Watches. Normal-mode only: to
-- copy panel text itself, select it (v / V) and press y as usual.
function M.setup()
  api.nvim_create_autocmd("FileType", {
    group = api.nvim_create_augroup("debugging_copy", { clear = true }),
    pattern = { "dapui_scopes", "dapui_watches", "dapui_stacks" },
    callback = function(args)
      if vim.bo[args.buf].filetype == "dapui_stacks" then
        vim.keymap.set("n", "y", M.copy_stack, { buffer = args.buf, desc = "Copy Stack" })
      else
        vim.keymap.set("n", "y", M.copy, { buffer = args.buf, desc = "Copy Value" })
        for _, key in ipairs({ "K", "<leader>k" }) do
          vim.keymap.set("n", key, M.inspect, { buffer = args.buf, desc = "Show full value" })
        end
        -- Replaces native Y (y$) in these two panels; v / V then y still copies text. Rollback: delete.
        vim.keymap.set("n", "Y", M.copy_expression, { buffer = args.buf, desc = "Copy as Expression" })
        -- All items of a big slice / map in a float (debugging/pages.lua). Native p does nothing in
        -- these read-only panels. Rollback: delete.
        vim.keymap.set("n", "p", function() require("debugging.pages").open() end, { buffer = args.buf, desc = "All Items" })
        -- Break on Value Change (debugging/data_breakpoints.lua). Replaces native b (word back), a
        -- cursor motion only in these read-only panels; its pair w is already dap-ui's Watch. Rollback: delete.
        vim.keymap.set("n", "b", function()
          require("debugging.data_breakpoints").toggle()
        end, { buffer = args.buf, desc = "Break on Value Change" })
      end
    end,
  })
end

return M
