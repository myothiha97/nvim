-- The debug control bar (winbar of the REPL tray), built here in full.
--
-- dap-ui's bar is a fixed list (play, step into/over/out, step back, run last,
-- terminate, disconnect) with 2-column gaps, a click region that stays open to
-- the right edge, and no extension point. The old fix rewrote its output with
-- gsub, which silently stops matching on any upstream format change. Instead,
-- `dapui.controls.controls` is replaced by `M.render` (used by dap-ui on
-- WinEnter/WinLeave of the tray), and M.refresh redraws the bar itself on DAP
-- events (see M.refresh for why dap-ui's own redraw can't be relied on).
--
-- !! WARNING: replaces `dapui.controls.controls`, a dap-ui INTERNAL function.
-- Relies on dap-ui calling `M.controls(is_active)` from
-- refresh_control_panel and on `dapui.config.controls.icons`. After updating
-- nvim-dap-ui, check the bar renders and every button works. If dap-ui stops
-- calling it, the stock bar comes back (no error), and Run Again/exit code
-- disappear.
--
-- During a session (6 buttons, VS Code order):
--   Continue/Pause · Step Over · Step Into · Step Out · Restart · Stop
-- After it ends:
--   Run Again · Close   exited (code N)
-- Run to Cursor is not on the bar: it lives where the cursor is (<leader>dc,
-- and the right-click menu in phase 2).

local M = {}

-- Each click region is " icon " (one padding cell on both sides), and regions
-- are separated by one dead cell that belongs to no button. The old layout put
-- the whole gap AFTER an icon into that icon's region, so a click just left of
-- Step Over landed on Continue.
local PAD = " "
local DEAD = " "
local status = { ran = false, exit_code = nil, config = nil }

local function dap()
  return require("dap")
end

