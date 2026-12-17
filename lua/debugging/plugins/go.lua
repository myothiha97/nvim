-- Go: nvim-dap-go comes from LazyVim's `lang.go` extra; Delve options and
-- function breakpoints are in debugging/delve.lua.

return {
  -- "Attach to remote dlv (host:port)" in <leader>dC (debugging/delve.lua),
  -- through an nvim-dap config provider, like node.lua / python.lua.
  {
    "mfussenegger/nvim-dap",
    opts = function()
      require("dap").providers.configs["debugging.go"] = function(bufnr)
        return require("debugging.delve").configs(bufnr)
      end
    end,
  },
  -- nvim-dap-go already registers its Go configurations; mason-nvim-dap would
  -- append four more ("Delve: ...") duplicating them under a second adapter.
  -- Keep its adapter, drop the duplicate entries from the run picker.
  {
    "jay-babu/mason-nvim-dap.nvim",
    opts = {
      handlers = {
        delve = function(config)
          config.configurations = nil
          require("mason-nvim-dap").default_setup(config)
        end,
      },
    },
  },
}
