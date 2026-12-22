-- nvim-dap: keys, listeners and Delve hooks on top of LazyVim's `dap.core`.
--
-- Nothing new is installed. Every hook runs at a debug-session boundary or on
-- a breakpoint action, never on a hot editor path. The only startup work is
-- the breakpoint-restore autocmd (see debugging/breakpoints.lua).

-- Jump to a dap-ui panel. If it's on screen its window is focused; otherwise
-- it opens as a float with the same contents and mappings (Watches and
-- Breakpoints are not in the default layout, so they always float until used).
local function focus_element(name)
  return function()
    local ft = "dapui_" .. name
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == ft then
        vim.api.nvim_set_current_win(win)
        return
      end
    end
    require("dapui").float_element(name, { enter = true })
  end
end

local function toggle_breakpoint()
  -- On a disabled breakpoint (breakpoints.lua) this removes it, as a click does.
  if require("debugging.breakpoints").remove_disabled(vim.api.nvim_get_current_buf(), vim.fn.line(".")) then
    return
  end
  require("dap").toggle_breakpoint()
  require("debugging.breakpoints").save()
end

return {
  -- Breakpoint signs, JetBrains-style and kept quiet: one shape (a dot), the colour says
  -- what it is. Red = breakpoint, red ◉ = condition (a hit count alone stays a plain dot), yellow = log point
  -- (doesn't stop), hollow red = rejected by the adapter. Disabled / muted ones are a hollow
  -- grey dot (debugging/breakpoints.lua). Stopped keeps LazyVim's arrow. LazyVim's dap.core
  -- defines the signs from these icons when nvim-dap loads; colours link to diagnostic groups,
  -- so they follow the theme. Small dots (Octicons dot-fill / dot, ~half a cell, like VS Code's
  -- gutter dot): Font Awesome's circle filled the whole cell and looked heavy. The conditional
  -- one is the text fisheye ◉ at the same size (no small "dot with ?" glyph exists).
  -- Breakpoint dot sized like JetBrains' (~0.6 of the line height; Myo, 2026-11-29): the
  -- Octicons dot (0.50) read too small in Ghostty, Material `circle` (0.84) and Font
  -- Awesome's (0.92) too heavy. Material `record` is the only plain filled dot in between
  -- (0.59; all 10,617 Nerd Font glyphs scanned). Its disabled twin is in breakpoints.lua.
  -- The log point keeps the smaller dot (Myo: "other icons are ok").
  {
    "LazyVim/LazyVim",
    opts = {
      icons = {
        dap = {
          Breakpoint = { "\u{f044a} ", "DiagnosticError" },
          BreakpointCondition = { "\u{25c9} ", "DiagnosticError" },
          LogPoint = { "\u{f444} ", "DiagnosticWarn" },
          BreakpointRejected = { "\u{f4c3} ", "DiagnosticError" },
        },
      },
    },
  },
  {
    "mfussenegger/nvim-dap",
    -- Pinned: :Lazy update skips it (README "Upstream internals"). To update on
    -- purpose, remove this line, update, run the README checks, put it back.
    pin = true,
    init = function()
      require("debugging.breakpoints").setup()
      -- Gutter click -> breakpoint (a normal-mode <LeftMouse> mapping) and
      -- the right-click debug entries (MenuPopup). Neither loads nvim-dap.
      vim.api.nvim_create_autocmd("User", {
        pattern = "VeryLazy",
        once = true,
        callback = function()
          require("debugging.mouse").setup()
          require("debugging.menu").setup()
        end,
      })
    end,
    -- stylua: ignore
    keys = {
      -- Same action as LazyVim's, plus an immediate save so a crash can't lose it.
      -- dd = set / remove, db = disable / enable (Myo's choice 2026-11-23; LazyVim has db = toggle).
      { "<leader>dd", toggle_breakpoint, desc = "Toggle Breakpoint" },
      -- Panels. In Call Stack: `o` on a frame jumps to it and repoints
      -- Variables at that frame, `t` toggles runtime-internal frames.
      { "<leader>dG", focus_element("stacks"), desc = "Goroutines / Call Stack" },
      { "<leader>dv", focus_element("scopes"), desc = "Variables" },
      { "<leader>dW", focus_element("watches"), desc = "Watches" },
      { "<leader>dp", focus_element("breakpoints"), desc = "Breakpoints List" },
      -- Hidden by default: unreadable `~r0` rows, empty scopes, channel
      -- runtime fields (debugging/values.lua). Until Neovim restarts.
      { "<leader>dH", function() require("debugging.values").toggle_details() end, desc = "Show/Hide Debug Details" },
      -- Breakpoint list as a picker (same UI as <leader>xd / xD): m = markers,
      -- lowercase = this file, uppercase = project.
      { "<leader>dm", function() require("debugging.list").open("file") end, desc = "Breakpoints (current file)" },
      -- ]r / [r: walk every breakpoint of the project (Myo's keys 2026-12-17; ]b/[b are buffers,
      -- ]B/[B bufferline, ]p/[p native paste). Rollback: delete these two lines.
      { "]r", function() require("debugging.breakpoints").jump(1, vim.v.count1) end, desc = "Next Breakpoint" },
      { "[r", function() require("debugging.breakpoints").jump(-1, vim.v.count1) end, desc = "Prev Breakpoint" },
      { "<leader>dM", function() require("debugging.list").open("project") end, desc = "Breakpoints (project)" },
      -- Swapped vs LazyVim (dc = continue, dC = run to cursor): Run to Cursor
      -- is used more while stepping, so it gets the unshifted key. With no
      -- session it has nothing to run, so dc starts one, the same as dC.
      {
        "<leader>dc",
        function()
          local dap = require("dap")
          if dap.session() then
            dap.run_to_cursor()
          else
            dap.continue()
          end
        end,
        desc = "Start / Run to Cursor",
      },
      { "<leader>dC", function() require("dap").continue() end, desc = "Run/Continue" },
      -- LazyVim: dB = condition. Clearing a file is more frequent, so dB clears
      -- and the condition prompt moves to dn. Condition / hit count are lowercase (dn / dh, no
      -- Shift); the log point stays dL because dl is Run Last, used far more often.
      { "<leader>dB", function() require("debugging.breakpoints").clear_buffer() end, desc = "Clear Breakpoints (File)" },
      { "<leader>dX", function() require("debugging.breakpoints").clear_all() end, desc = "Clear Breakpoints (Project)" },
      { "<leader>dn", function() require("debugging.prompts").condition() end, desc = "Breakpoint Condition" },
      { "<leader>dh", function() require("debugging.prompts").hit_condition() end, desc = "Breakpoint Hit Condition" },
      { "<leader>dL", function() require("debugging.prompts").log_point() end, desc = "Log Point" },
      { "<leader>dF", function() require("debugging.delve").toggle_fn_breakpoint() end, desc = "Toggle Function Breakpoint" },
      -- JetBrains "Disable breakpoint" / "Mute Breakpoints" (breakpoints.lua).
      { "<leader>db", function() require("debugging.breakpoints").toggle_enabled(vim.api.nvim_get_current_buf(), vim.fn.line(".")) end, desc = "Disable/Enable Breakpoint" },
      { "<leader>dD", function() require("debugging.breakpoints").toggle_mute() end, desc = "Mute/Unmute All Breakpoints" },
      -- Smart Step Into: pick which call on the line to step into (debugpy,
      -- js-debug; elsewhere a plain Step Into). LazyVim's <leader>dg is Jump to Line.
      { "<leader>dI", function() require("dap").step_into({ askForTargets = true }) end, desc = "Smart Step Into" },
      -- LazyVim ships these the other way round (do = step out, dO = step over).
      { "<leader>do", function() require("dap").step_over() end, desc = "Step Over" },
      { "<leader>dO", function() require("dap").step_out() end, desc = "Step Out" },
      -- Restart / Terminate act on the top-level session (Node runs the program
      -- in a child session; see controls.lua). Same as LazyVim's for Go.
      { "<leader>dR", function() require("debugging.controls").restart() end, desc = "Restart Session" },
      { "<leader>dt", function() require("debugging.controls").stop() end, desc = "Terminate" },
      { "<leader>dT", function() require("debugging.controls").stop_and_close() end, desc = "Terminate and Close UI" },
      -- LazyVim's dl = dap.run_last, which re-resolves ${file} against the open
      -- buffer; ours reruns the file you originally debugged (controls.lua).
      { "<leader>dl", function() require("debugging.controls").run_again() end, desc = "Run Last" },
      { "<leader>dx", function() require("dap").set_exception_breakpoints() end, desc = "Exception Breakpoints" },
      -- LazyVim's dr = dap.repl.toggle(), which opened a second REPL split beside the tray's.
      -- Ours jumps to the tray's REPL (opening the tray if needed) and back (layout.lua).
      { "<leader>dr", function() require("debugging.layout").focus_repl() end, desc = "REPL (focus / back)" },
    },
    opts = function()
      local dap = require("dap")
      local delve = require("debugging.delve")

      -- Applied at launch time rather than by editing `dap.configurations.go`,
      -- so it also covers `.vscode/launch.json` and mason-nvim-dap configs.
      dap.listeners.on_config["go_delve_opts"] = delve.on_config

      -- Keep the goroutine/thread list fresh. nvim-dap only re-requests
      -- `threads` when it saw a `thread` event or the stop is on an unknown
      -- thread; Delve sends no `thread` events for goroutines, so Call Stack
      -- kept the list from the FIRST stop: goroutines started later were
      -- missing, and `dlv config hideSystemGoroutines false` changed nothing.
      -- !! WARNING: uses nvim-dap INTERNALS (`session.dirty`,
      -- `session:update_threads`). Guarded: if they disappear after an nvim-dap
      -- update this silently does nothing and the stale-list bug returns.
      -- Check: after an update, `dlv config hideSystemGoroutines false` in the
      -- REPL must change Call Stack immediately.
      -- Mark the list dirty before every stop (one `threads` request per stop,
      -- as VS Code does). `dirty` is an nvim-dap internal; if it disappears
      -- this becomes a no-op, not an error.
      dap.listeners.before.event_stopped["debugging_threads"] = function(session)
        if type(session.dirty) == "table" then
          session.dirty.threads = true
        end
      end
      -- Delve sends `invalidated` (areas: threads) after `dlv config
      -- hideSystemGoroutines/goroutineFilters/showPprofLabels`; nvim-dap
      -- ignores it, so refetch now. dap-ui redraws Call Stack from the reply.
      dap.listeners.after.event_invalidated["debugging_threads"] = function(session, body)
        local areas = body and body.areas or {}
        if vim.tbl_contains(areas, "threads") or vim.tbl_contains(areas, "all") or #areas == 0 then
          if type(session.dirty) == "table" then
            session.dirty.threads = true
          end
          if session.stopped_thread_id and session.update_threads then
            session:update_threads(function() end)
          end
        end
      end

      -- Rejected-breakpoint icons only mean something during a session;
      -- nvim-dap never reverts them. Once nvim-dap drops the session
      -- (on_session old -> nil), wait briefly for the adapter's last
      -- breakpoint events, then restore the normal icons.
      dap.listeners.on_session["debugging_signs"] = function(_, new)
        if not new then
          vim.defer_fn(function()
            if not require("dap").session() then
              require("debugging.breakpoints").reset_signs()
            end
          end, 300)
        end
      end

      -- Full inline values for <leader>k (debugging/inline.lua): one stop at a time.
      local inline = require("debugging.inline")
      dap.listeners.before.event_stopped["debugging_inline"] = inline.reset
      dap.listeners.after.event_terminated["debugging_inline"] = inline.reset
      dap.listeners.after.event_exited["debugging_inline"] = inline.reset
      dap.listeners.after.disconnect["debugging_inline"] = inline.reset

      -- Go panic: show the message, stop on your line, not runtime/panic.go
      -- (delve.lua, "Panic / fatal error stops"). One table check per stop.
      dap.listeners.after.event_stopped["debugging_panic"] = delve.on_stopped
      dap.listeners.after.scopes["debugging_panic"] = delve.on_scopes

      dap.listeners.after.event_initialized["debugging_core"] = function(session)
        if #delve.fn_breakpoints > 0 then
          delve.sync_fn_breakpoints(session)
        end
        require("debugging.breakpoints").save()
      end
    end,
  },
}
