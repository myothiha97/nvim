-- Variables rows (dap-ui "variables" component), VS Code-style:
--
--   ▸ jobs = chan main.Order len:3, cap:8
--   ▸ srv = *main.Server {mu: sync.Mutex {_: sync.noCopy {}, mu: in…
--   ▸ err = error(*errors.errorString) "order rejected: bad status"
--     n = 8
--
-- One line per variable, cut to the panel width (formats in
-- debugging/values.lua). Upstream printed `name type = value` and wrapped up to
-- 256 characters of Delve's value onto 6-9 lines in the 46-column sidebar.
-- Used by the Variables panel, the children of a watch and the Evaluate float.
--
--   * double-click / <CR> on a row whose value is cut and has no children
--     opens the whole value in a float (GoLand's "View")
--   * a pointer or an interface expands straight to its fields: the single
--     unnamed child Delve puts under a pointer, and the `data` child under an
--     interface, are skipped (values.unwrap)
--   * w (watch), the REPL action and the changed-value highlight work as
--     upstream
--   * e (edit) asks for the new value in a floating input (prompts.lua),
--     prefilled with the adapter's raw value; <Esc> cancels. Upstream turned
--     the panel into a prompt buffer and inserted the old value as a new
--     FIRST line: every row moved down one while the actions stayed on the
--     old line numbers, and after <Esc> the edit never ended, so each render
--     added the line again (rows mixed up, e / d / expand on the wrong row)
--
-- Same factory signature as upstream: function(client, send_ready), returning
-- { render(canvas, parent_path, parent_ref, indent, parent) }; `parent` (the
-- variable being expanded) is ours and optional.
--
-- !! WARNING: replaces a dap-ui INTERNAL module (not a public API) !!
-- Installed as `dapui.components.variables` in plugins/ui.lua before
-- dapui.setup. Based on lua/dapui/components/variables.lua at the nvim-dap-ui
-- commit pinned in lazy-lock.json (cc9dd33). Depends on: the factory shape
-- above, the canvas API (write, add_mapping, length, lines),
-- config.icons / config.render, client.request.variables,
-- client.lib.set_variable, util.send_to_repl / send_to_watches.
-- After updating nvim-dap-ui: stop in a Go program, expand a struct, edit a
-- value (e), add a watch (w). If Variables is empty or errors, compare with
-- upstream. Rollback: delete the `dapui.components.variables` line in
-- plugins/ui.lua (stock rows: wrapped values, type printed twice).
--
-- Cost: runs when the panel re-renders (stop, step, expand), a few string
-- operations per visible variable; never on keystrokes. Skipping a pointer's
-- wrapper costs one extra `variables` request, only when that row is expanded.

local config = require("dapui.config")
local util = require("dapui.util")
local values = require("debugging.values")
local nio = require("nio")
local partial = util.partial

-- Text width each panel was last drawn for. layout.lua re-renders a panel
-- whose window no longer has that width: drawn before its window existed
-- (the sidebar swapping to its 3-panel variant), or the sidebar resized.
local drawn_width = {} ---@type table<string, integer>

-- Width of the window showing this panel; the sidebar's size when the panel
-- isn't on screen (and for the Evaluate float, whose buffer we can't tell).
local function panel_width(filetype)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == filetype and vim.api.nvim_win_get_config(win).relative == "" then
      -- Text area only: the panel windows keep a sign/fold gutter.
      local info = vim.fn.getwininfo(win)[1]
      drawn_width[filetype] = info.width - info.textoff
      return drawn_width[filetype]
    end
  end
  local layout = require("debugging.layout")
  drawn_width[filetype] = layout.layouts[layout.SIDEBAR].size
  return drawn_width[filetype]
end

-- Full value of a cut row, in a wrapping float at the cursor. Re-evaluated
-- in the "clipboard" context when the adapter has it (Delve, debugpy,
-- js-debug: no 256-character cap), else the value the row already holds.
local function show_full(client, variable)
  local text = variable.value or ""
  local session = client.session
  local caps = session and session.capabilities or {}
  if variable.evaluateName and caps.supportsClipboardContext and session.current_frame then
    local ok, res = pcall(client.request.evaluate, {
      expression = variable.evaluateName,
      frameId = session.current_frame.id,
      context = "clipboard",
    })
    if ok and res and res.result then
      text = res.result
    end
  end
  vim.schedule(function()
    local lines = vim.split(text, "\n", { plain = true })
    vim.lsp.util.open_floating_preview(lines, "", {
      border = "rounded",
      wrap = true,
      max_width = math.floor(vim.o.columns * 0.6),
      max_height = math.floor(vim.o.lines * 0.5),
      focusable = true,
      focus_id = "debugging_full_value",
      title = " " .. (variable.evaluateName or variable.name) .. " ",
    })
  end)
end

local M = { show_full = show_full, panel_width = panel_width }

---@return integer? text width `filetype`'s rows were last cut to
function M.drawn_width(filetype)
  return drawn_width[filetype]
end

---@param client dapui.DAPClient
---@param opts? { filetype?: string, width?: fun(): integer } the panel whose
---  window width rows are cut to, or a fixed width (the Evaluate float)
function M.new(client, send_ready, opts)
  local filetype = opts and opts.filetype or "dapui_scopes"
  local fixed_width = opts and opts.width
  local expanded_children = {}

  -- Changed-value highlight (DapUIModifiedValue): a row is "changed" when
  -- its value differs from the one shown at the PREVIOUS stop, and stays so
  -- until the next stop (dap-ui's stop counter, as its Watches do), like
  -- GoLand. Upstream compared with the previous render, so any re-render in
  -- between (expanding a row, <leader>dH) cleared it before it was seen.
  local stop = client.lib.step_number()
  ---@type table<string, string>
  local prev_vars, cur_vars = {}, {}

  local function reference_prefix(path, variable)
    if variable.variablesReference == 0 then
      return " "
    end
    return config.icons[expanded_children[path] and "expanded" or "collapsed"]
  end

  local function path_changed(path, value)
    local now = client.lib.step_number()
    if now ~= stop then
      stop, prev_vars, cur_vars = now, cur_vars, {}
    end
    cur_vars[path] = value
    return prev_vars[path] ~= nil and prev_vars[path] ~= value
  end

  local function fetch(ref)
    local ok, data = pcall(client.request.variables, { variablesReference = ref })
    return ok and data.variables or {}
  end

  ---@param canvas dapui.Canvas
  ---@param parent_path string
  ---@param parent_ref integer
  ---@param indent integer
  ---@param parent? table the variable being expanded (nil for a scope / watch root)
  ---@param prefetched? table[] the children, already requested (debugging/scopes.lua)
  local function render(canvas, parent_path, parent_ref, indent, parent, prefetched)
    indent = indent or 0
    local variables = prefetched or fetch(parent_ref)
    -- Pointer / interface: show the pointee's fields directly.
    local hops = 0
    while parent and hops < 3 do
      local inner = values.unwrap(parent.type, variables)
      if not inner then
        break
      end
      parent, parent_ref, hops = inner, inner.variablesReference, hops + 1
      variables = fetch(parent_ref)
    end
    -- Details hidden unless <leader>dH (values.is_detail).
    local hidden = 0
    if not values.show_details then
      local parent_type = parent and parent.type
      variables = vim.tbl_filter(function(v)
        local detail = values.is_detail(parent_type, v)
        hidden = hidden + (detail and 1 or 0)
        return not detail
      end, variables)
    end
    if config.render.sort_variables then
      table.sort(variables, config.render.sort_variables)
    end
    if vim.in_fast_event() then
      nio.scheduler()
    end
    local width = (fixed_width and fixed_width() or panel_width(filetype)) - 1 -- slack: an exact fit must not wrap

    for _, variable in pairs(variables) do
      local var_path = parent_path .. "." .. variable.name
      local expandable = variable.variablesReference > 0

      canvas:write({
        string.rep(" ", indent),
        { reference_prefix(var_path, variable), group = "DapUIDecoration" },
        " ",
        { variable.name, group = "DapUIVariable" },
        " = ",
      })
      local used = vim.fn.strdisplaywidth(canvas.lines[canvas:length()])
      -- The type (only when Delve's value carries it) gets at most 60% of
      -- what is left, so the value preview keeps room.
      local type_text = values.type_text(variable.type, math.floor((width - used) * 0.6), variable.value)
      if type_text ~= "" then
        canvas:write({ { type_text, group = "DapUIType" }, " " })
        used = used + vim.fn.strdisplaywidth(type_text) + 1
      end
      local text, cut = values.value_text(variable.type, variable.value, width - used, expandable)

      local var_group = path_changed(var_path, variable.value) and "DapUIModifiedValue"
        or values.value_group(variable.type, text)

      if expandable then
        canvas:add_mapping("expand", function()
          expanded_children[var_path] = not expanded_children[var_path]
          send_ready()
        end)
        if variable.evaluateName then
          canvas:add_mapping("repl", partial(util.send_to_repl, variable.evaluateName))
          canvas:add_mapping("watch", partial(util.send_to_watches, variable.evaluateName))
        end
      elseif cut then
        canvas:add_mapping("expand", function()
          nio.run(function()
            show_full(client, variable)
          end)
        end)
      end
      canvas:add_mapping("edit", function()
        require("debugging.prompts").input(
          { prompt = "Set " .. variable.name, default = variable.value },
          function(value)
            if value ~= "" then
              nio.run(function()
                client.lib.set_variable(parent_ref, variable, value)
                -- Delve serves a handle's values as loaded when the handle
                -- was made, so re-reading the stop's handles showed the old
                -- value. A fresh `scopes` makes new handles. Sent through
                -- nvim-dap's session, not dap-ui's client: dap-ui's listeners
                -- skip responses to its own client's requests (request_seqs
                -- in dapui/client/init.lua), and those listeners are what
                -- redraw Variables, Watches and Call Stack after a stop.
                local session = require("dap").session()
                local frame = session and session.current_frame
                if frame then
                  session:request("scopes", { frameId = frame.id }, function() end)
                else
                  send_ready()
                end
              end)
            end
          end
        )
      end)
      canvas:write(text .. "\n", { group = var_group })

      if expanded_children[var_path] and expandable then
        render(canvas, var_path, variable.variablesReference, indent + config.render.indent, variable)
      end
    end
    -- An expanded channel says what it hides, so the fields stay findable.
    -- (Hidden unreadable rows get no line: that would be noise again.)
    if hidden > 0 and parent and values.is_chan(parent.type) then
      canvas:write({
        string.rep(" ", indent + 2),
        { ("⋯ %d runtime fields · <leader>dH shows them"):format(hidden), group = "Comment" },
        "\n",
      })
    end
  end

  return {
    render = render,
  }
end

-- Callable like upstream's module: require("dapui.components.variables")(client, send_ready)
return setmetatable(M, {
  __call = function(_, ...)
    return M.new(...)
  end,
})