-- After a refused step (e.g. Delve's "Unable to step while the previous step
-- is interrupted by a breakpoint"), nvim-dap can leave `stopped_thread_id`
-- unset although the program IS stopped; the bar then showed Pause and greyed
-- out the steps. Also trust the per-thread `stopped` flags.
local function is_stopped(session)
  if session.stopped_thread_id ~= nil then
    return true
  end
  for _, thread in pairs(session.threads or {}) do
    if thread.stopped then
      return true
    end
  end
  return false
end

-- js-debug (Node) runs the program in a CHILD session (DAP startDebugging)
-- under a launcher session. Run Again, Restart and Stop act on the top-level
-- session, which owns the program; for Go there is only one, so no change.
local function root(session)
  while session and session.parent do
    session = session.parent
  end
  return session
end

-- Restart (bar button, <leader>dR): the whole program, not a child session.
-- With no session, same as Run Again.
-- A session nvim-dap cannot replay from its config (C#: an attach to a
-- debug-server port that closes with the session) reruns through its
-- language module instead. Key = config type.
local RERUN = { ["easy-dotnet"] = "debugging.csharp" }

local function rerun_module(config)
  local mod = config and RERUN[config.type]
  return mod and require(mod) or nil
end

-- An in-place restart (adapters with supportsRestartRequest: Delve) keeps
-- the same nvim-dap session, and nvim-dap clears none of its stop state, so
-- it still believed the old goroutine was stopped. The restarted program's
-- first stop on ANOTHER goroutine then hit nvim-dap's
-- auto_continue_if_many_stopped ("already stopped, resume the new one"): the
-- breakpoint was skipped and the program could run to its end (measured on
-- Delve 1.27.2, same before the gaps work). Cleared when the restart is SENT,
-- so no adapter's reply order matters; the fields nvim-dap's own `continued`
-- handler clears.
local function forget_stop(session)
  for _, thread in pairs(session.threads or {}) do
    thread.stopped = false
  end
  session.stopped_thread_id = nil
  session.current_frame = nil
  vim.fn.sign_unplace(session.sign_group)
end

function M.restart()
  local session = dap().session()
  if not session then
    M.run_again()
    return
  end
  session = root(session)
  local lang = rerun_module(session.config)
  if lang then
    -- Stop, then start again once nvim-dap has closed the session.
    local key = "debugging_controls_restart"
    local function again()
      dap().listeners.after.event_terminated[key] = nil
      dap().listeners.after.disconnect[key] = nil
      vim.schedule(lang.rerun)
    end
    dap().listeners.after.event_terminated[key] = again
    dap().listeners.after.disconnect[key] = again
    M.stop()
    return
  end
  dap().set_session(session)
  if (session.capabilities or {}).supportsRestartRequest then
    forget_stop(session)
  end
  dap().restart()
end

-- Stop on an ATTACHED process detaches and leaves it running (GoLand / VS
-- Code style), for the adapters listed here. Key = config type.
-- Delve has no `terminate` request, so nvim-dap's Stop sends `disconnect`
-- with `terminateDebuggee = true`, and Delve kills an attached process only
-- when asked to. nvim-dap's own ExitPre handler already detaches attach
-- sessions this way when Neovim quits; Stop now matches it.
-- Launch sessions are killed as before. Node (js-debug) detaches by itself.
-- Remote Delve servers (`--accept-multiclient`) leave the program in the state
-- it is in, so a program stopped at a breakpoint stays stopped.
-- Rollback: empty this table.
local DETACH_ON_STOP = { go = true, delve = true }

-- A REMOTE dlv server (`mode = "remote"`, delve.lua) keeps the program halted
-- if it is stopped, and keeps every breakpoint this session set, after the
-- client leaves (measured on Delve 1.27.2). The next attach then stops at old
-- breakpoints, and a program halted at one stays halted for every user of it.
-- So Stop first clears this session's breakpoints on the server (line,
-- function and data breakpoints; the gutter keeps its own), resumes the
-- program if it is stopped, then detaches. The dlv server keeps running for
-- the next attach.
-- Needs `--accept-multiclient`: without it Delve ends the program and the
-- server on any disconnect (its rule, not ours).
-- Not covered: quitting Neovim mid-session (nvim-dap's own ExitPre detach)
-- leaves the program as it is.
-- Rollback: empty this table (Stop then detaches only, as Delve leaves it).
local RELEASE_REMOTE = { go = true, delve = true }
local STOP_ID = "debugging_detach" -- listener id, set only while a detaching Stop runs

-- Sends setBreakpoints with an empty list for every file that has
-- breakpoints, and clears function breakpoints, then calls done. Errors are
-- ignored: detaching matters more than a clean server.
local function clear_server_breakpoints(session, done)
  local pending = 1
  local function one_done()
    pending = pending - 1
    if pending == 0 then
      done()
    end
  end
  for bufnr in pairs(require("dap.breakpoints").get()) do
    local path = vim.api.nvim_buf_is_valid(bufnr) and vim.api.nvim_buf_get_name(bufnr) or ""
    if path ~= "" then
      pending = pending + 1
      session:request("setBreakpoints", { source = { path = path }, breakpoints = {} }, one_done)
    end
  end
  if session.capabilities and session.capabilities.supportsFunctionBreakpoints then
    pending = pending + 1
    session:request("setFunctionBreakpoints", { breakpoints = {} }, one_done)
  end
  if session.capabilities and session.capabilities.supportsDataBreakpoints then
    pending = pending + 1 -- Break on Value Change (data_breakpoints.lua)
    session:request("setDataBreakpoints", { breakpoints = {} }, one_done)
  end
  one_done()
end

local function release_remote(session, done)
  clear_server_breakpoints(session, function()
    if session.stopped_thread_id then
      session:request("continue", { threadId = session.stopped_thread_id }, function()
        done()
      end)
    else
      done()
    end
  end)
end

-- Stop (bar button, <leader>dt): the top-level session and its children.
function M.stop()
  local session = dap().session()
  if not session then
    return
  end
  session = root(session)
  dap().set_session(session)
  local config = session.config or {}
  if config.request == "attach" and DETACH_ON_STOP[config.type] then
    local pid = tonumber(config.processId)
    local remote = config.mode == "remote"
    local release = remote and RELEASE_REMOTE[config.type]
    local text = pid and ("Detached: process %d keeps running"):format(pid) or "Detached: the program keeps running"
    if remote then
      text = ("Detached from %s:%s: %s"):format(
        config.host or "127.0.0.1",
        config.port or 2345,
        release and "the program keeps running" or "the program is left as it is"
      )
    end
    local function detach()
      local listeners = dap().listeners
      -- A remote dlv started WITHOUT --accept-multiclient ends the program and
      -- itself on any disconnect. Only a multi-client server prints "leaving
      -- multi-client DAP server" while detaching, so the message follows that
      -- line rather than claiming the program still runs.
      local multi = false
      if remote then
        listeners.before.event_output[STOP_ID] = function(_, body)
          if
            body
            and type(body.output) == "string"
            and body.output:find("leaving multi-client DAP server", 1, true)
          then
            multi = true
          end
        end
      end
      -- Finish on terminate's on_done OR on Delve's `terminated` event, whichever
      -- comes first. Delve closes the socket right after its disconnect reply;
      -- nvim-dap handles the close at once but the reply only on the next tick,
      -- and closing drops the reply's callback, so on_done alone was sometimes
      -- never called (no message). The event is handled in order, after the
      -- output line above.
      local finished = false
      local function finish()
        if finished then
          return
        end
        finished = true
        listeners.before.event_output[STOP_ID] = nil
        listeners.after.event_terminated[STOP_ID] = nil
        if remote and not multi then
          text = ("Detached from %s:%s: the dlv server has ended (it was started without --accept-multiclient)"):format(
            config.host or "127.0.0.1",
            config.port or 2345
          )
        end
        vim.notify(text, vim.log.levels.INFO)
      end
      listeners.after.event_terminated[STOP_ID] = function(s)
        if s == session then
          finish()
        end
      end
      dap().terminate({
        hierarchy = true,
        disconnect_args = { terminateDebuggee = false },
        on_done = finish,
      })
    end
    if release then
      release_remote(session, vim.schedule_wrap(detach))
    else
      detach()
    end
    return
  end
  dap().terminate({ hierarchy = true })
end

-- <leader>dT: stop and close the debug panels (<leader>dt keeps them, to read
-- the output). Closing waits for the end: closing first would let the end
-- handler in layout.lua reopen the tray. With no session, close at once.
function M.stop_and_close()
  local layout = require("debugging.layout")
  if dap().session() then
    layout.close_on_end()
    M.stop()
  else
    layout.close_all()
  end
end

-- Run Again / <leader>dl: rerun the last session's RESOLVED config (the one
-- the adapter actually got). nvim-dap's run_last keeps the raw config and
-- re-expands `${file}` against whatever buffer is open now, so after stepping
-- into fmt/print.go "Run Again" tried to build print.go. Caveat: a config
-- that prompted (e.g. program arguments) reruns with the same answers; pick
-- it again from <leader>dC to be asked anew.
function M.run_again()
  local lang = rerun_module(status.config)
  if lang then
    lang.rerun()
  elseif status.config then
    dap().run(vim.deepcopy(status.config))
  else
    dap().run_last()
  end
