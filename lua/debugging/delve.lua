-- Delve-specific behaviour: launch options and function breakpoints.
--
-- Launch options are applied at config-resolve time (see plugins/core.lua), so
-- they also cover configs from a project `.vscode/launch.json` and never
-- override a value set there. `dlv config -list` in the REPL shows the live
-- values; `dlv config <name> <value>` changes one mid-session.

local M = {}

M.opts = {
  -- Package-level vars show up as a "Globals (package main)" scope next to
  -- Locals. Off by default in Delve.
  showGlobalVariables = true,
  -- Every goroutine in Call Stack, runtime ones included, as VS Code shows
  -- them (its default too). They start collapsed, so each costs one row and
  -- no frame request (debugging/stacks.lua). Was true until 2026-12-15, which
  -- left a test with 2 rows while VS Code listed 8. Live toggle:
  -- `dlv config hideSystemGoroutines true`.
  hideSystemGoroutines = false,
  -- Delve stops collecting frames at 50 by default; deep chains and panics
  -- get truncated.
  stackTraceDepth = 100,
  -- Show pprof labels (pprof.Do / pprof.WithLabels) in goroutine names, so a
  -- server goroutine reads as the request it belongs to. "*" = all labels.
  showPprofLabels = { "*" },
  -- Not set: goroutineFilters. For servers with hundreds of goroutines, put
  -- e.g. `goroutineFilters = "-with userloc main"` in a project launch.json.
}

-- A `_test.go` file is debugged as its PACKAGE's tests, like VS Code's
-- `mode: "auto"` with `${fileDirname}`.
-- nvim-dap-go's "Debug" and "Debug test" pass the file itself (`${file}`) as
-- the program. Go then compiles that one file as a package of its own, so
-- "Debug" fails with "no packages to build" and "Debug test" with
-- `undefined:` for everything defined in the package's other files; both
-- surface only as "Error on launch: Failed to launch".
-- Launch requests only, and only when the program is a `_test.go` file, so
-- main-package files, nearest-test (<leader>dt / neotest, which already pass
-- a package) and attach/remote configs are untouched.
-- nvim-dap runs on_config listeners in `pairs` order, so `${file}` may or may
-- not be expanded yet: both forms are handled.
local function test_file_package(config)
  if config.request ~= "launch" or (config.mode and config.mode ~= "debug" and config.mode ~= "test") then
    return nil
  end
  local program = config.program == "${file}" and vim.fn.expand("%:p") or config.program
  if type(program) ~= "string" or not program:match("_test%.go$") then
    return nil
  end
  return vim.fn.fnamemodify(program, ":p:h")
end

function M.on_config(config)
  if config.type == "go" or config.type == "delve" then
    local package_dir = test_file_package(config)
    if package_dir then
      config = vim.tbl_extend("force", config, { program = package_dir, mode = "test" })
    end
    return vim.tbl_extend("keep", config, M.opts)
  end
  return config
end

-- Panic / fatal error stops (F3 in the 2026-11-23 e2e report).
-- Delve stops with reason "exception", description "panic" (or "fatal
-- error") and the message in `text`. nvim-dap put that message only in a
-- diagnostic on the top frame, which is inside Go's runtime/panic.go, so it
-- was never seen, and the editor showed runtime source instead of your code.
-- Here: the message is notified, and once nvim-dap has finished its own jump
-- (its `scopes` request for the top frame), the first frame that is not Go
-- runtime (Delve marks runtime frames "subtle") becomes the current one, so
-- the editor, Variables and inline values show the line that panicked.
-- Runtime frames stay one `t` away in Call Stack.
-- !! Uses nvim-dap's `session:_frame_set` (internal; dap-ui uses it too to
-- open a frame from Call Stack). If it disappears after an nvim-dap update,
-- the message is still notified and the stop stays in runtime/panic.go.
local panic_pending = nil -- session id whose next scopes reply should move frames

local function is_go(session)
  return session and session.config and (session.config.type == "go" or session.config.type == "delve")
end

function M.on_stopped(session, body)
  panic_pending = nil
  if not is_go(session) or not body or body.reason ~= "exception" then
    return
  end
  if body.description ~= "panic" and body.description ~= "fatal error" then
    return
  end
  local text = (body.text and body.text ~= "") and body.text or "(no message)"
  vim.schedule(function()
    vim.notify(("%s: %s"):format(body.description, text), vim.log.levels.ERROR, { title = "Go " .. body.description })
  end)
  panic_pending = session.id
end

function M.on_scopes(session)
  if panic_pending ~= session.id then
    return
  end
  panic_pending = nil -- before _frame_set: it requests scopes again
  local thread = session.threads and session.threads[session.stopped_thread_id]
  local current = session.current_frame
  if not thread or not thread.frames or not current or current.presentationHint ~= "subtle" then
    return
  end
  if type(session._frame_set) ~= "function" then
    return
  end
  for _, frame in ipairs(thread.frames) do
    if frame.source and frame.presentationHint ~= "subtle" then
      session:_frame_set(frame)
      return
    end
  end
end

-- Function breakpoints: stop on entry to a function by name (`main.worker`,
-- `(*Server).Handle`) without opening the file. nvim-dap keeps no state for
-- them, so the list lives here, is persisted by debugging.breakpoints, and is
-- re-sent on every session start.
M.fn_breakpoints = {}

function M.sync_fn_breakpoints(session)
  session = session or require("dap").session()
  if not session or not session.capabilities or not session.capabilities.supportsFunctionBreakpoints then
    return
  end
  local breakpoints = vim.tbl_map(function(name)
    return { name = name }
  end, M.fn_breakpoints)
  session:request("setFunctionBreakpoints", { breakpoints = breakpoints }, function(err)
    if err then
      vim.notify("Function breakpoints: " .. tostring(err), vim.log.levels.ERROR)
    end
  end)
end

-- Right-click Debug Test (menu.lua): Go test files, nvim-dap-go's nearest test.
-- CAVEAT (known, not changed): nvim-dap-go debugs the whole enclosing `func Test…`, so a
-- right-click on a table-test row debugs every case, while <leader>td (neotest) debugs only that
-- row. For one case, use <leader>td, or put a breakpoint inside the loop and Continue past the
-- cases you don't need.
function M.is_test_file(name)
  return name:match("_test%.go$") ~= nil
end

function M.debug_test()
  require("dap-go").debug_test()
end

function M.toggle_fn_breakpoint()
  require("debugging.prompts").input({ prompt = "Function breakpoint (e.g. main.worker)" }, function(name)
    if name == "" then
      return
    end
    local removed = false
    for i, existing in ipairs(M.fn_breakpoints) do
      if existing == name then
        table.remove(M.fn_breakpoints, i)
        removed = true
        break
      end
    end
    if not removed then
      table.insert(M.fn_breakpoints, name)
    end
    M.sync_fn_breakpoints()
    require("debugging.breakpoints").save()
    vim.notify(
      #M.fn_breakpoints == 0 and "Function breakpoints: none"
        or ("Function breakpoints: " .. table.concat(M.fn_breakpoints, ", ")),
      vim.log.levels.INFO
    )
  end)
end

return M
