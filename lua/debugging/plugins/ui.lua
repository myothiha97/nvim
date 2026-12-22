-- nvim-dap-ui + inline values. Layout policy and the control bar live in
-- debugging/layout.lua and debugging/controls.lua.

return {
  {
    "rcarriga/nvim-dap-ui",
    -- Pinned: :Lazy update skips it (README "Upstream internals"). To update on
    -- purpose, remove this line, update, run the README checks, put it back.
    pin = true,
    -- stylua: ignore
    keys = {
      { "<leader>du", function() require("debugging.layout").toggle() end, desc = "Debug Panels" },
      -- Replaces LazyVim's dapui.eval(): skips keywords/operators/literals (debugging/menu.lua).
      { "<leader>de", function() require("debugging.menu").eval() end, desc = "Eval", mode = { "n", "x" } },
    },
    opts = function(_, opts)
      -- Rows are cut to the panel width already (debugging/variables.lua);
      -- wrap = true only catches a row that still overflows (a resized
      -- panel before its next render).
      --   wrap = false         would cut the value off at the panel edge
      --   expand_lines = true  opens a borderless float as wide as the value on
      --                        cursor, painting over the editor
      opts.wrap = true
      opts.expand_lines = false
      opts.layouts = require("debugging.layout").layouts
      -- Evaluate / floated panels: capped so big values don't cover the
      -- screen. Width is generous because dap-ui floats never wrap (float.lua
      -- forces nowrap) and horizontal scrolling is awkward in Neovim; only a
      -- line wider than 90% of the screen needs zl / horizontal scroll.
      -- Height scrolls normally (wheel, j/k).
      opts.floating = vim.tbl_deep_extend("force", opts.floating or {}, { max_width = 0.9, max_height = 0.5 })
      opts.controls = vim.tbl_deep_extend("force", opts.controls or {}, { enabled = true, element = "repl" })
      -- Call Stack: double-click / <CR> / za toggles a goroutine or opens a
      -- frame (see debugging/stacks.lua); o opens, t hides/shows runtime frames.
      opts.element_mappings = vim.tbl_deep_extend("force", opts.element_mappings or {}, {
        stacks = { expand = { "<CR>", "<2-LeftMouse>", "za" }, open = "o", toggle = "t" },
      })
      return opts
    end,
    -- Replaces LazyVim's config, which opened every panel on session start and
    -- closed them all on exit (two layout jumps per run, output gone at exit).
    config = function(_, opts)
      -- Collapsible goroutines in Call Stack. Must be in place before setup,
      -- which builds the stacks element and requires this module.
      -- !! WARNING: overrides a dap-ui INTERNAL module; may break when
      -- nvim-dap-ui is updated. Check Call Stack after every dap-ui update;
      -- delete this line to roll back. Details: debugging/stacks.lua.
      package.loaded["dapui.components.threads"] = require("debugging.stacks")
      -- VS Code-style one-line rows `name = type preview…` in Variables,
      -- Watches and the Evaluate float; empty scopes hidden. Same warning
      -- (dap-ui INTERNAL modules); details and checks in debugging/
      -- variables.lua, watches.lua, scopes.lua, evaluate.lua. Delete a line to
      -- roll back that part to stock.
      package.loaded["dapui.components.variables"] = require("debugging.variables")
      package.loaded["dapui.components.watches"] = require("debugging.watches")
      package.loaded["dapui.components.scopes"] = require("debugging.scopes")
      package.loaded["dapui.components.hover"] = require("debugging.evaluate")
      require("dapui").setup(opts)
      -- Calmer panel colours, linked to theme roles (debugging/highlights.lua).
      require("debugging.highlights").setup()
      require("debugging.controls").setup()
      require("debugging.layout").setup()
      require("debugging.copy").setup() -- y: Copy Value (Variables, Watches), Copy Stack (Call Stack)
      require("debugging.tree_keys").setup() -- h/l: collapse / expand in the tree panels
      require("debugging.stacks").setup() -- K: full frame / goroutine in a float (Call Stack)
    end,
  },

  -- Inline values while stopped, GoLand-style: `name: value` after the end of
  -- the line. Go struct values push the code off screen, so cap them.
  {
    "theHamsta/nvim-dap-virtual-text",
    -- Required. This plugin has no lazy trigger of its own; declared at the top
    -- level without `lazy = true`, lazy.nvim treats it as a root spec and,
    -- since it `require`s dap at module scope, pulls the whole debug stack into
    -- startup. Measured, not theoretical.
    lazy = true,
    opts = {
      -- The plugin's default on Neovim >= 0.10 is "inline": values inserted
      -- after each name INSIDE the code (`func greet(u = main.User {…} User)`),
      -- shifting it right by a different amount on every step. At the line end
      -- the code never moves (GoLand, VS Code). Trade-off: on a line longer
      -- than the window the value sits past the right edge; the panel and
      -- hover still show it, and <leader>k on the line shows them in full
      -- (debugging/inline.lua).
      virt_text_pos = "eol",
      display_callback = function(variable, buf, _, node, opts)
        -- Full value kept for <leader>k on this line (debugging/inline.lua).
        require("debugging.inline").record(variable, buf, node)
        -- Same cleanup as the panel rows (type prefix, ` = 0x…`, len/cap).
        local values = require("debugging.values")
        local value = values.fit(values.summary(variable.type, variable.value):gsub("%s+", " "), 60)
        return opts.virt_text_pos == "inline" and (" = " .. value) or (variable.name .. ": " .. value)
      end,
    },
  },

  -- REPL completion from the debug adapter (debugging/repl_complete.lua),
  -- in the debug REPL only (blink already enables itself in dap-repl
  -- buffers). `inherit_defaults` keeps the sources the REPL had before
  -- (lsp, path, snippets, buffer); buffer words show when the adapter has no
  -- completion support (Delve) or no match.
  {
    "saghen/blink.cmp",
    optional = true,
    opts = {
      sources = {
        per_filetype = { ["dap-repl"] = { "dap", inherit_defaults = true } },
        providers = {
          dap = { name = "DAP", module = "debugging.repl_complete", min_keyword_length = 0, fallbacks = { "buffer" } },
        },
      },
    },
  },
}
