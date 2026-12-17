-- Call Stack filter (Go / Delve): `f` in Call Stack asks for a filter, `F`
-- clears it. Delve does the filtering (`goroutineFilters`, the syntax of dlv's
-- `goroutines` command), so Call Stack draws rows as before:
--
--   worker                    plain text = `-with startloc worker`: goroutines
--                             STARTED by a function matching it (`go worker()`)
--   -with userloc handler     topmost non-runtime frame matches (note: a
--                             goroutine in time.Sleep has time.Sleep there)
--   -with curloc / goloc …    current location / where the `go` statement is
--   -with label k=v · -with running · -without user   … several combine (AND)
--
-- Plain text uses startloc because it names the goroutine's own function and
-- does not change as the goroutine runs or blocks (userloc of a sleeping
-- goroutine is time.Sleep, its curloc is runtime.gopark).
--
-- Sent as `dlv config goroutineFilters <filter>` (REPL evaluate); Delve answers
-- with `invalidated` and plugins/core.lua refetches the threads. Then one extra
-- `threads` request here checks the result (only when `f` is pressed):
--   * Delve could not parse it: it logs the error and lists every goroutine.
--     Reported here, and the previous filter is restored.
--   * nothing matches: Delve lists one placeholder named "Dummy" (with id 1,
--     the main goroutine's id). Reported, previous filter restored.
--   * the stopped goroutine does not match: Delve leaves it out (it keeps it
--     only when its 1024-goroutine cap is hit). The title says so; Variables,
--     stepping and the editor still follow it.
-- The title shows the filter while one is set (layout.lua). Session only.
-- Rollback: delete the `f` / `F` lines in stacks.lua `M.setup`.

local M = {}

local ID = "debugging_goroutine_filter"
local DELVE_ERRORS =
  { "wrong argument", "must be followed by", "unrecognized argument", "needs to be followed", "not enough arguments" }

local state = { session = nil, filter = "" } ---@type { session: table?, filter: string }

local function dap()
  return require("dap")
end

local function note(text)
  require("debugging.layout").set_note("dapui_stacks", text)
end

local function on_end(session)
  if state.session == session then
    state.session, state.filter = nil, ""
    note(nil)
    local l = dap().listeners
    l.after.event_terminated[ID], l.after.event_exited[ID], l.before.disconnect[ID] = nil, nil, nil
  end
end

-- Plain text -> startloc filter; anything starting with "-" is Delve syntax.
function M.expand(text)
  text = vim.trim(text or "")
  if text == "" or text:sub(1, 1) == "-" then
    return text
  end
  return "-with startloc " .. text
end

local function set_filter(session, filter, done)
  local frame = session.current_frame
  session:request(
    "evaluate",
    { expression = "dlv config goroutineFilters " .. filter, context = "repl", frameId = frame and frame.id },
    function(err)
      vim.schedule(function()
        done(err)
      end)
    end
  )
end

-- One `threads` request; done(error_text|nil, threads). Catches Delve's parse
-- error, which only comes as console output while it answers.
local function check(session, done)
  local outputs = dap().listeners.before.event_output
  local parse_error
  outputs[ID] = function(s, body)
    local text = s == session and body and type(body.output) == "string" and body.output or ""
    for _, prefix in ipairs(DELVE_ERRORS) do
      if text:find(prefix, 1, true) then
        parse_error = vim.trim(text)
      end
    end
  end
  session:request("threads", nil, function(err, res)
    vim.schedule(function()
      outputs[ID] = nil
      done(parse_error or (err and tostring(err.message or err)) or nil, res and res.threads or {})
    end)
  end)
end

-- Short: the sidebar has ~33 columns after "CALL STACK". `typed` is what the
-- user wrote (plain text stays plain); the message shows Delve's full filter.
local function title(typed, stopped_listed)
  if typed == "" then
    return nil
  end
  return "filter: " .. typed .. (stopped_listed and "" or " · stopped hidden")
end

local function apply(session, typed)
  local filter = M.expand(typed)
  local previous = state.session == session and state.filter or ""
  set_filter(session, filter, function(err)
    if err then
      vim.notify("Goroutine filter: " .. tostring(err.message or err), vim.log.levels.WARN)
      return
    end
    check(session, function(problem, threads)
      if session.closed then
        return -- the session ended while Delve was answering
      end
      local nothing = #threads == 1 and threads[1].name == "Dummy"
      if filter ~= "" and (problem or nothing) then
        vim.notify(
          ("Goroutine filter %q: %s"):format(filter, problem or "no goroutine matches"),
          problem and vim.log.levels.WARN or vim.log.levels.INFO
        )
        set_filter(session, previous, function() end)
        return
      end
      state.session, state.filter = session, filter
      local stopped_listed = false
      for _, t in ipairs(threads) do
        stopped_listed = stopped_listed or t.id == session.stopped_thread_id
      end
      note(title(vim.trim(typed or ""), stopped_listed))
      -- Redraw Call Stack from the list Delve now returns. The refetch that
      -- `invalidated` starts (plugins/core.lua) can be drawn before nvim-dap
      -- stores the new list, leaving the panel one filter behind.
      pcall(function()
        require("dapui").update_render({})
      end)
      local l = dap().listeners
      l.after.event_terminated[ID], l.after.event_exited[ID], l.before.disconnect[ID] = on_end, on_end, on_end
      vim.notify(
        filter == "" and "Goroutine filter cleared" or ("Goroutines: %d shown (%s)"):format(#threads, filter),
        vim.log.levels.INFO
      )
    end)
  end)
end

local function go_session()
  local session = package.loaded["dap"] and dap().session()
  local config = session and session.config or {}
  if not session or (config.type ~= "go" and config.type ~= "delve") then
    vim.notify("Goroutine filter: needs a Go debug session", vim.log.levels.INFO)
    return nil
  end
  if not session.stopped_thread_id then
    vim.notify("Goroutine filter: pause the program first", vim.log.levels.INFO)
    return nil
  end
  return session
end

-- `f` in Call Stack.
function M.prompt()
  local session = go_session()
  if not session then
    return
  end
  local current = state.session == session and state.filter or (session.config.goroutineFilters or "")
  require("debugging.prompts").input(
    { prompt = "Goroutine filter (start function, or -with userloc …)", default = current },
    function(text)
      apply(session, text)
    end
  )
end

-- `F` in Call Stack.
function M.clear()
  local session = go_session()
  if session then
    apply(session, "")
  end
end

function M.current()
  local session = package.loaded["dap"] and dap().session()
  return state.session == session and state.filter or ""
end

return M