end

_G._debugging_bar = {
  play = function()
    local session = dap().session()
    if session and not is_stopped(session) then
      dap().pause()
    else
      dap().continue()
    end
  end,
  step_over = function()
    dap().step_over()
  end,
  step_into = function()
    dap().step_into()
  end,
  step_out = function()
    dap().step_out()
  end,
  restart = function()
    M.restart()
  end,
  stop = function()
    if dap().session() then
      M.stop()
    else
      require("debugging.layout").close_all()
    end
  end,
  run = function()
    if status.ran then
      M.run_again()
    else
      dap().continue()
    end
  end,
}

local function button(hl, fn, icon)
  return ("%%#%s#%%0@v:lua._debugging_bar.%s@%s%s%s%%X%%*%s"):format(hl, fn, PAD, icon, PAD, DEAD)
end

function M.render(is_active)
  local icons = require("dapui.config").controls.icons
  local session = dap().session()
  local nc = is_active and "" or "NC"

  if not session then
    local label = status.ran and "Run Again" or "Run"
    local bar = button("DapUIPlayPause" .. nc, "run", icons.play .. " " .. label)
      .. button("DapUIStop" .. nc, "stop", icons.terminate .. " Close")
    if status.exit_code ~= nil then
      local hl = status.exit_code == 0 and "Comment" or "DiagnosticError"
      bar = bar .. ("%%#%s# exited (code %d)"):format(hl, status.exit_code)
    elseif status.ran then
      bar = bar .. "%#Comment# session ended"
    end
    return bar .. "%<"
  end

  local stopped = is_stopped(session)
  local function step_hl(group)
    if not stopped then
      return "DapUIUnavailable" .. nc
    end
    return group .. nc
  end

  return button("DapUIPlayPause" .. nc, "play", stopped and icons.play or icons.pause)
    .. button(step_hl("DapUIStepOver"), "step_over", icons.step_over)
    .. button(step_hl("DapUIStepInto"), "step_into", icons.step_into)
    .. button(step_hl("DapUIStepOut"), "step_out", icons.step_out)
    .. button("DapUIRestart" .. nc, "restart", icons.run_last)
    .. button("DapUIStop" .. nc, "stop", icons.terminate)
    .. "%<"
end

-- Draw the bar on every window showing the REPL tray in this tab.
--
-- Not via dap-ui's refresh_control_panel: that remembers ONE window id and
-- only re-learns it on BufWinEnter when it holds none. Its WinClosed check
-- runs while the window is still valid, so after the tray closes (Close,
-- <leader>du) the stale id survives, the next BufWinEnter is skipped, the
-- first refresh fails and clears it, and every later refresh is a no-op.
-- The bar then only changed on WinEnter/WinLeave of the tray: Pause and
-- greyed steps while stopped, after Close -> Run Again / Restart.
-- Cost: a scan of the current tab's windows on DAP events only.
function M.refresh()
  local current = vim.api.nvim_get_current_win()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "dap-repl" then
      pcall(vim.api.nvim_set_option_value, "winbar", M.render(win == current), { win = win })
    end
  end
end

function M.setup()
  require("dapui.controls").controls = M.render

  local key = "debugging_controls"
  local listeners = dap().listeners
  listeners.after.event_initialized[key] = function(session)
    status.ran, status.exit_code = true, nil
    status.config = vim.deepcopy(root(session).config)
  end
  listeners.after.event_exited[key] = function(_, body)
    status.exit_code = body and body.exitCode
  end

  -- Redraw on the events dap-ui uses, plus once a stop is fully processed:
  -- nvim-dap sets `stopped_thread_id` only after it refetched the thread
  -- list (every stop, see plugins/core.lua), i.e. after `event_stopped`.
  local function late_refresh()
    vim.schedule(M.refresh)
  end
  for _, event in ipairs({
    "event_initialized",
    "event_stopped",
    "event_continued",
    "event_exited",
    "event_terminated",
    "continue",
    "terminate",
    "restart",
    "disconnect",
    "threads",
    "stackTrace",
    "scopes",
  }) do
    listeners.after[event][key .. "_redraw"] = late_refresh
  end
end

return M
