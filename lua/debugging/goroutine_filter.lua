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
-- The title shows the filter while one is set (layout.lua), and is worked out
-- again from every goroutine list Delve sends after a stop (no extra
-- request), so "stopped hidden" follows each step and continue.
--
-- Restart: nvim-dap sends the session's config with the restart, and Delve
-- takes its settings from it again, which dropped the filter while the title
-- still showed it. The session's config carries the filter
-- (`goroutineFilters`, a copy, so Run Last and launch.json keep theirs), so
-- Restart keeps it. A new session starts without one.
-- Rollback: delete the `f` / `F` lines in stacks.lua `M.setup`.

local M = {}

local ID = "debugging_goroutine_filter"
local DELVE_ERRORS =
  { "wrong argument", "must be followed by", "unrecognized argument", "needs to be followed", "not enough arguments" }

---@type { session: table?, filter: string, typed: string, stopped: integer? }
local state = { session = nil, filter = "", typed = "", stopped = nil }

local function dap()
  return require("dap")
end

local function note(text)
  require("debugging.layout").set_note("dapui_stacks", text)
end

-- Short: the sidebar has ~33 columns after "CALL STACK". `typed` is what the
-- user wrote (plain text stays plain); the message shows Delve's full filter.
local function title(typed, stopped_listed)
  if typed == "" then
    return nil
  end
  return "filter: " .. typed .. (stopped_listed and "" or " · stopped hidden")
end

local function listed(threads, id)
  for _, t in ipairs(threads or {}) do
    if t.id == id then
      return true
    end
  end
  return false
end

local on_end

-- While a filter is set: the stopped goroutine of the last stop, and the
-- title from each goroutine list.
local function track(on)
  local l = dap().listeners
  l.after.event_terminated[ID], l.after.event_exited[ID], l.before.disconnect[ID] =
    on and on_end or nil, on and on_end or nil, on and on_end or nil
  l.after.event_stopped[ID] = on
      and function(session, body)
        if session == state.session then
          state.stopped = body and body.threadId
        end
      end
    or nil
  l.after.threads[ID] = on
      and function(session, err, res)
        if session == state.session and not err and res then
          note(title(state.typed, listed(res.threads, state.stopped or session.stopped_thread_id)))
        end
      end
    or nil
end

function on_end(session)
  if state.session == session then
    state.session, state.filter, state.typed, state.stopped = nil, "", "", nil
    note(nil)
    track(false)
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
      state.session, state.filter, state.typed = session, filter, vim.trim(typed or "")
      state.stopped = session.stopped_thread_id
      -- A copy: session.config may be the table Run Last starts from.
      session.config = vim.tbl_extend("force", session.config, { goroutineFilters = filter })
      note(title(state.typed, listed(threads, state.stopped)))
      -- Redraw Call Stack from the list Delve now returns. The refetch that
      -- `invalidated` starts (plugins/core.lua) can be drawn before nvim-dap
      -- stores the new list, leaving the panel one filter behind.
      pcall(function()
        require("dapui").update_render({})
      end)
      track(filter ~= "")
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
