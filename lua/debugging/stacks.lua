-- Call Stack (dap-ui "stacks" element) with collapsible goroutines/threads,
-- laid out like VS Code's Call Stack.
--
-- Upstream renders every thread with all its frames, has no way to fold a
-- thread, and writes `name file:line` as one run of text, so a long Go name
-- wrapped onto 2-3 lines in the sidebar. This replaces dap-ui's
-- `dapui.components.threads` (installed in plugins/ui.lua before
-- dapui.setup) and draws the frames itself.
--
--   ▾ ● Goroutine 44  handler.TestRecovery_Re…  PAUSED ON STEP
--         handler.TestRecovery_Repan…  handler_test.go   231
--         testing.tRunner                  testing.go  2036
--         runtime.goexit                 asm_arm64.s  1268   (dimmed)
--   ▸   Goroutine  1  testing.(*T).Run                PAUSED
--
--   * every goroutine Delve reports, system ones included (delve.lua
--     hideSystemGoroutines = false, VS Code's default); the stopped one is
--     listed first, marked ● and expanded, the rest follow by id, collapsed
--   * a status per goroutine, VS Code's wording: PAUSED, PAUSED ON
--     BREAKPOINT / STEP / PANIC (the stopped one), RUNNING; cut to the reason
--     alone (STEP) when the panel is narrow
--   * frames in columns: function, file, line; each cut with "…" to the
--     panel width so nothing wraps. Runtime frames are dimmed
--     (DebugStackSubtle); t hides / shows them for that goroutine
--   * double-click (or <CR> / za) on a goroutine line toggles it; your choice is
--     kept per goroutine id until the session ends
--   * double-click (or <CR> / o) on a frame jumps to it and repoints Variables
--   * K on a frame or goroutine row, or the mouse resting on it (through
--     config/mouse-hover.lua), shows a float with the full function name and
--     file:line, since the row cuts them. It closes when the cursor / mouse
--     leaves the row. Rows are remembered per render (row_info below).
--     Trade-off: the hover float opens below the pointer and can cover a
--     few rows until the mouse moves off the row
--   * s groups goroutines by function (Go): one row per function with its
--     count, e.g. `▸   net/http.(*conn).serve  ×912`, opening onto its
--     goroutines. Automatic above GROUP_AUTO goroutines; s switches it on or
--     off for the session. The function is the one Delve names each goroutine
--     with (its "user location": topmost non-runtime frame, or the runtime
--     one for a system goroutine), so grouping costs no request. The stopped
--     goroutine's group comes first and is open; the rest by count, then
--     name. A function with one goroutine stays a plain row. Inside a group
--     a row shows only what differs (id, pprof labels, status).
--     Note: Delve lists at most 1024 goroutines per stop (its DAP server's
--     maxGoroutines), so groups count those, like the flat list. When it
--     cuts the list, a dim row on top says so ("first 1024 goroutines only").
--   * with more than one debug session (Node: js-debug runs your program in
--     child sessions), a sessions list heads the panel, as in VS Code's Call
--     Stack; double-click (or <CR> / o) on one switches to it. With a single
--     session (Go always) nothing is added.
--
-- Cost: runs when the panel re-renders (stop, step, expand), one line per
-- goroutine plus one per frame of an EXPANDED goroutine; a collapsed
-- goroutine fetches no frames. Grouping adds one pass over the list and
-- draws fewer rows. Never on keystrokes.
--
-- Same factory signature as upstream: function(client, send_ready).
--
-- !! WARNING: replaces a dap-ui INTERNAL module (not a public API) !!
-- Depends on, at the nvim-dap-ui commit pinned in lazy-lock.json:
--   * `dapui.components.threads` being required by the stacks element as a
--     factory `function(client, send_ready) -> { render(canvas, indent) }`
--   * the canvas API: write, add_mapping, length
--   * client.session.{threads,current_frame,stopped_thread_id},
--     client.request.stackTrace, client.lib.jump_to_frame (the same calls
--     upstream's lua/dapui/components/frames.lua makes)
--   * client.listen.{threads,stopped,scopes,terminated,exited,disconnect}
-- After updating nvim-dap-ui: start a Go session and open Call Stack. If it
-- is empty or errors, compare with upstream lua/dapui/components/threads.lua
-- and frames.lua. Rollback: delete the `package.loaded["dapui.components.threads"]`
-- line in plugins/ui.lua (stock Call Stack, no collapsing).

local config = require("dapui.config")
local util = require("dapui.util")
local values = require("debugging.values")

local width_of = vim.fn.strdisplaywidth

-- `text` cut or right-padded to exactly `w` cells.
local function cell(text, w)
  text = values.fit(text, w)
  return text .. string.rep(" ", w - width_of(text))
end

-- `text` cut or left-padded to exactly `w` cells (numbers, file names).
local function rcell(text, w)
  text = values.fit(text, w)
  return string.rep(" ", w - width_of(text)) .. text
end

-- Runtime frames, dimmed: Delve hints `subtle` for runtime frames of a user
-- goroutine, and nothing for a system goroutine's (they are all runtime).
local function is_runtime(frame)
  return frame.presentationHint == "subtle" or frame.name:match("^runtime[%.]") ~= nil
end

-- Every live session, parents before their children, with nesting depth.
-- `children` is an nvim-dap Session field (not in :h dap-session); without
-- it only top-level sessions are listed.
local function all_sessions()
  local list = {}
  local function add(s, depth)
    list[#list + 1] = { session = s, depth = depth }
    local kids = type(s.children) == "table" and vim.tbl_values(s.children) or {}
    table.sort(kids, function(a, b)
      return a.id < b.id
    end)
    for _, child in ipairs(kids) do
      add(child, depth + 1)
    end
  end
  local roots = vim.tbl_values(require("dap").sessions())
  table.sort(roots, function(a, b)
    return a.id < b.id
  end)
  for _, s in ipairs(roots) do
    add(s, 0)
  end
  return list
end

-- Delve names goroutines `* [Go 7 user:42] main.worker (Thread 3575)`:
-- `*` marks the selected one (drawn as ● here), pprof labels sit inside the
-- brackets (kept, after the function), and `(Thread N)` only says it was on
-- an OS thread when stopped. Returns id, function, labels; names that don't
-- match (other adapters' threads, Delve's "Unreadable goroutine") come back
-- as the function with no id.
local function parse_name(name)
  local id, labels, fn = name:match("^%*? ?%[Go (%d+)(.-)%] (.-)$")
  if not id then
    return nil, name, ""
  end
  return id, (fn:gsub(" %(Thread %d+%)$", "")), vim.trim(labels)
end

-- A generic function's frame is named after the compiler's shape types:
-- `store.(*Store[go.shape.string,go.shape.struct { ...every field... }]).Get`,
-- which filled the row with noise. The row shows `store.(*Store[…]).Get`
-- (GoLand style); K on the row still has Delve's full name. %b[] matches
-- balanced brackets, so `[]string` inside the struct does not end the group.
-- Rows without `go.shape.` skip the gsub.
local function short_fn(name)
  if not name:find("go.shape.", 1, true) then
    return name
  end
  return (name:gsub("%b[]", function(group)
    return group:find("go.shape.", 1, true) and "[…]" or nil
  end))
end

local M = {}

-- Grouping (s). nil = automatic: grouped when Delve lists more than
-- GROUP_AUTO goroutines; true / false = the user's choice, until the session
-- ends. `view` is what the last render did, for the s message.
local GROUP_AUTO = 50
local GROUP_PAD = 2 -- a group's goroutines sit one fold level in
local group_choice = nil ---@type boolean?
local view = { go = false, grouped = false }
local redraw = nil ---@type fun()?

-- What the last render drew per buffer line, for the K / hover float:
-- { name = full function name, where = path:line or goroutine status }.
-- Swapped in whole at the end of a render, so a lookup never sees half a list.
local row_info = {} ---@type table<integer, { name: string, where: string }>

function M.new(client, send_ready)
  local rows_next = {} -- filled during a render, becomes row_info when it ends
  local _threads = nil
  local expanded = {} ---@type table<integer, boolean> user choice per thread id
  local hide_runtime = {} ---@type table<integer, boolean> t, per thread id
  local stop = {} ---@type { reason?: string, description?: string } last stopped event
  local group_open = {} ---@type table<string, boolean> user choice per group (function name)
  local capped, capped_next = nil, nil ---@type integer?, integer?
  local reveal = false -- a new stop: open the stopped goroutine's group once
  redraw = send_ready

  -- Delve loads at most 1024 goroutines per threads request and says so only
  -- as a console line ("Too many goroutines, only loaded 1024"), sent right
  -- before that request's reply. Kept for the reply, which the panel shows
  -- as a hint row. A string match per output event; nothing else.
  client.listen.output(function(body)
    local n = body and type(body.output) == "string" and body.output:match("^Too many goroutines, only loaded (%d+)")
    if n then
      capped_next = tonumber(n)
    end
  end)
  client.listen.threads(function(args)
    _threads = args.response.threads
    capped, capped_next = capped_next, nil
  end)
  client.listen.stopped(function(body)
    stop = { reason = body and body.reason, description = body and body.description }
    reveal = true
  end)
  client.listen.scopes(function()
    send_ready()
  end)

  local on_exit = function()
    _threads = nil
    expanded, hide_runtime, stop, group_open = {}, {}, {}, {}
    group_choice, capped, capped_next = nil, nil, nil
    send_ready()
  end
  client.listen.terminated(on_exit)
  client.listen.exited(on_exit)
  client.listen.disconnect(on_exit)

  -- Switch: make it current, fetch its threads (the list above is fed by
  -- `threads` responses), then focus its frame so Variables follow.
  local function switch(s)
    local dap = require("dap")
    dap.set_session(s)
    s:request("threads", nil, function()
      vim.schedule(function()
        if dap.session() == s and s.current_frame then
          dap.focus_frame()
        end
        send_ready()
      end)
    end)
  end

  ---@param canvas dapui.Canvas
  local function render_sessions(canvas)
    local list = package.loaded["dap"] and all_sessions() or {}
    if #list < 2 then
      return
    end
    local current = require("dap").session()
    for _, item in ipairs(list) do
      local s = item.session
      local line = math.max(canvas:length(), 1)
      local is_current = current ~= nil and s.id == current.id
      canvas:write(string.rep(" ", item.depth * config.render.indent))
      canvas:write(is_current and "▸ " or "  ", { group = "DapUIDecoration" })
      canvas:write(s.config.name or ("session " .. s.id), { group = is_current and "DapUIStoppedThread" or "DapUIThread" })
      canvas:write(s.stopped_thread_id and "  paused" or "  running", { group = "DapUIDecoration" })
      canvas:write("\n")
      canvas:add_mapping("expand", function()
        switch(s)
      end, { line = line })
      canvas:add_mapping("open", function()
        switch(s)
      end, { line = line })
    end
    canvas:write("\n")
  end

  -- VS Code's wording: a thread is "Paused on <description or reason>" when
  -- it is the one that stopped, "Paused" when it stopped with it (Delve
  -- stops all goroutines), "Running" otherwise. Short form: the reason alone.
  local function status(id, stopped_id)
    if not stopped_id then
      return "RUNNING", "RUNNING"
    end
    local what = id == stopped_id and (stop.description or stop.reason)
    if not what or what == "" or what == "unknown" then
      return "PAUSED", "PAUSED"
    end
    what = what:upper()
    return "PAUSED ON " .. what, what
  end

  local function fetch_frames(thread_id)
    local threads = client.session and client.session.threads
    if not threads or not threads[thread_id] then
      return nil
    end
    local frames = threads[thread_id].frames
    if not frames then
      local ok, response = pcall(client.request.stackTrace, { threadId = thread_id })
      frames = ok and response.stackFrames or nil
    end
    return frames
  end

  -- Frames of one goroutine, in columns: function (cut), file, line.
  ---@param canvas dapui.Canvas
  local function render_frames(canvas, thread_id, indent, width)
    local frames = fetch_frames(thread_id)
    if not frames then
      return
    end
    if hide_runtime[thread_id] then
      frames = vim.tbl_filter(function(f)
        return not is_runtime(f)
      end, frames)
    end
    local current = client.session and client.session.current_frame
    local current_id = current and current.id

    local rows, file_w, line_w = {}, 0, 0
    for _, frame in ipairs(frames) do
      local file = frame.source and util.pretty_name(frame.source.name or frame.source.path or "") or ""
      local line = (frame.line or 0) > 0 and tostring(frame.line) or ""
      file_w, line_w = math.max(file_w, width_of(file)), math.max(line_w, #line)
      rows[#rows + 1] = { frame = frame, file = file, line = line }
    end
    -- Two blank cells (frames line up under "Goroutine"), then name, file,
    -- line with a one-cell gap each. The current frame is marked by its name
    -- colour only: dap-ui's current_frame icon is a chevron and read as
    -- "expandable" next to the fold icons. The name keeps at least 12 cells: the file column
    -- shrinks (cut with "…") before it does.
    local room = width - indent - 2
    local name_w = room - file_w - line_w - 2
    if name_w < 12 then
      file_w = math.max(room - line_w - 2 - 12, 0)
      name_w = room - file_w - line_w - 2
    end

    for _, row in ipairs(rows) do
      local frame = row.frame
      local src = frame.source or {}
      local path = src.path or src.name
      rows_next[canvas:length()] = {
        name = frame.name,
        where = path and (vim.fn.fnamemodify(path, ":~:.") .. (row.line ~= "" and (":" .. row.line) or ""))
          or "(no source)",
      }
      local is_current = frame.id == current_id
      local dim = is_runtime(frame) and not is_current
      canvas:write(string.rep(" ", indent))
      canvas:write("  ")
      canvas:write(
        cell(short_fn(frame.name), name_w),
        { group = dim and "DebugStackSubtle" or is_current and "DapUICurrentFrameName" or "DapUIFrameName" }
      )
      if file_w > 0 then
        canvas:write(" " .. rcell(row.file, file_w), { group = dim and "DebugStackSubtle" or "DapUISource" })
      end
      canvas:write(" " .. rcell(row.line, line_w), { group = dim and "DebugStackSubtle" or "DapUILineNumber" })
      local jump = util.partial(client.lib.jump_to_frame, frame, true)
      canvas:add_mapping("open", jump)
      canvas:add_mapping("expand", jump) -- double-click / <CR> on a frame opens it
      canvas:write("\n")
    end
  end

  return {
    ---@param canvas dapui.Canvas
    render = function(canvas, indent)
      rows_next = {}
      render_sessions(canvas)
      local threads = _threads -- may be wiped during render
      local session = client.session
      if not threads or not session then
        row_info = rows_next
        return
      end
      indent = indent or 0
      local stopped_id = session.stopped_thread_id
      -- Same slack as Variables: a row that fits exactly must not wrap.
      local width = require("debugging.variables").panel_width("dapui_stacks") - 1

      local function is_open(id)
        if expanded[id] ~= nil then
          return expanded[id]
        end
        return id == stopped_id
      end

      -- Stopped goroutine first, then the rest by id.
      local order = vim.list_extend({}, threads)
      table.sort(order, function(a, b)
        if (a.id == stopped_id) ~= (b.id == stopped_id) then
          return a.id == stopped_id
        end
        return a.id < b.id
      end)
      local id_w = 0
      for _, thread in ipairs(order) do
        id_w = math.max(id_w, #(parse_name(thread.name) or ""))
      end

      -- One goroutine row (and its frames when open). `pad` cells in front:
      -- 0, or GROUP_PAD inside a group, where the function is on the group
      -- row and the goroutine row shows only its labels.
      local function render_thread(thread, pad)
        local id = thread.id
        local open = is_open(id)
        local is_stopped = id == stopped_id
        local gid, fn, labels = parse_name(thread.name)
        local label = gid and ("Goroutine " .. rcell(gid, id_w) .. "  ") or ""
        local name = fn .. (labels ~= "" and ("  " .. labels) or "")
        local shown = pad > 0 and labels or (short_fn(fn) .. (labels ~= "" and ("  " .. labels) or ""))

        -- Fold icon, ● for the stopped one, label, function, status at the
        -- right edge. The status drops to its short form, then away, before
        -- the function name gets narrower than 12 cells. At the default 46
        -- columns that cuts the stopped goroutine's name (`main.demoFa…`) to
        -- keep its status: the full name is on the frame row right below.
        local fixed = pad + 2 + 2 + width_of(label) + 1
        local long, short = status(id, stopped_id)
        local state = long
        if width - fixed - width_of(state) < 12 then
          state = short
        end
        if width - fixed - width_of(state) < 12 then
          state = ""
        end
        local name_w = width - fixed - width_of(state)

        rows_next[canvas:length()] = { name = (gid and ("Goroutine " .. gid .. "  ") or "") .. name, where = long }
        canvas:write(string.rep(" ", pad))
        canvas:write(open and config.icons.expanded or config.icons.collapsed, { group = "DapUIDecoration" })
        canvas:write(" ")
        canvas:write(is_stopped and "● " or "  ", { group = "DebugStackStopped" })
        canvas:write(label .. cell(shown, name_w), { group = is_stopped and "DapUIStoppedThread" or "DapUIThread" })
        if state ~= "" then
          canvas:write(" " .. state, { group = is_stopped and "DebugStackStopped" or "DebugStackStatus" })
        end
        canvas:add_mapping("expand", function()
          expanded[id] = not is_open(id)
          send_ready()
        end)
        canvas:add_mapping("toggle", function()
          hide_runtime[id] = not hide_runtime[id]
          send_ready()
        end)
        canvas:write("\n")

        if open then
          render_frames(canvas, id, indent + pad + config.render.indent + 1, width)
        end
      end

      -- Group row: fold icon, ● when the stopped goroutine is in it, the
      -- function, its count at the right edge.
      local function render_group(group)
        local open = group_open[group.fn]
        if open == nil then
          open = group.stopped
        end
        local count = "×" .. #group.threads
        local name_w = math.max(width - 2 - 2 - 1 - width_of(count), 1)
        rows_next[canvas:length()] = { name = group.fn, where = #group.threads .. " goroutines" }
        canvas:write(open and config.icons.expanded or config.icons.collapsed, { group = "DapUIDecoration" })
        canvas:write(" ")
        canvas:write(group.stopped and "● " or "  ", { group = "DebugStackStopped" })
        canvas:write(
          cell(short_fn(group.fn), name_w),
          { group = group.stopped and "DapUIStoppedThread" or "DapUIThread" }
        )
        canvas:write(" " .. count, { group = "DebugStackStatus" })
        canvas:add_mapping("expand", function()
          group_open[group.fn] = not open
          send_ready()
        end)
        canvas:write("\n")
        if open then
          for _, thread in ipairs(group.threads) do
            render_thread(thread, GROUP_PAD)
          end
        end
      end

      local go = id_w > 0 -- Delve's `[Go N]` names; other adapters' threads are never grouped
      local grouped = go and (group_choice == nil and #order > GROUP_AUTO or group_choice == true)
      view = { go = go, grouped = grouped }
      if go and capped then
        -- On top: at the bottom of a 1024-row list nobody would see it.
        rows_next[canvas:length()] = {
          name = "Delve lists at most " .. capped .. " goroutines per stop",
          where = "the rest are not shown, and f / s see only these",
        }
        canvas:write(cell("  Delve: first " .. capped .. " goroutines only", width), { group = "DebugStackStatus" })
        canvas:write("\n")
      end
      if not grouped then
        for _, thread in ipairs(order) do
          render_thread(thread, 0)
        end
      else
        -- `order` is stopped first, then by id, so each group keeps that order.
        local groups, by_fn = {}, {}
        for _, thread in ipairs(order) do
          local _, fn = parse_name(thread.name)
          local group = by_fn[fn]
          if not group then
            group = { fn = fn, threads = {}, stopped = false }
            by_fn[fn], groups[#groups + 1] = group, group
          end
          group.threads[#group.threads + 1] = thread
          group.stopped = group.stopped or thread.id == stopped_id
        end
        -- A group closed by hand stays closed across stops, but not when the
        -- program stops inside it: that would hide where it stopped.
        -- Consumed only once the stopped goroutine is in the list: a render
        -- can run between the stop and Delve's new goroutine list.
        if reveal then
          for _, group in ipairs(groups) do
            if group.stopped then
              group_open[group.fn], reveal = nil, false
            end
          end
        end
        table.sort(groups, function(a, b)
          if a.stopped ~= b.stopped then
            return a.stopped
          end
          if #a.threads ~= #b.threads then
            return #a.threads > #b.threads
          end
          return a.fn < b.fn
        end)
        for _, group in ipairs(groups) do
          if #group.threads == 1 then
            render_thread(group.threads[1], 0)
          else
            render_group(group)
          end
        end
      end
      row_info = rows_next
    end,
  }
end

-- Float text for buffer line `lnum` of Call Stack, or nil when that row is
-- not a frame or goroutine. A fenced block, so `*` in `(*T).Run` is not read
-- as markdown emphasis by the hover popup.
function M.row_lines(lnum)
  local info = row_info[lnum]
  return info and { "```text", info.name, info.where, "```" } or nil
end

-- s in Call Stack: group goroutines by function, or list them one per row.
function M.toggle_groups()
  if not view.go then
    vim.notify("Goroutine groups: Go debug sessions only", vim.log.levels.INFO)
    return
  end
  group_choice = not view.grouped
  vim.notify(group_choice and "Call Stack: goroutines grouped by function" or "Call Stack: one row per goroutine")
  if redraw then
    redraw()
  end
end

-- K / <leader>k in Call Stack. open_floating_preview closes it on CursorMoved, so it goes
-- away when the cursor leaves the row; K twice enters it (like LSP hover).
function M.peek()
  local lines = M.row_lines(vim.fn.line("."))
  if lines then
    vim.lsp.util.open_floating_preview(lines, "markdown", { border = "rounded", focus_id = "debug_stack_row" })
  end
end

function M.setup()
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("debugging_stacks_peek", { clear = true }),
    pattern = "dapui_stacks",
    callback = function(args)
      for _, key in ipairs({ "K", "<leader>k" }) do
        vim.keymap.set("n", key, M.peek, { buffer = args.buf, desc = "Show full frame / goroutine" })
      end
      -- Goroutine filter, done by Delve (debugging/goroutine_filter.lua). Replace native f / F
      -- (find a character in the line), cursor motions only in this read-only panel. Rollback: delete.
      vim.keymap.set("n", "f", function()
        require("debugging.goroutine_filter").prompt()
      end, { buffer = args.buf, nowait = true, desc = "Filter goroutines" })
      vim.keymap.set("n", "F", function()
        require("debugging.goroutine_filter").clear()
      end, { buffer = args.buf, nowait = true, desc = "Clear goroutine filter" })
      -- Replaces native s (substitute a character), which a read-only panel cannot do. Rollback: delete.
      vim.keymap.set("n", "s", M.toggle_groups, { buffer = args.buf, nowait = true, desc = "Group goroutines" })
    end,
  })
end

-- Callable like upstream's module: require("dapui.components.threads")(client, send_ready)
return setmetatable(M, {
  __call = function(_, ...)
    return M.new(...)
  end,
})
