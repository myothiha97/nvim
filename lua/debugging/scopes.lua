-- Variables panel scopes (dap-ui "scopes" component): `Locals:`,
-- `Globals (package main):`, each followed by its variables
-- (debugging/variables.lua).
--
-- Differs from upstream in one thing: a scope with no variables is left out,
-- unless <leader>dH shows details (debugging/values.lua). Delve sends a
-- `Globals (package main)` scope even when the package has no variables
-- (showGlobalVariables in debugging/delve.lua), which left an empty header in
-- every session. To know a scope is empty its variables are fetched before
-- the header is written, and that list is handed to the row renderer, so it
-- costs no extra request. Expensive scopes (collapsed by default) are not
-- fetched and always show their header.
--
-- !! WARNING: replaces a dap-ui INTERNAL module (not a public API) !!
-- Installed as `dapui.components.scopes` in plugins/ui.lua before
-- dapui.setup. Based on lua/dapui/components/scopes.lua at the nvim-dap-ui
-- commit pinned in lazy-lock.json (cc9dd33): same factory signature
-- function(client, send_ready) -> { render(canvas) }, same client.listen
-- events, same expand mapping on the header.
-- After updating nvim-dap-ui: Variables shows Locals with its rows and a
-- click on the header folds it. Rollback: delete the `dapui.components.scopes`
-- line in plugins/ui.lua (empty scope headers come back).

local config = require("dapui.config")
local values = require("debugging.values")

---@param client dapui.DAPClient
return function(client, send_ready)
  local render_vars = require("dapui.components.variables")(client, send_ready)
  local closed_scopes = {}

  local function scope_prefix(scope)
    if scope.indexedVariables == 0 then
      return " "
    end
    return config.icons[closed_scopes[scope.name] and "collapsed" or "expanded"]
  end

  ---@type dapui.types.Scope[] | nil
  local _scopes
  client.listen.scopes(function(args)
    if args.response then
      _scopes = args.response.scopes
      -- Scopes the adapter marks expensive start collapsed (upstream).
      for _, scope in ipairs(_scopes) do
        if scope.expensive then
          closed_scopes[scope.name] = true
        end
      end
    end
    send_ready()
  end)
  local on_exit = function()
    _scopes = nil
    send_ready()
  end
  client.listen.terminated(on_exit)
  client.listen.exited(on_exit)
  client.listen.disconnect(on_exit)

  local function fetch(ref)
    local ok, data = pcall(client.request.variables, { variablesReference = ref })
    return ok and data.variables or {}
  end

  -- Number of rows the scope would show (details filtered as the rows are).
  local function visible(vars)
    if values.show_details then
      return #vars
    end
    local n = 0
    for _, v in ipairs(vars) do
      if not values.is_detail(nil, v) then
        n = n + 1
      end
    end
    return n
  end

  return {
    ---@param canvas dapui.Canvas
    render = function(canvas)
      local scopes = _scopes -- may be wiped during render
      if not scopes then
        return
      end
      local shown = 0
      for _, scope in pairs(scopes) do
        local open = not closed_scopes[scope.name]
        local vars = (open or not values.show_details) and not scope.expensive and fetch(scope.variablesReference)
          or nil
        if values.show_details or scope.expensive or (vars and visible(vars) > 0) then
          if shown > 0 then
            canvas:write("\n")
          end
          shown = shown + 1
          canvas:add_mapping("expand", function()
            closed_scopes[scope.name] = not closed_scopes[scope.name]
            send_ready()
          end)
          canvas:write({
            { scope_prefix(scope), group = "DapUIDecoration" },
            " ",
            { scope.name, group = "DapUIScope" },
            { ":\n" },
          })
          if open then
            render_vars.render(canvas, scope.name, scope.variablesReference, config.render.indent, nil, vars)
          end
        end
      end
      if shown == 0 then
        canvas:write({ { " No variables", group = "Comment" }, "\n" })
      end
      canvas:remove_line()
    end,
  }
end
