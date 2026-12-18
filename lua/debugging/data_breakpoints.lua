-- Data breakpoints ("Break on Value Change", VS Code): `b` on a row of
-- Variables or Watches (or the right-click entry there) stops the program
-- the next time that value is WRITTEN, wherever the write happens. `b` on the
-- same row again removes it. They show in <leader>dM.
--
-- Delve 1.27.2 (measured on macOS arm64): hardware watchpoints, set by
-- expression in the selected frame (`dataBreakpointInfo` -> `setDataBreakpoints`,
-- which always takes the FULL list). Limits it reports and we pass on as a
-- message: only addressable values of a fixed size (ints, bools, pointers,
-- struct fields of those; not strings, slices or maps as a whole), no
-- duplicates, few slots (the CPU's watch registers), and only while the program
-- is stopped. The stop lands on the line AFTER the write (the CPU reports it
-- once the write is done), and Call Stack says "Paused on data breakpoint".
--
-- Session only, as in VS Code (Delve says `canPersist = false`): they end with
-- the session and are not saved.
--
-- Out of scope: a watched LOCAL is dropped by Delve without any event when its
-- function returns. Sending the full list again would make Delve watch
-- whatever variable has that name in the frame at hand, so while data
-- breakpoints exist the list is re-sent on every stop and checked: a watch that
-- Delve had to create anew (a new id) or cannot set any more is removed here
-- too, with a message. One request per stop, only while the list is not empty.
--
-- Nvim-dap never sends setDataBreakpoints itself, so it cannot clobber the list.
-- Rollback: delete the `b` keymap line in copy.lua `M.setup` and the "Break on
-- Value Change" item in menu.lua.

local M = {}

local ID = "debugging_data_breakpoints"

---@class debugging.DataBreakpoint
---@field expr string what the user watched, e.g. `a.Balance`
---@field dataId string Delve's id: `goroutine,frame,expression`
---@field id? integer Delve's breakpoint id once set
---@field file? string where it was set (for the breakpoint list)
---@field line? integer

local state = { session = nil, list = {} } ---@type { session: table?, list: debugging.DataBreakpoint[] }

local function dap()
  return require("dap")
end

local listen -- defined below (sync and listen call each other)

local function reset()
  state.session, state.list = nil, {}
  listen(false)
end

local function payload(list)
  return {
    breakpoints = vim.tbl_map(function(entry)
      return { dataId = entry.dataId, accessType = "write" }
    end, list),
  }
end

-- Sends the whole list and keeps only what Delve set as before. on_done(ok)
-- runs on the main loop; ok is false when an entry was dropped. Only the
-- entries SENT are judged: one added (b) while this reply was on its way is
-- left to its own sync.
local function sync(session, on_done)
  local sent = vim.list_slice(state.list)
  session:request("setDataBreakpoints", payload(sent), function(err, res)
    vim.schedule(function()
      if state.session ~= session then
        return
      end
      if err then
        vim.notify("Data breakpoints: " .. tostring(err.message or err), vim.log.levels.WARN)
        if on_done then
          on_done(false)
        end
        return
      end
      local drop, refused, removed = {}, {}, {}
      local got = res and res.breakpoints or {}
      for i, entry in ipairs(sent) do
        local bp = got[i] or {}
        if not bp.verified then
          drop[entry] = true
          local list = entry.id and removed or refused
          list[#list + 1] = ("%s (%s)"):format(entry.expr, bp.message or "not set")
        elseif entry.id and bp.id ~= entry.id then
          drop[entry] = true
          removed[#removed + 1] = ("%s (out of scope)"):format(entry.expr)
        else
          entry.id = bp.id
        end
      end
      if next(drop) then
        state.list = vim.tbl_filter(function(entry)
          return not drop[entry]
        end, state.list)
        -- Tell Delve too: it may have just set a dropped one on another variable.
        session:request("setDataBreakpoints", payload(state.list), function() end)
      end
      if #refused > 0 then
        vim.notify("Can't break on value change: " .. table.concat(refused, ", "), vim.log.levels.WARN)
      end
      if #removed > 0 then
        vim.notify("Data breakpoint removed: " .. table.concat(removed, ", "), vim.log.levels.WARN)
      end
      if #state.list == 0 then
        listen(false)
      end
      if on_done then
        on_done(next(drop) == nil)
      end
    end)
  end)
end

local function on_stopped(session, body)
  if state.session ~= session or #state.list == 0 then
    return
  end
  if body and body.reason == "data breakpoint" then
    local names = vim.tbl_map(function(entry)
      return entry.expr
    end, state.list)
    vim.notify(
      #names == 1 and ("Value changed: " .. names[1]) or ("Value changed: one of " .. table.concat(names, ", ")),
      vim.log.levels.INFO
    )
  end
  sync(session)
end

local function on_end(session)
  if state.session == session then
    reset()
  end
end

function listen(on)
  local l = dap().listeners
  l.after.event_stopped[ID] = on and on_stopped or nil
  l.after.event_terminated[ID] = on and on_end or nil
  l.after.event_exited[ID] = on and on_end or nil
  l.before.disconnect[ID] = on and on_end or nil
end

local function find(data_id)
  for i, entry in ipairs(state.list) do
    if entry.dataId == data_id then
      return i
    end
  end
end

-- `b` / right-click in Variables or Watches: add or remove the row's watch.
function M.toggle()
  local session = package.loaded["dap"] and dap().session()
  if not session then
    vim.notify("Break on Value Change: no debug session", vim.log.levels.INFO)
    return
  end
  if not (session.capabilities or {}).supportsDataBreakpoints then
    vim.notify("Break on Value Change: this debugger does not support it", vim.log.levels.INFO)
    return
  end
  if not session.stopped_thread_id or not session.current_frame then
    vim.notify("Break on Value Change: pause the program first", vim.log.levels.INFO)
    return
  end
  if state.session ~= session then
    state.session, state.list = session, {}
  end
  local frame = session.current_frame
  require("debugging.copy").expression("Break on Value Change", function(expr)
    session:request("dataBreakpointInfo", { name = expr, frameId = frame.id }, function(err, info)
      vim.schedule(function()
        if err or not info or not info.dataId then
          local why = err and (err.message or tostring(err)) or (info and info.description) or "not available"
          vim.notify(("Break on Value Change: %s: %s"):format(expr, why), vim.log.levels.WARN)
          return
        end
        local at = find(info.dataId)
        if at then
          table.remove(state.list, at)
          sync(session, function()
            vim.notify("Stopped watching " .. expr, vim.log.levels.INFO)
          end)
          return
        end
        local source = frame.source and frame.source.path
        state.list[#state.list + 1] = { expr = expr, dataId = info.dataId, file = source, line = frame.line }
        listen(true)
        sync(session, function(ok)
          if ok then
            vim.notify(("Break when %s changes"):format(expr), vim.log.levels.INFO)
          end
        end)
      end)
    end)
  end, "Nothing to watch on this row")
end

-- The current session's data breakpoints, for the breakpoint list
-- (debugging/list.lua): snacks picker items.
function M.items()
  local session = package.loaded["dap"] and dap().session()
  if not session or state.session ~= session then
    return {}
  end
  local items = {}
  for _, entry in ipairs(state.list) do
    local comment = "on change: " .. entry.expr
    items[#items + 1] = {
      file = entry.file,
      pos = entry.line and { entry.line, 0 } or nil,
      comment = comment,
      text = ("%s %s"):format(entry.file or "", comment),
    }
  end
  return items
end

-- A copy of the current list (tests).
function M.list()
  return vim.deepcopy(state.list)
end

return M
