-- Evaluate float (dap-ui "hover" component, behind dapui.eval(): <leader>de,
-- right-click -> Evaluate): the same GoLand-style row as Variables and
-- Watches (debugging/values.lua, debugging/variables.lua):
--
--   ▸ err = {error | *errors.errorString} "order rejected: bad status"
--
-- Upstream printed `expr type = value` (Delve's value repeats the type, so it
-- appeared twice) and, expanded, showed Delve's `data` / unnamed level before
-- the fields. Here expanding opens straight on the fields. The float is wide
-- (dap-ui caps it at 90% of the screen, plugins/ui.lua), so rows are cut to
-- that width, not the sidebar's; a cut value with no children opens whole on
-- double-click / <CR>.
--
-- !! WARNING: replaces a dap-ui INTERNAL module (not a public API) !!
-- Installed as `dapui.components.hover` in plugins/ui.lua before
-- dapui.setup. Based on lua/dapui/components/hover.lua at the nvim-dap-ui
-- commit pinned in lazy-lock.json (cc9dd33): factory function(client,
-- send_ready) -> { set_expression(expr, context), render(canvas) }, used by
-- dapui.elements.hover. After updating nvim-dap-ui: stopped in Go,
-- <leader>de on a struct variable shows `name = {type} {…}`, <CR> expands it,
-- `e` edits the expression. Rollback: delete the `dapui.components.hover`
-- line in plugins/ui.lua.
--
-- e asks for a new expression in a floating input (prompts.lua) and opens
-- the float again on it through dap-ui's public eval (the float itself
-- closes when the input takes focus). Upstream turned the float into a prompt
-- buffer with the old expression as an extra first line; after <Esc> that
-- edit never ended, so the next <leader>de showed only that line and a `> `
-- prompt, and l / <CR> typed into it.

local config = require("dapui.config")
local util = require("dapui.util")
local values = require("debugging.values")
local variables = require("debugging.variables")
local nio = require("nio")

-- dap-ui sizes the float to its content, up to max_width = 0.9 (plugins/ui.lua).
local function float_width()
  return math.floor(vim.o.columns * 0.9) - 4
end

---@param client dapui.DAPClient
return function(client, send_ready)
  local expression
  local expr_context = "hover"
  local expanded = false
  local render_vars = variables.new(client, send_ready, { width = float_width })

  return {
    set_expression = function(new_expr, context)
      expression = new_expr
      expr_context = context or "hover"
      send_ready()
    end,
    ---@param canvas dapui.Canvas
    render = function(canvas)
      local frame = client.session and client.session.current_frame
      if not frame or not expression then
        return
      end

      local success, result =
        pcall(client.request.evaluate, { expression = expression, context = expr_context, frameId = frame.id })
      if vim.in_fast_event() then
        nio.scheduler()
      end
      local var_ref = success and result.variablesReference or 0
      local width = float_width()

      if not success or var_ref > 0 then
        canvas:write(
          config.icons[expanded and "expanded" or "collapsed"] .. " ",
          { group = success and "DapUIDecoration" or "DapUIWatchesError" }
        )
      end
      canvas:write(expression)

      local text, cut
      if not success then
        canvas:write(": ")
        --- Fails formatting if it isn't a DAP error (upstream behaviour)
        local message = (util.format_error(result) or error(result)):gsub("%s*\n%s*", " ")
        text = values.fit(message, width - canvas:line_width())
      else
        canvas:write(" = ")
        local used = vim.fn.strdisplaywidth(canvas.lines[canvas:length()])
        local type_text = values.type_text(result.type, math.floor((width - used) * 0.6), result.result)
        if type_text ~= "" then
          canvas:write({ { type_text, group = "DapUIType" }, " " })
          used = used + vim.fn.strdisplaywidth(type_text) + 1
        end
        text, cut = values.value_text(result.type, result.result, width - used, var_ref > 0)
      end
      canvas:write(text, { group = "DapUIValue" })

      if success then
        if var_ref > 0 then
          canvas:add_mapping("expand", function()
            expanded = not expanded
            send_ready()
          end)
        elseif cut then
          local whole = { name = expression, evaluateName = expression, value = result.result }
          canvas:add_mapping("expand", function()
            nio.run(function()
              variables.show_full(client, whole)
            end)
          end)
        end
        canvas:add_mapping("repl", util.partial(util.send_to_repl, expression))
      end
      canvas:add_mapping("edit", function()
        local context = expr_context
        require("debugging.prompts").input({ prompt = "Evaluate", default = expression }, function(value)
          if value ~= "" then
            require("dapui").eval(value, { context = context, enter = true })
          end
        end)
      end)
      canvas:write("\n")

      if expanded and var_ref > 0 then
        render_vars.render(
          canvas,
          expression,
          var_ref,
          config.render.indent,
          { type = result.type, variablesReference = var_ref }
        )
      end
      canvas:remove_line()
    end,
  }
end
