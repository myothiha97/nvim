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

-- `envFile` in launch.json (vscode-go's option): a `.env` file loaded into the
-- program's environment. Delve has no such option (vscode-go reads the file
-- itself), so without this a server that reads its settings with os.Getenv and
-- only gets them from a Makefile's `-include .env` started without them.
-- Only acts when `envFile` is set. A string or a list; later files win, and
-- launch.json `env` wins over every file (as in VS Code). The file is read on
-- every launch, Run Again included, so edits apply on the next run.
-- A missing or unreadable file aborts the launch with an error naming it, as
-- VS Code does, rather than starting a program without its settings.
-- nvim-dap expands `${workspaceFolder}` in another on_config listener that may
-- run after this one (`pairs` order), so the path is expanded here the same way.
local function expand_path(path)
  path = path
    :gsub("%${workspaceFolder}", function()
      return vim.fn.getcwd()
    end)
    :gsub("%${userHome}", function()
      return vim.env.HOME or ""
    end)
    :gsub("%${env:([%w_]+)}", function(name)
      return os.getenv(name) or ""
    end)
  -- vim.fs.normalize, not vim.fn.expand: expand() also turns `%` / `#` in a
  -- path into the current / alternate file name.
  return vim.fn.fnamemodify(vim.fs.normalize(path), ":p")
end

-- Dotenv lines: `KEY=VALUE`, `export KEY=VALUE`, blank and `#` lines skipped.
-- Quoted values keep everything inside the quotes (`#` included); double quotes
-- also turn `\n` into a newline. Unquoted values end at ` #` (a comment) and are
-- trimmed. No `${VAR}` substitution, as in vscode-go.
local function parse_env_lines(lines)
  local env = {}
  for _, line in ipairs(lines) do
    local key, value = line:match("^%s*export%s+([%w_.%-]+)%s*=%s*(.-)%s*$")
    if not key then
      key, value = line:match("^%s*([%w_.%-]+)%s*=%s*(.-)%s*$")
    end
    if key then
      local quote = value:sub(1, 1)
      local inner = (quote == '"' or quote == "'") and value:match("^" .. quote .. "(.*)" .. quote)
      if inner then
        value = quote == '"' and inner:gsub("\\n", "\n") or inner
      else
        value = vim.trim((value:gsub("%s+#.*$", "")))
      end
      env[key] = value
    end
  end
  return env
end

-- Returns the config with `env` filled in, or nil and the unreadable path.
-- `envFile` stays in the result and launch.json's own `env` is kept in
-- `__envFileBase` (Delve ignores both keys): Run Again (controls.lua) replays
-- the resolved `session.config`, and must re-read the file from the original
-- `env`, not from one that already holds the last run's file values.
local function apply_env_file(config)
  local files = type(config.envFile) == "table" and config.envFile or { config.envFile }
  local base = config.__envFileBase or config.env or {}
  local env = {}
  for _, file in ipairs(files) do
    if type(file) ~= "string" then
      return nil, vim.inspect(file)
    end
    local path = expand_path(file)
    if vim.fn.filereadable(path) == 0 then
      return nil, path
    end
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok then
      return nil, path
    end
    env = vim.tbl_extend("force", env, parse_env_lines(lines))
  end
  config = vim.deepcopy(config)
  config.__envFileBase = base
  config.env = vim.tbl_extend("force", env, base)
  return config
end

-- Remote attach: connect to a dlv server that is already running, e.g.
--   dlv debug --headless --listen=:2345 --accept-multiclient --api-version=2
-- on this machine, or the same inside a Docker container with the port
-- published. A config with `request = "attach"` and `mode = "remote"` (VS Code's
-- shape, from launch.json or the <leader>dC entry below) connects straight to
-- `host:port` (defaults 127.0.0.1:2345, as in vscode-go).
-- nvim-dap-go's adapter always STARTS a new local `dlv dap` (on that port when
-- one is given), which is a server with no program: Delve then answers "Failed
-- to attach: no debugger found", or the port is already taken by the real one.
-- So the adapter is wrapped, once, the first time a remote config starts; every
-- other Go config still goes to nvim-dap-go's adapter unchanged.
-- Docker: the paths inside the container differ, so put a launch.json config
-- with `substitutePath` (MAINTENANCE.md §2); Delve maps the paths itself.
-- Stop resumes the program and clears its breakpoints before detaching
-- (controls.lua `RELEASE_REMOTE`).
-- Rollback: set to false (remote configs then go to nvim-dap-go again and the
-- <leader>dC entry is gone).
M.remote_attach = true

