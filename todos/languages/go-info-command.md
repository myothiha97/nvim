# `:GoInfo` command (Go env + packages panel)

Filed 2026-12-10. Status: open (deferred by the change-gate).

Idea: a `:GoInfo` command that opens a read-only right split showing, for the
nearest `go.mod`: `go env GOMOD GOVERSION GOTOOLCHAIN GOPATH`, `go list ./...`
and `go list -m all`. Inspired by the VS Code Go sidebar (env + tools).

Why deferred: no blocked task. Same info is one shell command away
(`:!cd backend && go env ...`), used rarely, so it fails the weekly-friction ROI test.

Draft (on-demand only, no autocmds, no hot-path cost):

```lua
vim.api.nvim_create_user_command("GoInfo", function()
  local root = vim.fs.root(0, "go.mod")
  if not root then return vim.notify("No go.mod found", vim.log.levels.WARN) end
  local function run(cmd)
    return vim.fn.systemlist("cd " .. vim.fn.shellescape(root) .. " && " .. cmd)
  end
  local lines = { "# env" }
  vim.list_extend(lines, run("go env GOMOD GOVERSION GOTOOLCHAIN GOPATH"))
  vim.list_extend(lines, { "", "# packages" })
  vim.list_extend(lines, run("go list ./..."))
  vim.list_extend(lines, { "", "# dependencies" })
  vim.list_extend(lines, run("go list -m all"))
  vim.cmd("botright vsplit | enew")
  vim.bo.buftype, vim.bo.bufhidden = "nofile", "wipe"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.bo.modifiable = false
end, {})
```