local function is_remote(config)
  return config.request == "attach" and config.mode == "remote"
end

local remote_adapters = {} -- config type -> our wrapper, so it wraps only once

local function route_remote(adapter_type)
  local dap = require("dap")
  local adapter = dap.adapters[adapter_type]
  if adapter == nil or adapter == remote_adapters[adapter_type] then
    return
  end
  local function wrapper(callback, config)
    if is_remote(config) then
      -- max_retries: nvim-dap retries a refused connect every 250 ms, 14 times by
      -- default, to wait for a dlv IT just spawned. A remote server is already
      -- up, so a wrong port fails after about a second instead of 3.5.
      -- `localhost` is sent as 127.0.0.1: nvim-dap connects to the FIRST
      -- address the name resolves to, on macOS that is ::1, and a dlv on
      -- `--listen=127.0.0.1:port` (its default host, and the safe form)
      -- answers on IPv4 only, so the name was refused (ECONNREFUSED) where the
      -- IP worked. vscode-go defaults to 127.0.0.1 the same way. A dlv on
      -- IPv6 only takes `[::1]:port`.
      local host = config.host or "127.0.0.1"
      callback({
        type = "server",
        host = host == "localhost" and "127.0.0.1" or host,
        port = tonumber(config.port) or 2345,
        options = { max_retries = 4 },
      })
    elseif type(adapter) == "function" then
      adapter(callback, config)
    else
      callback(adapter)
    end
  end
  remote_adapters[adapter_type] = wrapper
  dap.adapters[adapter_type] = wrapper
end

-- `host:port`, `:port` or `port` -> host, port. nil when it does not parse.
function M.parse_address(text)
  local host, port = text:match("^%[?([^%]]*)%]?:(%d+)$")
  if not host then
    port = text:match("^(%d+)$")
    host = ""
  end
  port = tonumber(port)
  if not port or port < 1 or port > 65535 then
    return nil
  end
  return host ~= "" and host or "127.0.0.1", port
end

local last_address = "127.0.0.1:2345"

-- One prompt feeding two config fields (`host`, `port`); same pattern as
-- python.lua's module prompt. nvim-dap resolves function-valued fields when the
-- configuration starts, in no fixed order, so whichever comes first asks and
-- both read the answer. Esc or an empty answer aborts the run. An address that
-- does not parse asks again with a hint (an error message on top of nvim-dap's
-- "Run aborted" would make a two-line hit-enter prompt).
local function address_prompt()
  local address ---@type {host: string, port: integer}|false|nil nil = not asked yet
  local function field(key)
    return function()
      local function value()
        return address and address[key] or require("dap").ABORT
      end
      if address ~= nil then
        return value()
      end
      return coroutine.create(function(dap_co)
        local function ask(prompt, default)
          vim.ui.input({ prompt = prompt, default = default }, function(input)
            input = input and vim.trim(input) or ""
            local host, port = M.parse_address(input)
            if input ~= "" and not host then
              return ask("Not an address, use host:port (e.g. 127.0.0.1:2345): ", input)
            end
            if host then
              address = { host = host, port = port }
              last_address = input
            else
              address = false
            end
            coroutine.resume(dap_co, value())
          end)
        end
        ask("dlv server (host:port): ", last_address)
      end)
    end
  end
  return field("host"), field("port")
end

-- <leader>dC entries for Go buffers (nvim-dap config provider, plugins/go.lua).
-- Cost: runs only when <leader>dC lists configurations.
function M.configs(bufnr)
  if not M.remote_attach or vim.bo[bufnr].filetype ~= "go" then
    return {}
  end
  local host, port = address_prompt()
  return {
    {
      type = "go",
      request = "attach",
      mode = "remote",
      name = "Attach to remote dlv (host:port)",
      host = host,
      port = port,
    },
  }
end

function M.on_config(config)
  if config.type == "go" or config.type == "delve" then
    if M.remote_attach and is_remote(config) then
      route_remote(config.type)
    end
    local package_dir = test_file_package(config)
    if package_dir then
      config = vim.tbl_extend("force", config, { program = package_dir, mode = "test" })
    end
    if config.envFile ~= nil and config.envFile ~= "" then
      local with_env, bad_path = apply_env_file(config)
      if not with_env then
        vim.notify("envFile not found or unreadable: " .. bad_path, vim.log.levels.ERROR, { title = "Go debug" })
        -- nvim-dap stops the run when any config value is dap.ABORT.
        return vim.tbl_extend("force", config, { envFile = require("dap").ABORT })
      end
      config = with_env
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
