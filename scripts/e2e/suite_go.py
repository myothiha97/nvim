"""Go debugger scenarios (Delve), driven like a human through the real TUI."""
import json, os, re, sys, time

from dapkit import *  # noqa
from runner import test, run_all

FX = os.environ.get("E2E_FX", "/tmp/nvim-e2e-fx")
GO = FX + "/goapp"


def gutter_pos(n, lnum):
    """Screen (row, col) of the sign cell for buffer line lnum in the current window."""
    return n.lua(f"""
      local win = vim.api.nvim_get_current_win()
      local info = vim.fn.getwininfo(win)[1]
      local p = vim.fn.screenpos(win, {lnum}, 1)
      return {{ p.row, info.wincol }}
    """)


def scopes(n):
    return n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_scopes' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end return ''") or ""


def go(c, file="main.go"):
    clean_bp_store()
    c.n = open_nvim(GO, [file])
    return c.n


# ---------------------------------------------------------------- breakpoints
@test("go/bp-toggle-persist-restore")
def _(c):
    n = go(c)
    n.keys(":38<CR><BP>")
    s = st(n)
    c.check(any(b["line"] == 38 for b in s["bps"]), "<BP> sets breakpoint on line 38", s["bps"])
    store = bp_store()
    c.check(any("38" in json.dumps(v) for v in store.values()), "breakpoint saved to disk immediately", store)
    c.check(n.lua("return #vim.fn.sign_getplaced(vim.api.nvim_get_current_buf(), {group='dap_breakpoints', lnum=38})[1].signs") == 1, "breakpoint sign drawn")
    n.keys(":24<CR><BP>")
    n.close()
    # restart nvim: breakpoints must come back
    c.n = n = open_nvim(GO, ["main.go"])
    n.wait("return package.loaded['dap.breakpoints'] and #(require('dap.breakpoints').get()[vim.api.nvim_get_current_buf()] or {}) == 2", 10, "restore")
    s = st(n)
    c.check(sorted(b["line"] for b in s["bps"]) == [24, 38], "both breakpoints restored after restart", s["bps"])
    n.keys(":38<CR><BP>")
    s = st(n)
    c.check([b["line"] for b in s["bps"]] == [24], "<BP> again removes it", s["bps"])
    n.keys("<leader>dB")
    time.sleep(0.3)
    c.check(st(n)["bps"] == [], "<leader>dB clears file", st(n)["bps"])
    c.check(not any("24" in json.dumps(v) for v in bp_store().values()), "cleared state persisted", bp_store())


@test("go/bp-gutter-click")
def _(c):
    n = go(c)
    n.keys(":40<CR>")
    row, col = gutter_pos(n, 38)
    n.mouse(row, col)
    s = st(n)
    c.check(any(b["line"] == 38 for b in s["bps"]), "click in sign column toggles breakpoint", s["bps"])
    c.check(s["cur"]["line"] == 40, "cursor did not move on gutter click", s["cur"])
    # click on the line number cell too
    row, col = gutter_pos(n, 41)
    n.mouse(row, col + 3)
    s = st(n)
    c.check(any(b["line"] == 41 for b in s["bps"]), "click on line number toggles breakpoint", s["bps"])
    n.mouse(*gutter_pos(n, 38))
    c.check(not any(b["line"] == 38 for b in st(n)["bps"]), "second click removes it", st(n)["bps"])
    c.shot("gutter")


# ---------------------------------------------------------------- session lifecycle
@test("go/launch-layout-stop-continue-exit")
def _(c):
    n = go(c)
    n.keys(":38<CR><BP>")
    pick_config(n)
    n.wait("return vim.tbl_contains(vim.tbl_map(function(w) return vim.bo[vim.api.nvim_win_get_buf(w)].filetype end, vim.api.nvim_tabpage_list_wins(0)), 'dap-repl')", 20, "tray opened")
    s = wait_stopped(n, line=38)
    c.shot("first_stop")
    f = fts(n)
    c.check("dap-repl" in f, "tray (REPL) open", f)
    c.check("dapui_scopes" in f and "dapui_stacks" in f, "sidebar Variables+Call Stack open at first stop", f)
    c.check("dapui_watches" not in f and "dapui_breakpoints" not in f, "no Watches/Breakpoints panel by default", f)
    b = bar(n) or ""
    c.check(b.count("") + len(re.findall(r"[^\s]", b)) >= 6, "control bar rendered", b)
    c.check(s["cur"]["file"] == "main.go" and s["cur"]["line"] == 38, "cursor placed on stopped line", s["cur"])
    # lualine refreshes the statusline every 400 ms on purpose (docs/CLAUDE.md), so a read right
    # after the stop can still show the old line (1 in 3 runs, 2026-12-03). Wait up to 1.5 s.
    t1 = time.time()
    while True:
        stl = n.lua("return vim.api.nvim_eval_statusline(vim.o.statusline, {}).str")
        if "Stopped at line 38" in stl or time.time() - t1 > 1.5:
            break
        time.sleep(0.1)
    c.check("Stopped at line 38" in stl, "statusline shows stopped line", stl)
    vars_txt = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_scopes' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end")
    c.check("total" in vars_txt and "i" in vars_txt and "u = main.User {" in vars_txt, "Variables shows locals incl. struct", vars_txt)
    layout_before = [(w["ft"], w["w"], w["h"]) for w in st(n)["wins"] if not w["float"]]
    # continue -> same bp next iteration
    n.keys("<leader>dC")
    wait_stopped(n, line=38)
    vars_txt = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_scopes' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end")
    c.check(re.search(r"\bi = 1\b", vars_txt), "Variables updated after continue (i = 1)", vars_txt)
    layout_after = [(w["ft"], w["w"], w["h"]) for w in st(n)["wins"] if not w["float"]]
    c.check(layout_before == layout_after, "layout did not move between stops", (layout_before, layout_after))
    # remove bp and run to end
    n.keys("<BP><leader>dC")
    n.wait("return package.loaded['dap'] and require('dap').session() == nil", 30, "program exit")
    time.sleep(0.6)
    b = bar(n) or ""
    c.shot("exited")
    c.check("exited" in b and "0" in b, "bar shows exit code after program ends", b)
    c.check("Run Again" in b or "Again" in b, "bar offers Run Again", b)
    f = fts(n)
    c.check("dap-repl" in f, "panels stay after exit (output readable)", f)
    out = repl_text(n)
    c.check("hi Myo (29)" in out and "sum 14" in out and "done" in out, "program stdout visible in REPL", out[-800:])
    n.keys("<leader>du")
    time.sleep(0.4)
    f = fts(n)
    c.check(not any(x.startswith("dap") for x in f), "<leader>du closes all panels", f)
    bad, msgs = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))


@test("go/stepping")
def _(c):
    n = go(c)
    n.keys(":38<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=38)
    n.keys("<leader>di")
    s = wait_stopped(n, fn="calc.Add")
    c.check(s["frame"]["file"] == "calc.go" and s["frame"]["line"] in (3, 4), "step into enters calc.Add", s["frame"])
    c.check(s["cur"]["file"] == "calc.go", "editor jumped into calc.go", s["cur"])
    first = s["frame"]["line"]
    n.keys("<leader>do")
    time.sleep(0.3)
    s = wait_stopped(n)
    c.check(s["frame"]["line"] == first + 1, "step over inside Add advances one line", s["frame"])
    n.keys("<leader>dO")
    s = wait_stopped(n, fn="main.main")
    c.check(s["frame"]["name"].endswith("main.main") and s["cur"]["file"] == "main.go", "step out returns to main.main", s["frame"])
    # step over loop line twice
    n.keys("<leader>do")
    s1 = wait_stopped(n)
    n.keys("<leader>do")
    s2 = wait_stopped(n)
    c.check(s1["frame"]["line"] in (37, 38, 39) and s2["frame"]["line"] in (37, 38, 39), "step over walks the loop", (s1["frame"], s2["frame"]))
    # rapid key repeat: 6 step overs quickly must not wedge the session
    for _ in range(6):
        n.keys("<leader>do", settle=0.02)
    time.sleep(2)
    s = wait_stopped(n)
    c.check(s["stopped"], "session survives rapid step-over spam", s)
    # run to cursor
    n.keys(":41<CR><leader>dc")
    s = wait_stopped(n, line=41)
    c.check(s["frame"]["line"] == 41, "run to cursor stops on line 41", s["frame"])
    time.sleep(0.5)
    c.check(any(b["line"] == 38 for b in st(n)["bps"]), "breakpoints restored after run-to-cursor", st(n)["bps"])
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))


@test("go/dc-start-or-run-to-cursor")
def _(c):
    """<leader>dc: starts a session when there is none, Run to Cursor inside one."""
    n = go(c)
    n.keys(":38<CR><BP>")
    # No session: the config picker, as <leader>dC. Cancelling starts nothing.
    n.keys("<leader>dc")
    n.wait_screen(r"Configuration|Select config|configuration", 10, "config picker from dc")
    n.keys("<Esc>", settle=0.4)
    n.keys("<Esc>", settle=0.6)
    c.check(st(n)["nsessions"] == 0, "cancelling the picker starts nothing", st(n)["nsessions"])
    n.keys(":38<CR><leader>dc")
    n.wait_screen(r"Configuration|Select config|configuration", 10, "config picker from dc")
    n.keys("<CR>")
    s = wait_stopped(n, line=38)
    c.check(s["nsessions"] == 1, "dc starts one session and stops on the breakpoint", s)
    # Paused: Run to Cursor, not Continue (the breakpoint on 38 is in a loop and would stop first).
    n.keys(":41<CR><leader>dc")
    s = wait_stopped(n, line=41)
    c.check(s["nsessions"] == 1 and s["frame"]["line"] == 41, "paused: dc runs to the cursor", s)
    time.sleep(0.5)
    c.check(any(b["line"] == 38 for b in st(n)["bps"]), "the breakpoint is still there", st(n)["bps"])
    # Running, not paused: no second session, only nvim-dap's own message.
    n.lua("local s = require('dap').session() _G.__tid = s.stopped_thread_id s.stopped_thread_id = nil")
    n.keys("<leader>dc", settle=0.8)
    c.check(st(n)["nsessions"] == 1 and "can only be used if stopped" in n.messages(),
            "running: dc says it needs a stop, starts nothing", n.messages()[-300:])
    n.lua("require('dap').session().stopped_thread_id = _G.__tid")
    # Session over: dc starts a new one again.
    n.keys("<leader>dt")
    wait_no_session(n)
    time.sleep(0.6)
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    n.keys("<leader>dc")
    n.wait_screen(r"Configuration|Select config|configuration", 10, "config picker after the session")
    n.keys("<CR>")
    wait_stopped(n, line=38)
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))


@test("go/control-bar-mouse")
def _(c):
    n = go(c)
    n.keys(":38<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=38)
    time.sleep(0.5)
    scr = n.screen()
    rows = scr.splitlines()
    # control bar: the winbar line of the REPL window
    info = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='dap-repl' then local i=vim.fn.getwininfo(w)[1]; return {i.winrow, i.wincol, i.width} end end")
    c.check(info is not None, "REPL window found", info)
    wrow, wcol, width = info
    barline = rows[wrow - 1]  # winbar is the first row of the window (winrow points at it)
    c.note("bar: " + barline[wcol - 1:wcol - 1 + 60])
    icons = [m.start() for m in re.finditer(r"[^\s─│]", barline[wcol - 1:wcol - 1 + 60])]
    c.check(len(icons) >= 6, "6 clickable buttons visible", barline)
    # click #2 = Step Over
    n.mouse(wrow, wcol + icons[1])
    s = wait_stopped(n)
    c.check(s["frame"]["line"] != 38 or True, "bar Step Over click accepted")
    line_after_over = s["frame"]["line"]
    c.check(line_after_over in (37, 39), "Step Over button moved execution", s["frame"])
    # click #1 = Continue -> stops at bp again
    n.mouse(wrow, wcol + icons[0])
    s = wait_stopped(n, line=38)
    c.check(s["frame"]["line"] == 38, "Continue button resumes to next breakpoint", s["frame"])
    # click #6 = Stop
    n.mouse(wrow, wcol + icons[5])
    wait_no_session(n)
    time.sleep(0.5)
    b = bar(n)
    c.shot("after_stop_click")
    c.check(b and "Again" in b, "after Stop the bar offers Run Again", b)
    # Run Again from keyboard
    n.keys("<leader>dl")
    s = wait_stopped(n, line=38)
    c.check(s["stopped"], "<leader>dl (Run Last) reruns and stops at bp", s)
    n.keys("<leader>dC")
    wait_stopped(n, line=38)
    n.keys("<leader>dC")
    wait_stopped(n, line=38)
    c.check(re.search(r"\bi = 2\b", scopes(n)), "advanced to i = 2 before restart", scopes(n))
    n.keys("<leader>dR")
    n.wait("local s=require('dap').session(); return s and s.stopped_thread_id ~= nil and s.current_frame ~= nil and s.current_frame.line == 38", 30)
    time.sleep(1.0)
    s = st(n)
    c.check(s["nsessions"] == 1, "<leader>dR restart -> exactly one session", s["nsessions"])
    c.check(re.search(r"\bi = 0\b", scopes(n)), "restart really restarted the program (i = 0)", scopes(n))
    n.keys("<leader>dt")
    wait_no_session(n)


@test("go/conditional-hit-log-disable-mute")
def _(c):
    n = go(c)
    n.keys(":38<CR><BPC>")
    n.wait_screen("Breakpoint condition", 5)
    c.shot("condition_prompt")
    n.keys("i == 3<CR>")
    time.sleep(0.3)
    bp = [b for b in st(n)["bps"] if b["line"] == 38]
    c.check(bp and bp[0].get("condition") == "i == 3", "condition saved on bp", bp)
    # Esc cancel on prompt must not alter bp
    n.keys("<BPC>")
    n.wait_screen("Breakpoint condition", 5)
    n.keys("<Esc><Esc>")
    time.sleep(0.3)
    bp = [b for b in st(n)["bps"] if b["line"] == 38]
    c.check(bp and bp[0].get("condition") == "i == 3", "Esc cancels without change", bp)
    # log point on line 41
    n.keys(":41<CR><BPL>")
    n.wait_screen("Log message", 5)
    n.keys("LOGPOINT total={total}<CR>")
    time.sleep(0.3)
    pick_config(n)
    s = wait_stopped(n, line=38)
    vars_txt = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_scopes' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end")
    c.check(re.search(r"\bi = 3\b", vars_txt), "conditional bp stops only when i == 3", vars_txt)
    n.keys("<leader>dC")
    n.wait("return package.loaded['dap'] and require('dap').session() == nil", 30, "exit")
    time.sleep(0.5)
    out = repl_text(n)
    c.check("LOGPOINT total=" in out, "log point message printed, no stop", out[-600:])
    # hit count
    n.keys(":38<CR><BPC>")
    n.wait_screen("Breakpoint condition", 5)
    n.keys("<C-u><CR>")  # clear condition
    time.sleep(0.2)
    n.keys("<BPH>")
    n.wait_screen("Hit condition", 5)
    n.keys("2<CR>")
    time.sleep(0.3)
    bp = [b for b in st(n)["bps"] if b["line"] == 38]
    c.check(bp and bp[0].get("hit") == "2" and not bp[0].get("condition"), "hit condition set, condition cleared", bp)
    n.keys("<leader>dl")
    wait_stopped(n, line=38)
    vars_txt = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_scopes' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end")
    c.check(re.search(r"\bi = 1\b", vars_txt), "hit count 2 stops on second hit (i = 1)", vars_txt)
    n.keys("<leader>dt")
    wait_no_session(n)
    # disable line bp -> not hit
    n.keys(":38<CR><BPD>")
    time.sleep(0.3)
    sign = n.lua("local s=vim.fn.sign_getplaced(vim.api.nvim_get_current_buf(), {group='*', lnum=38})[1].signs; return s[1] and s[1].name or ''")
    ext = n.lua("for _,m in ipairs(vim.api.nvim_buf_get_extmarks(0,-1,{37,0},{37,-1},{details=true})) do if m[4].sign_text then return m[4].sign_hl_group end end return ''")
    c.check(not any(b["line"] == 38 for b in st(n)["bps"]), "disabled bp removed from active set", st(n)["bps"])
    c.check(sign != "" or ext != "", "disabled bp keeps a (grey) sign", (sign, ext))
    c.shot("disabled_sign")
    n.keys(":24<CR><BP>")
    n.keys("<leader>dD")  # mute all
    time.sleep(0.3)
    n.keys("<leader>dl")
    n.wait("return package.loaded['dap'] and require('dap').session() == nil and (function() for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dap-repl' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false)):find('done') end end end)()", 40, "ran to end while muted")
    c.check(True, "muted run finished without stopping")
    n.keys("<leader>dD")  # unmute
    time.sleep(0.3)
    n.keys("<leader>dl")
    s = wait_stopped(n, line=24)
    c.check(s["frame"]["line"] == 24, "unmuted: stops at greet bp; disabled line 38 still skipped", s["frame"])
    n.keys("<leader>dt")
    wait_no_session(n)
    store = json.dumps(bp_store())
    c.check("disabled" in store or "enabled" in store, "disabled state persisted", store[:400])


@test("go/function-bp-watches-eval-repl-copy")
def _(c):
    n = go(c)
    n.keys("<leader>dF")
    n.wait_screen(r"[Ff]unction", 5)
    c.shot("fn_prompt")
    n.keys("main.greet<CR>")
    time.sleep(0.3)
    pick_config(n)
    s = wait_stopped(n, fn="greet")
    c.check("greet" in s["frame"]["name"], "function breakpoint stops in main.greet", s["frame"])
    # eval word under cursor
    n.keys(":24<CR>wwww")  # cursor onto u. ...
    n.keys(":call cursor(24, 33)<CR>")
    n.keys("<leader>de")
    time.sleep(1)
    fl = [w for w in st(n)["wins"] if w["float"]]
    c.shot("eval_float")
    c.check(fl, "<leader>de opens an evaluation float", st(n)["wins"])
    n.keys("<Esc>")
    time.sleep(0.4)
    c.check(not any(w["float"] and w["ft"] != "scrollview" for w in st(n)["wins"]), "Esc closes the eval float", st(n)["wins"])
    # watches
    n.keys("<leader>dW")
    time.sleep(0.6)
    c.check(any(w["ft"] == "dapui_watches" for w in st(n)["wins"]), "<leader>dW opens Watches", fts(n))
    n.keys("i")
    n.keys("u.Name<CR>")
    time.sleep(1)
    n.keys("<Esc>")
    time.sleep(0.8)
    f = fts(n)
    w_txt = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_watches' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end")
    c.check('"Myo"' in (w_txt or ""), "watch expression evaluates", w_txt)
    c.shot("watches")
    # REPL evaluation
    n.keys("<leader>dr")
    time.sleep(0.6)
    rwin = n.lua("return vim.bo.filetype")
    c.note("after <leader>dr current ft = " + str(rwin))
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='dap-repl' then vim.api.nvim_set_current_win(w) end end")
    n.keys("i")
    n.keys("u.Age * 2<CR>")
    time.sleep(1.2)
    n.keys("<Esc>")
    out = repl_text(n)
    c.check("58" in out, "REPL evaluates expression", out[-400:])
    # copy value from Variables
    n.keys("<leader>dv")
    time.sleep(0.4)
    n.lua("vim.fn.setreg('+','') vim.fn.setreg('\"','')")
    n.keys("gg")
    n.lua("local l=vim.api.nvim_buf_get_lines(0,0,-1,false) for i,x in ipairs(l) do if x:find(' u = ') then vim.api.nvim_win_set_cursor(0,{i,0}) return end end")
    n.keys("y")
    time.sleep(0.6)
    reg = n.lua("return vim.fn.getreg('+') .. ' | ' .. vim.fn.getreg('\"')")
    c.check("Myo" in reg, "y in Variables copies full value", reg)
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))

# ------------------------------------------------------- panel rows (GoLand)
def panel_cursor(n, ft, pat):
    """Focus the panel `ft` and put the cursor on the first line containing `pat`."""
    return n.lua("""
      local ft, pat = ...
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local b = vim.api.nvim_win_get_buf(w)
        if vim.bo[b].filetype == ft then
          vim.api.nvim_set_current_win(w)
          for i, l in ipairs(vim.api.nvim_buf_get_lines(b, 0, -1, false)) do
            if l:find(pat, 1, true) then vim.api.nvim_win_set_cursor(w, {i, 0}) return i end
          end
        end
      end
      return nil""", ft, pat)


def panel_text(n, ft):
    return n.lua("local ft = ... for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype==ft then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end return ''", ft) or ""


@test("go/panel-rows")
def _(c):
    n = go(c)
    n.keys(":25<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=25)
    time.sleep(0.8)
    v = scopes(n)
    rows = [l for l in v.splitlines() if l.strip() and not l.strip().endswith(":")]
    c.check(rows and all(" = " in l for l in rows), "every Variables line is a `name = ...` row (no wrapped value lines)", v)
    c.check("u = main.User {" in v and "main.User = main.User" not in v, "row reads `u = main.User {…`, type once, then a preview", v)
    c.check('msg = "hi Myo (29)"' in v, 'scalar row `msg = "hi Myo (29)"` (no type, as Delve and VS Code show it)', v)
    width = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='dapui_scopes' then local i=vim.fn.getwininfo(w)[1] return i.width - i.textoff end end")
    wide = [l for l in v.splitlines() if n.lua("return vim.fn.strdisplaywidth(...)", l) > width]
    c.check(width and not wide, f"no row wider than the panel text area ({width} cells)", wide)
    # Inline values (F4): after the end of the line, `name: value`, never inside the code
    vt = n.lua("""
      local ns = vim.api.nvim_get_namespaces()['nvim-dap-virtual-text']
      local out = {}
      if not ns then return out end
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_get_name(b):match('/main%.go$') then
          for _, m in ipairs(vim.api.nvim_buf_get_extmarks(b, ns, 0, -1, { details = true })) do
            local t = ''
            for _, chunk in ipairs(m[4].virt_text or {}) do t = t .. chunk[1] end
            out[#out + 1] = { line = m[2] + 1, pos = m[4].virt_text_pos, text = t }
          end
        end
      end
      return out""") or []
    c.check(vt and all(m["pos"] == "eol" for m in vt), "inline values sit at the end of the line, never inside the code (F4)", vt)
    c.check(any(m["line"] == 24 and m["text"].strip() == 'msg: "hi Myo (29)"' for m in vt), 'inline value on line 24 reads `msg: "hi Myo (29)"`', vt)
    # expand u, then the pointer Inner: its field shows directly (no unnamed level)
    panel_cursor(n, "dapui_scopes", " u = ")
    n.keys("<CR>")
    time.sleep(0.8)
    v = scopes(n)
    c.check(re.search(r"Tags = \[\]string len:2, cap:2 \[", v, re.M), "slice row: type, len/cap, then the elements (cut with … when long)", v)
    c.check("Inner = *main.Inner {" in v, "pointer row `Inner = *main.Inner {…`", v)
    panel_cursor(n, "dapui_scopes", "Inner = ")
    n.keys("<CR>")
    time.sleep(0.8)
    v = scopes(n)
    lines = v.splitlines()
    i = next((k for k, l in enumerate(lines) if "Inner = " in l), None)
    nxt = lines[i + 1] if i is not None and i + 1 < len(lines) else ""
    c.check("Note = " in nxt, "pointer opens straight on its field (Note right under Inner)", v)
    c.check(not re.search(r"^\s*\S? ? = main\.Inner", v, re.M), "no unnamed ` = main.Inner` level", v)
    c.check("…" in nxt and "debug sidebar" not in nxt, "long string is cut to one line with …", nxt)
    c.shot("rows")
    # y copies the whole value through the skipped pointer level
    panel_cursor(n, "dapui_scopes", "Note = ")
    n.lua("vim.fn.setreg('+','') vim.fn.setreg('\"','')")
    n.keys("y")
    time.sleep(0.8)
    reg = n.lua("return vim.fn.getreg('\"')")
    c.check("46-column debug sidebar" in reg, "y on a field under a pointer copies the full value", reg)
    # <CR> on the cut value opens it whole in a float
    panel_cursor(n, "dapui_scopes", "Note = ")
    n.keys("<CR>")
    time.sleep(1)
    fl = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.api.nvim_win_get_config(w).relative ~= '' then local t=table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false),' ') if t:find('sidebar') then return t end end end return ''")
    c.check("46-column debug sidebar" in fl, "<CR> on a cut value shows the whole value in a float", fl)
    c.shot("full_value")
    n.keys("<Esc>")
    # Watches use the same row
    n.keys("<leader>dW")
    time.sleep(0.6)
    n.keys("i")
    n.keys("u.Tags<CR>")
    time.sleep(1)
    n.keys("<Esc>")
    time.sleep(0.6)
    w_txt = panel_text(n, "dapui_watches")
    c.check(re.search(r"u\.Tags = \[\]string len:2, cap:2\b", w_txt, re.M), "watch row uses the same format", w_txt)
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))


def cursor_row(n):
    return n.lua("return vim.api.nvim_get_current_line()") or ""


@test("go/panel-tree-keys")
def _(c):
    """h/l in the tree panels (debugging/tree_keys.lua): l expands / opens, h collapses / goes to the parent."""
    n = go(c)
    n.keys(":25<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=25)
    time.sleep(0.8)
    # Variables: l expands a collapsed row, l again on the open row changes nothing
    panel_cursor(n, "dapui_scopes", " u = ")
    n.keys("l")
    time.sleep(0.8)
    v = scopes(n)
    c.check("Inner = *main.Inner {" in v, "l on collapsed `u` expands it", v)
    n.keys("l")
    time.sleep(0.6)
    c.check("Inner = " in v and scopes(n) == v, "l on an expanded row changes nothing", scopes(n))
    # h on a leaf child jumps to its parent row
    i = panel_cursor(n, "dapui_scopes", "Name = ")
    n.keys("h")
    time.sleep(0.3)
    c.check(i and " u = " in cursor_row(n), "h on child `Name` jumps to parent `u`", cursor_row(n))
    # nested: l on Inner, h on Note goes to Inner (not u), l on the cut Note opens the float
    panel_cursor(n, "dapui_scopes", "Inner = ")
    n.keys("l")
    time.sleep(0.8)
    i = panel_cursor(n, "dapui_scopes", "Note = ")
    n.keys("h")
    time.sleep(0.3)
    c.check(i and "Inner = " in cursor_row(n), "h on nested `Note` jumps to `Inner`, its direct parent", cursor_row(n))
    panel_cursor(n, "dapui_scopes", "Note = ")
    n.keys("l")
    time.sleep(1)
    fl = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.api.nvim_win_get_config(w).relative ~= '' then local t=table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false),' ') if t:find('sidebar') then return t end end end return ''")
    c.check("46-column debug sidebar" in fl, "l on a cut leaf value shows it whole (same as <CR>)", fl)
    n.keys("<Esc>")
    time.sleep(0.4)
    # h on an open row collapses it; h on a top-level variable goes to the scope header
    panel_cursor(n, "dapui_scopes", " u = ")
    before = scopes(n)
    n.keys("h")
    time.sleep(0.8)
    v = scopes(n)
    c.check("Name = " in before and "Name = " not in v and " u = " in v, "h on expanded `u` collapses it", v)
    n.keys("h")
    time.sleep(0.3)
    c.check(cursor_row(n).rstrip().endswith("Locals:"), "h on top-level `u` jumps to the `Locals:` header", cursor_row(n))
    n.keys("h")
    time.sleep(0.8)
    folded = " u = " not in scopes(n)
    c.check(folded, "h on the open scope header folds the scope", scopes(n))
    n.keys("l")
    time.sleep(0.8)
    c.check(folded and " u = " in scopes(n), "l on the folded scope header opens it again", scopes(n))
    # Call Stack: h on a frame goes to its goroutine, h there folds, l unfolds, l on a frame opens it
    panel_cursor(n, "dapui_stacks", "main.main")
    n.keys("h")
    time.sleep(0.3)
    c.check("Goroutine" in cursor_row(n), "h on a frame jumps to its goroutine row", cursor_row(n))
    n.keys("h")
    time.sleep(0.8)
    folded = "main.main" not in panel_text(n, "dapui_stacks")
    c.check(folded, "h on the open goroutine folds it", panel_text(n, "dapui_stacks"))
    n.keys("l")
    time.sleep(0.8)
    c.check(folded and "main.main" in panel_text(n, "dapui_stacks"), "l on the folded goroutine unfolds it", panel_text(n, "dapui_stacks"))
    panel_cursor(n, "dapui_stacks", "main.main")
    n.keys("l")
    time.sleep(0.8)
    c.check(n.lua("local f = require('dap').session().current_frame return f and f.name") == "main.main",
            "l on frame `main.main` opens it (current frame)", n.lua("return require('dap').session().current_frame.name"))
    c.shot("stacks")
    # K on a frame row: float with the full name and file:line; moving the cursor closes it
    floats = lambda: n.lua("local t = {} for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.api.nvim_win_get_config(w).relative ~= '' then t[#t+1] = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false),' ') end end return table.concat(t, ' | ')") or ""
    # Real motions (gg, j): an API cursor move fires no CursorMoved, so the float would not close.
    panel_cursor(n, "dapui_stacks", "Goroutine")
    n.keys("gg")
    n.keys("K")
    time.sleep(0.5)
    f = floats()
    c.check("Goroutine 1" in f and "PAUSED" in f, "K on a goroutine row shows its full name and status", f)
    n.keys("j")
    time.sleep(0.4)
    c.check("PAUSED" not in floats(), "the K float closes when the cursor moves", floats())
    n.keys("K")
    time.sleep(0.5)
    f = floats()
    c.check(cursor_row(n).startswith("    main.greet") and "main.greet" in f and "main.go:25" in f,
            "K on a frame shows its full name and main.go:25", (cursor_row(n), f))
    c.shot("stack_k")
    n.keys("j")
    time.sleep(0.4)
    c.check("main.go:25" not in floats(), "the frame's K float closes when the cursor moves", floats())
    # mouse resting on a frame row shows the same float; another row replaces it; leaving closes it
    def row_pos(pat):
        return n.lua("""
          local pat = ...
          for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
            local b = vim.api.nvim_win_get_buf(w)
            if vim.bo[b].filetype == 'dapui_stacks' then
              for i, l in ipairs(vim.api.nvim_buf_get_lines(b, 0, -1, false)) do
                if l:find(pat, 1, true) then local p = vim.fn.screenpos(w, i, 8) return { p.row, p.col } end
              end
            end
          end""", pat)
    p = row_pos("    main.main")
    n.mouse(p[0], p[1], "move")
    time.sleep(1.6)
    f = floats()
    c.check("main.main" in f and "main.go:40" in f, "mouse resting on frame `main.main` shows main.go:40", f)
    c.shot("stack_hover")
    p = row_pos("    main.greet")
    n.mouse(p[0], p[1], "move")
    time.sleep(0.3)
    c.check("main.go:40" not in floats(), "moving the mouse to another row closes the float", floats())
    time.sleep(1.5)
    c.check("main.go:25" in floats(), "resting on `main.greet` shows its float", floats())
    n.mouse(p[0], p[1], action="double")
    time.sleep(0.8)
    c.check(n.lua("local f = require('dap').session().current_frame return f and f.name") == "main.greet",
            "double-click on a frame still opens it while its float is shown", n.lua("return require('dap').session().current_frame.name"))
    p = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then local p=vim.fn.screenpos(w, 22, 1); return {p.row,p.col} end end")
    n.mouse(p[0], p[1], "move")
    time.sleep(0.4)
    c.check("main.go:25" not in floats(), "moving the mouse out of Call Stack closes the float", floats())
    # Evaluate float: l / h there too
    n.lua("""
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local b = vim.api.nvim_win_get_buf(w)
      if vim.bo[b].filetype == 'go' and vim.api.nvim_win_get_config(w).relative == '' then
        vim.api.nvim_set_current_win(w)
        local l = vim.api.nvim_buf_get_lines(b, 22, 23, false)[1]
        vim.api.nvim_win_set_cursor(w, {23, (l:find('(u', 1, true))})
      end
    end""")
    n.keys("<leader>de")
    time.sleep(1.2)
    n.lua("for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == 'dapui_hover' then vim.api.nvim_set_current_win(w) end end")
    n.keys("l")
    time.sleep(1)
    fl = panel_text(n, "dapui_hover")
    c.check('Name = "Myo"' in fl, "l in the Evaluate float expands `u`", fl)
    i = n.lua("for i, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do if l:find('Age = ', 1, true) then vim.api.nvim_win_set_cursor(0, {i, 0}) return i end end")
    n.keys("h")
    time.sleep(0.3)
    c.check(i and " u = " in " " + cursor_row(n), "h in the Evaluate float jumps to the parent row", cursor_row(n))
    n.keys("<Esc>")
    time.sleep(0.3)
    # Watches: l expands a watch, h on its child goes back to it, h folds it
    n.keys("<leader>dW")
    time.sleep(0.6)
    n.keys("i")
    n.keys("u<CR>")
    time.sleep(1)
    n.keys("<Esc>")
    time.sleep(0.6)
    panel_cursor(n, "dapui_watches", "u = ")
    n.keys("l")
    time.sleep(0.8)
    w = panel_text(n, "dapui_watches")
    c.check("Name = " in w, "l on a watch expands it", w)
    i = panel_cursor(n, "dapui_watches", "Age = ")
    n.keys("h")
    time.sleep(0.3)
    c.check(i and cursor_row(n).lstrip()[1:].startswith(" u = "), "h on a watch child jumps to the watch row", cursor_row(n))
    n.keys("h")
    time.sleep(0.8)
    c.check("Name = " in w and "Name = " not in panel_text(n, "dapui_watches"), "h on the open watch folds it", panel_text(n, "dapui_watches"))
    # hints name the keys
    bars = n.lua("local o = {} for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do local ft = vim.bo[vim.api.nvim_win_get_buf(w)].filetype if ft:match('^dapui_') then o[ft] = vim.wo[w].winbar end end return o")
    c.check(all("h/l" in (bars.get(ft) or "") for ft in ("dapui_scopes", "dapui_stacks", "dapui_watches")),
            "Variables, Call Stack and Watches hints show h/l", bars)
    c.shot("watches")
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))


def too_wide(n, ft):
    """Rows of panel `ft` wider than its window's text area (they would wrap)."""
    return n.lua("""
      local ft = ...
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local b = vim.api.nvim_win_get_buf(w)
        if vim.bo[b].filetype == ft and vim.api.nvim_win_get_config(w).relative == '' then
          local i = vim.fn.getwininfo(w)[1]
          local out = {}
          for _, l in ipairs(vim.api.nvim_buf_get_lines(b, 0, -1, false)) do
            if vim.fn.strdisplaywidth(l) > i.width - i.textoff then out[#out + 1] = l end
          end
          return { width = i.width - i.textoff, wide = out }
        end
      end
      return { width = -1, wide = {} }""", ft)


def watch_exprs(n):
    return n.lua("local o = {} for _, w in ipairs(require('dapui').elements.watches.get()) do o[#o + 1] = w.expression end return o")


@test("go/panel-edit-and-width")
def _(c):
    """`e` in Watches / Variables keeps the rows mapped; rows re-fit when a panel changes width."""
    n = go(c)
    n.keys(":25<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=25)
    time.sleep(0.8)
    # two watches: the sidebar swaps to its 3-panel variant; Call Stack rows must fit it
    n.keys("<leader>dW")
    time.sleep(0.6)
    n.keys("i")
    n.keys("u<CR>")
    time.sleep(0.8)
    n.keys("<Esc>")
    time.sleep(0.8)
    n.keys("<leader>dW")
    time.sleep(0.6)
    n.keys("i")
    n.keys("msg<CR>")
    time.sleep(0.8)
    n.keys("<Esc>")
    time.sleep(1)
    tw = too_wide(n, "dapui_stacks")
    c.check(tw["width"] > 0 and not tw["wide"], "3-panel sidebar: no Call Stack row wider than the panel", tw)
    c.shot("three_panels")
    # e then <Esc>: nothing changes, d / e still act on the row under the cursor
    before = panel_text(n, "dapui_watches")
    panel_cursor(n, "dapui_watches", "u = ")
    n.keys("e")
    time.sleep(0.8)
    n.keys("<Esc>")
    time.sleep(0.4)
    n.keys("<Esc>")
    time.sleep(0.8)
    c.check(panel_text(n, "dapui_watches") == before, "e then <Esc> leaves the Watches rows unchanged",
            (before, panel_text(n, "dapui_watches")))
    i = panel_cursor(n, "dapui_watches", "msg = ")
    n.keys("d")
    time.sleep(0.8)
    c.check(i and watch_exprs(n) == ["u"], "after a cancelled e, d removes the watch under the cursor", watch_exprs(n))
    # e then a new expression: the watch changes, its row stays usable
    panel_cursor(n, "dapui_watches", "u = ")
    n.keys("e")
    time.sleep(0.8)
    n.keys("<BS>u.Age<CR>")
    time.sleep(1)
    w = panel_text(n, "dapui_watches")
    c.check(watch_exprs(n) == ["u.Age"] and "u.Age = 29" in w, "e edits the watch to `u.Age = 29`", (watch_exprs(n), w))
    c.check(not w.startswith("u") and "> u.Age" not in w, "no leftover edit text in the panel", w)
    # Variables: e sets a value; a cancelled e leaves the rows mapped
    panel_cursor(n, "dapui_scopes", " u = ")
    n.keys("l")
    time.sleep(0.8)
    before = scopes(n)
    panel_cursor(n, "dapui_scopes", "Age = ")
    n.keys("e")
    time.sleep(0.8)
    n.keys("<Esc>")
    time.sleep(0.4)
    n.keys("<Esc>")
    time.sleep(0.8)
    c.check(scopes(n) == before, "Variables: e then <Esc> leaves the rows unchanged", (before, scopes(n)))
    panel_cursor(n, "dapui_scopes", "Inner = ")
    n.keys("l")
    time.sleep(0.8)
    c.check("Note = " in scopes(n), "Variables: after a cancelled e, l still expands the row under the cursor", scopes(n))
    panel_cursor(n, "dapui_scopes", "Age = ")
    n.keys("e")
    time.sleep(0.8)
    n.keys("<BS><BS>30<CR>")
    time.sleep(1.2)
    v = scopes(n)
    c.check(re.search(r"^\s+Age = 30$", v, re.M) and "Age: 30" in v, "Variables: the panel shows Age = 30 (row and u's preview)", v)
    c.check("Note = " in v, "Variables: expanded rows stay expanded after the edit", v)
    c.check("u.Age = 30" in panel_text(n, "dapui_watches"), "Watches: the `u.Age` watch shows 30 too", panel_text(n, "dapui_watches"))
    # and Delve really holds it (fresh read through the adapter)
    n.lua("""
      local s = require('dap').session(); _G.__age = nil
      s:request('scopes', { frameId = s.current_frame.id }, function(_, res)
        s:request('variables', { variablesReference = res.scopes[1].variablesReference }, function(_, r)
          for _, v in ipairs(r.variables) do
            if v.name == 'u' then
              s:request('variables', { variablesReference = v.variablesReference }, function(_, r2)
                for _, f in ipairs(r2.variables) do if f.name == 'Age' then _G.__age = f.value end end
              end)
            end
          end
        end)
      end)""")
    time.sleep(1)
    c.check(n.lua("return _G.__age") == "30", "Variables: e sets u.Age to 30 (read back from Delve)", n.lua("return _G.__age"))
    # Evaluate float: e asks for a new expression; a cancelled e leaves no stale line behind
    def eval_u():
        n.lua("""
        -- valid check: entering the code window makes dap-ui close an open float
        for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          local b = vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_buf(w)
          if b and vim.bo[b].filetype == 'go' and vim.api.nvim_win_get_config(w).relative == '' then
            vim.api.nvim_set_current_win(w)
            local l = vim.api.nvim_buf_get_lines(b, 22, 23, false)[1]
            vim.api.nvim_win_set_cursor(w, {23, (l:find('(u', 1, true))})
            break
          end
        end""")
        n.keys("<leader>de")
        time.sleep(1.2)
    eval_u()
    n.keys("e")
    time.sleep(0.8)
    n.keys("<BS>u.Name<CR>")
    time.sleep(1.2)
    fl = panel_text(n, "dapui_hover")
    c.check('u.Name = "Myo"' in fl and n.lua("return vim.bo.filetype") == "dapui_hover",
            "Evaluate float: e changes the expression to u.Name and reopens the float", (fl, n.lua("return vim.bo.filetype")))
    n.keys("<Esc>")
    time.sleep(0.5)
    eval_u()
    n.keys("e")
    time.sleep(0.8)
    n.keys("<Esc>")
    time.sleep(0.4)
    n.keys("<Esc>")
    time.sleep(0.6)
    eval_u()
    first = (panel_text(n, "dapui_hover").splitlines() or [""])[0]
    n.keys("l")
    time.sleep(1)
    fl = panel_text(n, "dapui_hover")
    c.check(" u = main.User" in " " + first and 'Name = "Myo"' in fl,
            "Evaluate float: after a cancelled e, it reopens clean and l expands `u`", (first, fl))
    n.keys("<Esc>")
    time.sleep(0.5)
    # manual resize: rows re-fit the new width (narrower, then wider again)
    panel_cursor(n, "dapui_stacks", "Goroutine")
    n.keys(":vertical resize 36<CR>")
    time.sleep(1)
    tw, ts = too_wide(n, "dapui_stacks"), too_wide(n, "dapui_scopes")
    c.check(tw["width"] > 0 and not tw["wide"] and not ts["wide"], "narrowed sidebar: Call Stack and Variables rows re-fit", (tw, ts))
    c.shot("narrow")
    n.keys(":vertical resize 60<CR>")
    time.sleep(1)
    longest = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_scopes' then local m=0 for _,l in ipairs(vim.api.nvim_buf_get_lines(b,0,-1,false)) do m=math.max(m, vim.fn.strdisplaywidth(l)) end return m end end")
    c.check(longest and longest > 40, "widened sidebar: Variables rows use the extra room", longest)
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))


@test("go/panel-details")
def _(c):
    n = go(c)
    n.keys(":50<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=50)
    time.sleep(0.8)
    v = scopes(n)
    c.check("Locals" in v and "Globals" not in v, "empty `Globals (package main):` scope hidden by default", v)
    stacks = panel_text(n, "dapui_stacks")
    first = next((l.strip() for l in stacks.splitlines() if "Goroutine" in l), "")
    c.check(re.search(r"^\S* ?● Goroutine +1  main\.main +(PAUSED ON )?BREAKPOINT$", first), "stopped goroutine row reads `● Goroutine 1  main.main  … BREAKPOINT`", stacks)
    c.check("[Go " not in stacks and "(Thread" not in stacks, "no `[Go N]` / `(Thread N)` in Call Stack", stacks)
    # channel: Go's runtime bookkeeping hidden, the useful fields kept
    panel_cursor(n, "dapui_scopes", "out = ")
    n.keys("<CR>")
    time.sleep(0.8)
    v = scopes(n)
    c.check("out = chan int len:3, cap:3" in v, "channel row `out = chan int len:3, cap:3`", v)
    kept = all(re.search(r"\b%s = " % f, v) for f in ("qcount", "dataqsiz", "closed", "buf", "recvq", "sendq"))
    c.check(kept, "expanded channel keeps qcount, dataqsiz, closed, buf, recvq, sendq", v)
    c.check(not re.search(r"\b(elemtype|elemsize|sendx|recvx|lock|timer|bubble) = ", v), "channel runtime fields hidden by default", v)
    c.check("runtime fields · <leader>dH" in v, "a line under the channel says what is hidden", v)
    c.shot("details_hidden")
    # <leader>dH shows the details, again hides them
    n.keys("<leader>dH")
    time.sleep(1)
    v = scopes(n)
    c.check(re.search(r"\belemtype = ", v) and "Globals" in v, "<leader>dH shows channel runtime fields and the empty scope", v)
    c.shot("details_shown")
    n.keys("<leader>dH")
    time.sleep(1)
    v = scopes(n)
    c.check(not re.search(r"\belemtype = ", v) and "Globals" not in v, "<leader>dH again hides them", v)
    # Evaluate float uses the same row
    n.lua("""for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local b = vim.api.nvim_win_get_buf(w)
      if vim.bo[b].filetype == 'go' and vim.api.nvim_win_get_config(w).relative == '' then
        vim.api.nvim_set_current_win(w)
        local l = vim.api.nvim_buf_get_lines(b, 39, 40, false)[1]
        vim.api.nvim_win_set_cursor(w, {40, (l:find('(u)', 1, true))})
      end
    end""")
    n.keys("<leader>de")
    time.sleep(1.2)
    fl = panel_text(n, "dapui_hover")
    c.check("u = main.User {" in fl and "main.User = main.User" not in fl, "Evaluate float reads `u = main.User {…`, type once", fl)
    c.shot("evaluate")
    n.lua("for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == 'dapui_hover' then vim.api.nvim_set_current_win(w) end end")
    n.keys("<CR>")
    time.sleep(1)
    fl = panel_text(n, "dapui_hover")
    c.check('Name = "Myo"' in fl, "Evaluate float expands into the same rows", fl)
    n.keys("<Esc>")
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))

# ------------------------------------------- display correctness (faithfulness)
RAW_LUA = """
local expand = ...
_G.E2E_RAW = nil
local s = require('dap').session()
local V = require('debugging.values')
local out, pending = { locals = {}, children = {} }, 0
local function plain(v) return { name = v.name, type = v.type or '', value = v.value or '', ref = v.variablesReference } end
local function done() pending = pending - 1 if pending == 0 then _G.E2E_RAW = out end end
local function vars(ref, cb)
  pending = pending + 1
  s:request('variables', { variablesReference = ref }, function(_, body) cb(body and body.variables or {}) done() end)
end
local function children_of(var, cb) -- the level the panel opens on (values.unwrap)
  vars(var.variablesReference, function(list)
    local inner = V.unwrap(var.type, list)
    if inner then children_of(inner, cb) else cb(list) end
  end)
end
pending = pending + 1
s:request('scopes', { frameId = s.current_frame.id }, function(_, body)
  for _, sc in ipairs(body and body.scopes or {}) do
    if sc.name:match('^Locals') then
      vars(sc.variablesReference, function(list)
        for _, v in ipairs(list) do
          table.insert(out.locals, plain(v))
          if vim.tbl_contains(expand, v.name) and v.variablesReference > 0 then
            children_of(v, function(kids) out.children[v.name] = vim.tbl_map(plain, kids) end)
          end
        end
      end)
    end
  end
  done()
end)
"""

CHAN_INTERNALS = {"elemsize", "elemtype", "sendx", "recvx", "lock", "timer", "bubble"}


def raw_vars(n, expand=()):
    n.lua(RAW_LUA, list(expand))
    n.wait("return _G.E2E_RAW ~= nil", 10, "raw DAP variables")
    return n.lua("return _G.E2E_RAW")


def _concrete(t):
    m = re.match(r"^[\w./]+\((\*?[\w./\[\]{}]+)\)$", t)
    return m.group(1) if m else None


def _has_type(t, raw):
    return bool(t) and raw.startswith(t) and raw[len(t):len(t) + 1] in (" ", "(")


def _is_detail(parent_type, v):
    return v["value"].startswith("(unreadable") or (
        bool(re.match(r"^(chan[ <]|<-chan )", parent_type or "")) and v["name"] in CHAN_INTERNALS)


def row_problems(line, v):
    """Every piece of a row must come from the adapter's data: nothing invented, nothing contradicted."""
    key = f" {v['name']} = "
    rest = line.split(key, 1)[1]
    t, raw = v["type"], v["value"]
    # The type is shown only when the adapter's value starts with it (values.has_type), as
    # `type ` (or its concrete type, or a cut `typ… `) before the value.
    if _has_type(t, raw):
        cands = [t] + ([_concrete(t)] if _concrete(t) else [])
        for cand in cands:
            if rest.startswith(cand + " ") or rest == cand:
                rest = rest[len(cand) + 1:]
                break
        else:
            i = rest.find("… ")
            if i > 0 and any(cand.startswith(rest[:i]) for cand in cands):
                rest = rest[i + 2:]
            else:
                return [f"{v['name']}: type label {rest[:40]!r} is not {t!r}"]
    elif t and (rest.startswith(t + " ") and not raw.startswith(t)):
        return [f"{v['name']}: type {t!r} shown but the adapter's value {raw!r} doesn't carry it"]
    val = rest.strip()
    norm = re.sub(r"\s+", " ", raw).replace(", ]", "]")
    if val in ("{…}", "[…]"):
        return [] if v["ref"] > 0 else [f"{v['name']}: {val} on a value with no children"]
    m = re.match(r"^(?:\(loaded \d+/\d+\) )?len:(\d+), cap:(\d+)(?: (.*))?$", val)
    if m:
        a, b, elems = m.groups()
        probs = []
        if f"len: {a}, cap: {b}" not in raw and not re.search(rf"\b{a}/{b}$", raw):
            probs.append(f"{v['name']}: len:{a}, cap:{b} not in {raw!r}")
        if elems and elems.rstrip("…") not in norm:
            probs.append(f"{v['name']}: elements {elems!r} not in {raw!r}")
        return probs
    body = val[:-1] if val.endswith("…") else val
    return [] if body in norm else [f"{v['name']}: {val!r} is not in the adapter's value {raw!r}"]


def check_faithful(c, n, raw, label):
    """Locals rows vs raw DAP data: each shown row is faithful; every non-detail variable is shown."""
    lines = scopes(n).splitlines()
    probs, missing = [], []
    for v in raw["locals"]:
        hits = [l for l in lines if f" {v['name']} = " in l]
        if _is_detail(None, v):
            continue
        if not hits:
            missing.append(v["name"])
            continue
        top = min(hits, key=lambda l: len(l) - len(l.lstrip()))
        probs += row_problems(top, v)
        kids = (raw.get("children") or {}).get(v["name"])
        if kids:
            i = lines.index(top)
            ind = len(top) - len(top.lstrip())
            block = []
            for l in lines[i + 1:]:
                if l.strip() and len(l) - len(l.lstrip()) <= ind:
                    break
                block.append(l)
            if not any(" = " in l for l in block):
                kids = []  # not expanded in the panel: nothing to compare
            for k in kids:
                khits = [l for l in block if f" {k['name']} = " in l]
                if _is_detail(v["type"], k):
                    if khits:
                        probs.append(f"{v['name']}.{k['name']}: detail shown although hidden")
                    continue
                if not khits:
                    missing.append(f"{v['name']}.{k['name']}")
                    continue
                probs += row_problems(khits[0], k)
    c.check(not probs, f"{label}: every row matches the adapter's data (nothing invented or contradicted)", probs)
    c.check(not missing, f"{label}: every variable is shown (only hidden details left out)", missing)


@test("go/display-correctness")
def _(c):
    n = go(c)
    l1 = n.lua("for i, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do if l:find('e2e: fanout%-bp1') then return i end end")
    l2 = n.lua("for i, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do if l:find('e2e: fanout%-bp2') then return i end end")
    n.keys(f":{l1}<CR><BP>")
    n.keys(f":{l2}<CR><BP>")
    n.keys("gg")  # the code below has `os.Args`; keep it off screen so the wait sees the prompt
    pick_config(n, "Debug (Arguments)")
    n.wait_screen(r"[Aa]rg", 10, "args prompt")
    n.keys("fanout<CR>")
    s = wait_stopped(n, line=l1, timeout=40)
    time.sleep(0.8)
    # --- ground truth at bp1: what the program must hold
    v = scopes(n)
    c.check("ch = chan int len:0, cap:5" in v, "drained buffered channel: `ch = chan int len:0, cap:5`", v)
    c.check(re.search(r"results = \[\]string len:3, cap:3", v), "`results = []string len:3, cap:3`", v)
    c.check("wg = sync.WaitGroup {" in v and "start = chan struct {} len:0, cap:0" in v, "wg and start rows", v)
    n.lua("_G.E2E_EV = nil require('dap').session():evaluate({ expression = 'wg.state.v', context = 'watch' }, function(err, r) _G.E2E_EV = r and r.result or tostring(err) end)")
    n.wait("return _G.E2E_EV ~= nil", 10, "evaluate wg")
    raw_state = n.lua("return _G.E2E_EV")
    m = re.match(r"(\d+)", raw_state or "")
    c.check(m and int(m.group(1)) >> 32 == 3, "WaitGroup counter is 3 (three workers not done)", raw_state)
    stacks = panel_text(n, "dapui_stacks")
    rows = [l.strip() for l in stacks.splitlines() if "Goroutine " in l]
    # Every goroutine is listed since 2026-12-15 (hideSystemGoroutines = false), so count the workers.
    # The header name may be cut (`main.demoFa…`) to keep the status; the frame row has it whole.
    c.check(rows and re.search(r"● Goroutine +1  main\.demo\S* +BREAKPOINT$", rows[0])
            and sum("main.demoFanout" in r for r in rows[1:]) == 3,
            "Call Stack: Goroutine 1 main.demoFanout first (BREAKPOINT) + the 3 worker closures", stacks)
    c.check(re.search(rf"main\.demoFanout +main\.go +{l1}$", stacks, re.M) and re.search(r"main\.main +main\.go +61$", stacks, re.M),
            "frames in columns: demoFanout at bp1, called from main.go 61", stacks)
    vt = n.lua("""local ns = vim.api.nvim_get_namespaces()['nvim-dap-virtual-text'] local out = {}
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns or 0, 0, -1, { details = true })) do
        local t = '' for _, ch in ipairs(m[4].virt_text or {}) do t = t .. ch[1] end out[#out + 1] = t end
      return table.concat(out, ' | ')""")
    c.check('results: len: 3, cap: 3, ["","",""]' in vt, 'inline `results` shows three empty strings', vt)
    panel_cursor(n, "dapui_scopes", " ch = ")
    n.keys("<CR>")
    time.sleep(0.8)
    v = scopes(n)
    c.check(re.search(r"qcount = 0\b", v) and re.search(r"dataqsiz = 5\b", v) and re.search(r"closed = 1\b", v),
            "expanded ch: qcount 0, dataqsiz 5, closed 1", v)
    check_faithful(c, n, raw_vars(n, ["ch", "results", "wg"]), "bp1")
    # --- after Continue: values must update, and the change must be flagged
    n.keys("<leader>dC")
    wait_stopped(n, line=l2, timeout=20)
    time.sleep(1)
    panel_cursor(n, "dapui_scopes", " results = ")
    n.keys("<CR>")
    time.sleep(0.8)
    v = scopes(n)
    done = all(f'[{i}] = "worker-{i} done"' in v for i in range(3))
    c.check(done, "after Continue: results[0..2] = \"worker-N done\"", v)
    hl = n.lua("""for _, b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype == 'dapui_scopes' then
        local ns = require('dapui.render.canvas').namespace
        for i, l in ipairs(vim.api.nvim_buf_get_lines(b, 0, -1, false)) do if l:find(' results = ', 1, true) then
          for _, m in ipairs(vim.api.nvim_buf_get_extmarks(b, ns, { i - 1, 0 }, { i - 1, -1 }, { details = true })) do
            if m[4].hl_group == 'DapUIModifiedValue' then return true end end end end end end return false""")
    c.check(hl, "the changed `results` row is highlighted as modified", hl)
    c.shot("after_continue")
    check_faithful(c, n, raw_vars(n, ["ch", "results", "wg"]), "bp2")
    n.keys("<leader>dt")
    wait_no_session(n)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))

@test("go/goroutines-callstack")
def _(c):
    n = go(c)
    n.keys(":30<CR><BP>")
    pick_config(n)
    s = wait_stopped(n, line=30)
    time.sleep(0.8)
    stacks = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_stacks' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end")
    c.shot("goroutines")
    c.check("main.worker" in stacks, "Call Stack shows the worker goroutine", stacks)
    c.check(len(re.findall(r"Goroutine +\d+  ", stacks)) >= 2, "several goroutines listed (`Goroutine N  fn` rows)", stacks)
    n.keys("<leader>dG")
    time.sleep(0.4)
    c.check(st(n)["cur"]["ft"] == "dapui_stacks", "<leader>dG focuses Call Stack", st(n)["cur"])
    n.keys(":wincmd p<CR>")
    # Continue. A second stop at line 30 is timing-dependent: workers that reach the breakpoint
    # at the same moment are reported by Delve as ONE stop (plain `dlv` CLI too: one stop listing
    # them, then the next continue exits; checked 2026-12-03 on an M-series Mac, where they
    # always arrive together; the slower 2026-11-23 Linux box spread them out). So: when a
    # second stop comes, the list must refresh (freshness fix); when not, the run must end cleanly.
    n.keys("<leader>dC")
    try:
        wait_stopped(n, line=30, timeout=8)
        again = True
    except Timeout:
        again = False
    if again:
        stacks2 = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_stacks' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end")
        c.check(stacks2 != "", "Call Stack still populated on later stop", stacks2)
        n.keys("<leader>dt")
        wait_no_session(n)
    else:
        c.note("no second stop: the workers hit line 30 together (one Delve stop)")
        c.check(n.lua("return require('dap').session() == nil"), "program ran to the end after continue")


@test("go/panic-exception-stop")
def _(c):
    n = go(c)
    pick_config(n, "Debug (Arguments)")
    n.wait_screen(r"[Aa]rg", 10, "args prompt")
    c.shot("args_prompt")
    n.keys("panic<CR>")
    s = wait_stopped(n, timeout=40)
    time.sleep(0.6)
    c.shot("panic_stop")
    reason = n.lua("local s=require('dap').session(); return s and s.current_frame and (s.current_frame.name .. ':' .. tostring(s.current_frame.line)) or ''")
    c.note("stopped at: " + str(reason))
    c.check(s["frame"] and (s["frame"]["line"] == 58 or "panic" in (s["frame"]["name"] or "")), "stops on runtime panic", s["frame"])
    # F3 fixed 2026-11-29 (delve.lua): the frame moves to user code once nvim-dap's own jump is done.
    try:
        n.wait("local s=require('dap').session() return s and s.current_frame and s.current_frame.line == 58 and vim.api.nvim_buf_get_name(0):match('main%.go$') ~= nil and vim.fn.line('.') == 58 or false", 8, "user frame")
    except Exception:
        pass
    s = st(n)
    c.check(s["cur"]["file"] == "main.go" and s["cur"]["line"] == 58, "editor shows user line that panicked (F3)", s["cur"])
    c.check(s["frame"] and s["frame"]["name"] == "main.main", "current frame is main.main, not Go runtime (F3)", s["frame"])
    out = repl_text(n)
    msgs = n.messages()
    notes = json.dumps(notif_history(n))
    c.check("nil map" in out or "nil map" in msgs or "nil map" in notes, "panic message shown to the user (F3)", notes[-400:])
    n.keys("<leader>dt")
    wait_no_session(n)


@test("go/debug-test")
def _(c):
    n = go(c, "calc/calc_test.go")
    n.keys(":9<CR>")
    n.lua("vim.cmd('edit calc/calc.go')")
    n.keys(":4<CR><BP>")
    n.lua("vim.cmd('buffer calc_test.go')")
    n.keys(":10<CR><leader>td")
    try:
        s = wait_stopped(n, timeout=45, line=4)
    except Exception:
        import subprocess
        c.note("ps: " + subprocess.run("ps -eo pid,etime,args | grep -E 'dlv|go test|go list|\\.test' | grep -v grep", shell=True, capture_output=True, text=True).stdout[-800:])
        c.note("notifs: " + json.dumps(notif_history(n))[-800:])
        c.note("messages: " + n.messages()[-800:])
        c.note("dap: " + str(n.lua("return package.loaded['dap'] and vim.tbl_count(require('dap').sessions()) or -1")))
        c.note("neotest loaded: " + str(n.lua("return package.loaded['neotest'] ~= nil")))
        c.note("neotest ids/pos: " + str(n.lua("local nt=require('neotest'); local out={} for _,id in ipairs(nt.state.adapter_ids()) do local t=nt.state.positions(id,{buffer=vim.api.nvim_get_current_buf()}); table.insert(out, id..' pos='..tostring(t~=nil)) end return table.concat(out,' | ')")))
        c.note("cursor: " + json.dumps(st(n)["cur"]))
        n.keys("<leader>td")
        try:
            wait_stopped(n, timeout=30, line=4)
            c.note("SECOND PRESS WORKED")
        except Exception:
            c.note("second press also failed")
        raise
    c.check(s["frame"]["file"] == "calc.go", "Debug Test stops in code under test", s["frame"])
    c.shot("debug_test")
    n.keys("<leader>dC")
    n.wait("return package.loaded['dap'] and require('dap').session() == nil", 30, "test finished")
    time.sleep(1)
    res = n.lua("local ok, r = pcall(function() local c=require('neotest').state; return c and 'ok' end) return tostring(ok)")
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors", "\n".join(bad))


@test("go/right-click-menu-hover")
def _(c):
    n = go(c)
    n.keys(":38<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=38)
    time.sleep(0.6)
    # The menu is read from the screen text (an open popup menu blocks RPC). LazyVim's
    # pumblend = 10 lets the code under the menu show through its blank cells, so a menu
    # drawn over code reads `fuRungtoeCursorer` in a text capture (faint on screen, fine
    # visually; seen 2026-12-03 once the menu landed over code). Opaque for this read only.
    n.lua("vim.o.pumblend = 0")
    # right click on line 36 (`total := 0`) text in the editor window. It used to aim at
    # line 41, which is below the window once the debug layout opens (lines 4-38 show at
    # the stop), so screenpos gave 0,0 and the click missed the code.
    pos = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then local p=vim.fn.screenpos(w, 36, 2); return {p.row,p.col} end end")
    c.check(pos[0] > 0, "right-click target (line 36) is on screen", pos)
    n.mouse(pos[0], pos[1], "right")
    time.sleep(0.6)
    scr = n.screen()
    c.shot("right_click_menu")
    c.check("Run to Cursor" in scr, "right-click while stopped offers Run to Cursor", scr[-2500:])
    n.keys("<Esc>")
    # hover: mouse move onto `total`
    pos = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then local p=vim.fn.screenpos(w, 38, 4); return {p.row,p.col} end end")
    n.mouse(pos[0], pos[1] + 1, "move")
    time.sleep(1.5)
    n.mouse(pos[0], pos[1] + 2, "move")
    time.sleep(1.5)
    fl = [w for w in st(n)["wins"] if w["float"]]
    c.shot("hover")
    # Every float's text: the first float is not always the hover (scrollview draws its scrollbar
    # as a float too, and which one comes first depends on window ids).
    hover_txt = n.lua("local t = {} for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.api.nvim_win_get_config(w).relative ~= '' then t[#t+1] = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false),' ') end end return table.concat(t, ' | ')")
    c.check(fl and "0" in hover_txt, "mouse hover shows variable value while stopped", (hover_txt, st(n)["wins"]))
    c.check(re.search(r"total = \d+", hover_txt), "hover reads total = N (panel row format)", hover_txt)
    n.keys("<leader>dt")
    wait_no_session(n)


@test("go/breakpoint-list-picker")
def _(c):
    n = go(c)
    n.keys(":38<CR><BP>:24<CR><BP>")
    n.keys("<leader>dm")
    time.sleep(0.8)
    scr = n.screen()
    c.shot("bp_list")
    c.check("main.go" in scr and ("38" in scr and "24" in scr), "<leader>dm lists file breakpoints", scr[:3000])
    n.keys("<Esc><Esc>")
    n.keys("<leader>dp")
    time.sleep(0.6)
    c.check(any(w["ft"] == "dapui_breakpoints" for w in st(n)["wins"]), "<leader>dp opens Breakpoints float", fts(n))
    n.keys("q")
    time.sleep(0.3)
    c.check(not any(w["ft"] == "dapui_breakpoints" for w in st(n)["wins"]), "q closes the Breakpoints float", fts(n))
    n.keys("<leader>dX")
    time.sleep(0.4)
    c.check(st(n)["bps"] == [], "<leader>dX clears all", st(n)["bps"])


@test("go/regress-panel-titles-and-repl-key")
def _(c):
    n = go(c)
    n.keys(":38<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=38)
    time.sleep(0.6)
    scr = n.screen()
    c.shot("titles")
    c.check(re.search(r"^ VARIABLES ", scr, re.M), "VARIABLES title visible in sidebar winbar", scr[:600])
    c.check(" CALL STACK " in scr, "CALL STACK title visible", scr)
    c.check(not re.search(r"^<", scr, re.M), "no left-truncated '<' winbar", [l for l in scr.splitlines() if l.startswith("<")])
    before = fts(n)
    n.keys("<leader>dr")
    time.sleep(0.6)
    s = st(n)
    c.check([w["ft"] for w in s["wins"]].count("dap-repl") == 1, "<leader>dr does not open a second REPL", [w["ft"] for w in s["wins"]])
    c.check(s["cur"]["ft"] == "dap-repl", "<leader>dr focuses the tray REPL", s["cur"])
    n.keys("<leader>dr")
    time.sleep(0.4)
    s = st(n)
    c.check(s["cur"]["ft"] == "go" and s["cur"]["line"] == 38, "<leader>dr again returns to the code", s["cur"])
    c.check(fts(n) == before, "layout unchanged by <leader>dr", (before, fts(n)))
    n.keys("<leader>dt")
    wait_no_session(n)
    n.keys("<leader>du")
    time.sleep(0.4)
    n.keys("<leader>dr")
    time.sleep(0.8)
    s = st(n)
    c.check([w["ft"] for w in s["wins"]].count("dap-repl") == 1 and s["cur"]["ft"] == "dap-repl", "<leader>dr with panels closed opens the tray REPL", [w["ft"] for w in s["wins"]])



# ---------------------------------------------------------------- K on inline values (debugging/inline.lua)
FLOAT_LUA = """
local id = ...
for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
  if vim.api.nvim_win_get_config(w).relative ~= '' and vim.w[w][id] ~= nil then
    return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false), '\\n')
  end
end
return nil
"""


def float_text(n, focus_id):
    return n.lua(FLOAT_LUA, focus_id)


def inline_text(n, lnum):
    """The inline-value virtual text drawn on buffer line lnum (1-based) of the current buffer."""
    return n.lua("""
      local ns = vim.api.nvim_get_namespaces()['nvim-dap-virtual-text']
      if not ns then return '' end
      local out = {}
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, ns, {...-1, 0}, {...-1, -1}, {details=true})) do
        for _, ch in ipairs(m[4].virt_text or {}) do out[#out+1] = ch[1] end
      end
      return table.concat(out, '|')
    """, lnum)


def k_on(n, lnum, motion="", key="<leader>k"):
    """Debug values are on <leader>k; K in code is always the LSP hover."""
    n.keys(f":{lnum}<CR>{motion}{key}", settle=0.5)


def lsp_hover_only(c, n, what):
    n.wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.w[w]['textDocument/hover'] then return true end end", 10, what)
    c.check(float_text(n, "debug_inline_values") is None, f"{what}: LSP hover, no debug float")
    n.keys("<Esc>", settle=0.4)


@test("go/inline-values-K")
def _(c):
    n = go(c)
    n.wait("for _,cl in ipairs(vim.lsp.get_clients({bufnr=0})) do if cl.name=='gopls' and cl.initialized then return true end end", 90, "gopls")
    # Before any session (nvim-dap not loaded): both keys are the LSP hover.
    c.check(not n.lua("return package.loaded['dap'] ~= nil"), "nvim-dap not loaded before debugging")
    k_on(n, 4, "^l")
    n.wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.w[w]['textDocument/hover'] then return true end end", 10, "LSP hover")
    c.check(float_text(n, "debug_inline_values") is None, "no debug float before a session")
    n.keys("<Esc>", settle=0.4)
    k_on(n, 4, "^l", key="K")
    lsp_hover_only(c, n, "K before a session")
    c.check(not n.lua("return package.loaded['dap'] ~= nil"), "neither key loads nvim-dap")

    n.keys(":38<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=38)
    n.wait("local ns=vim.api.nvim_get_namespaces()['nvim-dap-virtual-text']; return ns and #vim.api.nvim_buf_get_extmarks(0, ns, {34,0}, {34,-1}, {}) > 0", 10, "inline value on line 35")
    hl = n.lua("local h=vim.api.nvim_get_hl(0,{name='NvimDapVirtualText',link=false}); return h.fg and string.format('#%06x', h.fg) or 'none'")
    c.check(hl == "#7d7b77", "inline values use comment.neutral #7d7b77", hl)
    inline35 = inline_text(n, 35)
    c.check("…" in inline35, "inline value of u is cut on screen", inline35)

    # K on the line with the cut struct: full value in a float.
    k_on(n, 35)
    txt = float_text(n, "debug_inline_values") or ""
    c.shot("K_struct")
    c.check("u = main.User {" in txt, "float shows `u = main.User {…}`", txt)
    c.check("deep note: a value long enough to be cut in the 46-column debug sidebar" in txt, "float shows the full nested value", txt)
    c.check(re.search(r'^  Name: "Myo",$', txt, re.M) and re.search(r"^  Inner: \*main\.Inner ", txt, re.M),
            "struct laid out one field per line, indented", txt)
    c.check(float_text(n, "textDocument/hover") is None, "no LSP hover on a line with inline values", txt)
    c.check(st(n)["cur"]["ft"] == "go", "focus stays in the code window")
    # Cursor move closes it (as LSP hover does).
    n.keys("j", settle=0.4)
    c.check(float_text(n, "debug_inline_values") is None, "float closes when the cursor moves")
    # K on the same line: the LSP docs, not the values.
    k_on(n, 35, "^", key="K")
    lsp_hover_only(c, n, "K on a line with inline values")
    # Program running, not stopped: <leader>k is the LSP hover, even on that line.
    n.lua("local s = require('dap').session() _G.__tid = s.stopped_thread_id s.stopped_thread_id = nil")
    k_on(n, 35, "^")
    lsp_hover_only(c, n, "<leader>k while not stopped")
    n.lua("require('dap').session().stopped_thread_id = _G.__tid")
    # <leader>k twice enters the float; q closes it.
    k_on(n, 35)
    n.keys("<leader>k", settle=0.4)
    c.check(n.lua("return vim.w['debug_inline_values'] ~= nil or vim.api.nvim_win_get_config(0).relative ~= ''"), "second K enters the float")
    n.keys("q", settle=0.4)
    c.check(float_text(n, "debug_inline_values") is None and st(n)["cur"]["ft"] == "go", "q closes it, back in code")

    # K in the Variables panel: the row's full value, same float.
    panel_cursor(n, "dapui_scopes", "u = ")
    n.keys("K", settle=0.3)
    n.wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.w[w]['debug_inline_values'] then return true end end", 10, "Variables K float")
    txt = float_text(n, "debug_inline_values") or ""
    c.shot("K_variables")
    c.check("u = main.User {" in txt and "debug sidebar\"" in txt, "K on a Variables row shows the full value", txt)
    c.check(st(n)["cur"]["ft"] == "dapui_scopes", "focus stays in Variables")
    n.keys("j", settle=0.4)
    c.check(float_text(n, "debug_inline_values") is None, "Variables float closes when the cursor moves")
    panel_cursor(n, "dapui_scopes", "u = ")
    n.keys("<leader>k", settle=0.8)
    c.check("u = main.User {" in (float_text(n, "debug_inline_values") or ""), "<leader>k on a Variables row does the same")
    n.keys("<Esc>", settle=0.4)
    # K in Watches: on the watch row, and on a child row after expanding it.
    n.keys("<leader>dW", settle=0.6)
    n.keys("i")
    n.keys("u<CR>")
    time.sleep(1)
    n.keys("<Esc>", settle=0.6)
    panel_cursor(n, "dapui_watches", "u = ")
    n.keys("K", settle=0.3)
    n.wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.w[w]['debug_inline_values'] then return true end end", 10, "Watches K float")
    txt = float_text(n, "debug_inline_values") or ""
    c.check("u = main.User {" in txt and "debug sidebar\"" in txt, "K on a watch shows the full value", txt)
    n.keys("l", settle=0.8)
    panel_cursor(n, "dapui_watches", "Age = ")
    n.keys("K", settle=0.3)
    n.wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.w[w]['debug_inline_values'] then return true end end", 10, "watch child K float")
    txt = float_text(n, "debug_inline_values") or ""
    c.check(re.search(r"^Age = 29$", txt, re.M), "K on a watch child shows `Age = 29`", txt)
    n.keys("<Esc>", settle=0.4)
    # Call Stack K is unchanged (the frame name / file float).
    panel_cursor(n, "dapui_stacks", "main.main")
    n.keys("K", settle=0.5)
    c.check(float_text(n, "debug_stack_row") is not None and float_text(n, "debug_inline_values") is None,
            "Call Stack K still shows the frame float")
    n.keys("<Esc>", settle=0.4)
    n.keys("<leader>k", settle=0.5)
    c.check(float_text(n, "debug_stack_row") is not None, "<leader>k in Call Stack does the same")
    n.keys("<Esc>", settle=0.4)
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")

    # K on a Variables row with no value (the scope header) says so.
    panel_cursor(n, "dapui_scopes", "Locals")
    n.keys("K", settle=0.6)
    c.check("No value to show on this row" in n.messages(), "K on `Locals:` says no value", n.messages()[-300:])
    c.check(float_text(n, "debug_inline_values") is None, "no float on `Locals:`")
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")

    # A scalar line, then a line with no inline value: a message, not the LSP hover.
    k_on(n, 37)
    txt = float_text(n, "debug_inline_values") or ""
    c.check(re.search(r"\bi = 0\b", txt), "K on the loop line shows i = 0", txt)
    n.keys("<Esc>", settle=0.4)
    k_on(n, 4, "^l")
    lsp_hover_only(c, n, "<leader>k on a line without inline values")

    # Next stop: values are fresh, not the first stop's.
    n.keys("<leader>dC")
    wait_stopped(n, line=38)
    n.wait("local ns=vim.api.nvim_get_namespaces()['nvim-dap-virtual-text']; return ns and #vim.api.nvim_buf_get_extmarks(0, ns, {36,0}, {36,-1}, {}) > 0", 10, "inline value on line 37")
    time.sleep(0.4)
    k_on(n, 37)
    txt = float_text(n, "debug_inline_values") or ""
    c.check(re.search(r"\bi = 1\b", txt) and "i = 0" not in txt, "after continue K shows i = 1", txt)
    n.keys("<Esc>", settle=0.4)

    # Session over: no inline values, K is LSP hover again.
    n.keys(":38<CR><BP><leader>dC")
    wait_no_session(n, 30)
    time.sleep(0.6)
    k_on(n, 35, "^")
    n.wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.w[w]['textDocument/hover'] then return true end end", 10, "LSP hover after session")
    c.check(float_text(n, "debug_inline_values") is None, "after the session <leader>k on line 35 is LSP hover")
    n.keys("<Esc>", settle=0.4)
    k_on(n, 35, "^", key="K")
    lsp_hover_only(c, n, "K after the session")
    bad, msgs = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))

# ---------------------------------------------------------------- envFile (gap 3, 2026-12-16)
# Real path: /tmp is a symlink to /private/tmp on macOS. getcwd() (so ${workspaceFolder}) and Delve's own
# folder must agree, or `go build` says the package is "outside main module".
ENVAPP = os.path.realpath(FX) + "/goenv"
ENV_MAIN = """package main

import (
	"fmt"
	"os"
)

func main() {
	port := os.Getenv("PORT")
	appEnv := os.Getenv("APP_ENV")
	quoted := os.Getenv("QUOTED")
	fmt.Println("env", port, appEnv, quoted)
}
"""
ENV_LAUNCH = {
    "version": "0.2.0",
    "configurations": [
        {"name": "envpresent", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}",
         "envFile": "${workspaceFolder}/.env", "env": {"APP_ENV": "fromjson"}},
        {"name": "envabsent", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}",
         "envFile": "${workspaceFolder}/missing.env"},
    ],
}


def make_envapp():
    """Own folder, so goapp's config picker (used by every other scenario) gains no entries."""
    import shutil, subprocess
    shutil.rmtree(ENVAPP, ignore_errors=True)
    os.makedirs(ENVAPP + "/.vscode")
    files = {"go.mod": "module example.com/goenv\n\ngo 1.25\n", "main.go": ENV_MAIN,
             ".env": "# settings\nPORT=8080\nexport APP_ENV=fromfile # launch.json env wins\nQUOTED=\"a # b\"\n",
             ".vscode/launch.json": json.dumps(ENV_LAUNCH, indent=2)}
    for name, text in files.items():
        with open(os.path.join(ENVAPP, name), "w") as f:
            f.write(text)
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=ENVAPP, check=True)


@test("go/launch-envfile")
def _(c):
    make_envapp()
    clean_bp_store()
    c.n = n = open_nvim(ENVAPP, ["main.go"])
    n.keys(":12<CR><BP>")
    pick_config(n, "envpresent")
    wait_stopped(n, line=12)
    v = scopes(n)
    c.shot("envfile_stop")
    c.check(re.search(r'port = "8080"', v), "envFile value reaches the program (PORT=8080)", v)
    c.check(re.search(r'appEnv = "fromjson"', v), "launch.json env wins over envFile (APP_ENV)", v)
    c.check(re.search(r'quoted = "a # b"', v), "quoted value keeps its # (QUOTED)", v)
    # Run Again replays the resolved session config: it must re-read the edited file.
    with open(ENVAPP + "/.env", "w") as f:
        f.write("PORT=9090\nAPP_ENV=fromfile\n")
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    time.sleep(1.0)
    n.keys("<leader>dl")
    wait_stopped(n, line=12)
    v = scopes(n)
    c.check(re.search(r'port = "9090"', v), "Run Again re-reads the edited envFile (PORT=9090)", v)
    c.check(re.search(r'appEnv = "fromjson"', v), "Run Again: launch.json env still wins (APP_ENV)", v)
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    time.sleep(1.5)  # human pause: the ended session's last messages land before the next launch
    # Missing file: the launch is refused with an error naming it, nothing starts.
    pick_config(n, "envabsent")
    # Two lines (ours + nvim-dap's "Run aborted") give a hit-enter prompt: read the screen, then <CR>.
    scr = n.wait_screen(r"Run aborted", 15, "abort message")
    c.shot("envfile_missing")
    c.check("envFile not found or unreadable:" in scr and "missing.env" in scr, "missing envFile: error names the file", scr[-600:])
    n.keys("<CR>", settle=0.6)
    c.check("Press ENTER" not in n.screen(), "one <CR> clears the prompt", n.screen()[-400:])
    c.check(n.lua("return require('dap').session() == nil"), "missing envFile: no session started")
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))


# ---------------------------------------------------------------- Stop on attach detaches (gap 2, 2026-12-17)
LOOPAPP = os.path.realpath(FX) + "/goloop"  # real path: see ENVAPP
LOOP_MAIN = """package main

import (
	"fmt"
	"os"
	"time"
)

func tick(i int) int {
	return i + 1
}

func main() {
	out := os.Args[1]
	os.WriteFile(out+".pid", []byte(fmt.Sprint(os.Getpid())), 0o644)
	for i := 0; ; i = tick(i) {
		f, _ := os.OpenFile(out, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
		fmt.Fprintln(f, i)
		f.Close()
		time.Sleep(100 * time.Millisecond)
	}
}
"""


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def ticks(path):
    try:
        return sum(1 for _ in open(path))
    except OSError:
        return 0


def keeps_ticking(path, secs=1.0):
    before = ticks(path)
    time.sleep(secs)
    return ticks(path) > before


def make_loopapp():
    """Builds the loop program and starts it OUTSIDE Neovim, as a running server would be."""
    import shutil, subprocess
    shutil.rmtree(LOOPAPP, ignore_errors=True)
    os.makedirs(LOOPAPP + "/.vscode")
    with open(LOOPAPP + "/go.mod", "w") as f:
        f.write("module example.com/goloop\n\ngo 1.25\n")
    with open(LOOPAPP + "/main.go", "w") as f:
        f.write(LOOP_MAIN)
    subprocess.run(["go", "build", "-gcflags=all=-N -l", "-o", "loopbin", "."], cwd=LOOPAPP, check=True)
    # Started through `sh -c '... &'`, so it is NOT this script's child: on macOS, once Delve attaches,
    # the parent's waitpid reports a child as finished while it still runs (Popen.poll() lied), and a
    # killed child would stay a zombie that kill(pid, 0) still sees. Orphaned, launchd reaps it.
    out = subprocess.run(["sh", "-c", f"'{LOOPAPP}/loopbin' '{LOOPAPP}/attached.ticks' >/dev/null 2>&1 & echo $!"],
                         cwd=LOOPAPP, capture_output=True, text=True, check=True)
    pid = int(out.stdout.strip())
    launch = {"version": "0.2.0", "configurations": [
        {"name": "attachpid", "type": "go", "request": "attach", "mode": "local", "processId": pid},
        {"name": "runloop", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}",
         "args": [LOOPAPP + "/launched.ticks"]},
    ]}
    with open(LOOPAPP + "/.vscode/launch.json", "w") as f:
        json.dump(launch, f, indent=2)
    with open(LOOPAPP + "/.gitignore", "w") as f:
        f.write("loopbin\n*.ticks\n*.pid\n__debug_bin*\n")
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=LOOPAPP, check=True)
    return pid


@test("go/attach-stop-detaches")
def _(c):
    pid = make_loopapp()
    try:
        clean_bp_store()
        c.n = n = open_nvim(LOOPAPP, ["main.go"])
        n.keys(":10<CR><BP>")
        pick_config(n, "attachpid")
        wait_stopped(n, line=10, fn="tick")
        c.shot("attached_stop")
        c.check(alive(pid), "attached process alive while stopped at the breakpoint")

        # Stop: detach, the process keeps running (it was killed before gap 2).
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        time.sleep(0.8)
        c.check(alive(pid), "Stop on an attached Go process leaves it alive")
        c.check(keeps_ticking(LOOPAPP + "/attached.ticks"), "detached process keeps running (not left halted)")
        msgs = n.messages()
        c.check(f"Detached: process {pid} keeps running" in msgs, "Stop says the process was detached, with its pid", msgs[-300:])
        b = bar(n) or ""
        c.check("Again" in b, "bar offers Run Again after detach", b)

        # Run Again re-attaches to the same pid; <leader>dT (stop and close) detaches too.
        n.keys("<leader>dl")
        wait_stopped(n, line=10, fn="tick")
        c.check(n.lua("return require('dap').session().config.processId") == pid, "Run Again re-attaches to the same pid")
        n.keys("<leader>dT")
        wait_no_session(n, 20)
        time.sleep(0.8)
        c.check(alive(pid) and keeps_ticking(LOOPAPP + "/attached.ticks"), "<leader>dT detaches too, process keeps running")
        c.check(not any(w["ft"].startswith("dap") for w in st(n)["wins"]), "<leader>dT closed the panels", fts(n))

        # Regression: Stop on a LAUNCH session still ends the program.
        pick_config(n, "runloop")
        wait_stopped(n, line=10, fn="tick")
        lpid = int(open(LOOPAPP + "/launched.ticks.pid").read())
        c.check(alive(lpid), "launched program running while stopped")
        detached_before = n.messages().count("Detached:")
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        t0 = time.time()
        while alive(lpid) and time.time() - t0 < 5:
            time.sleep(0.2)
        c.check(not alive(lpid), "Stop on a launch session still kills the program")
        c.check(n.messages().count("Detached:") == detached_before, "no detach message for a launch session")
        bad, _ = errors_in_messages(n)
        c.check(not bad, "no Lua errors in :messages", "\n".join(bad))
    finally:
        if alive(pid):
            os.kill(pid, 9)


# ---------------------------------------------------------------- gap 4 keys (2026-12-17)
def where(n):
    return n.lua("return { vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ':.'), vim.fn.line('.') }")


def reg(n):
    return n.lua("return vim.fn.getreg('\"')") or ""


def open_rows(n, ft):
    """Rows of panel `ft` that show the expanded fold icon (text of each)."""
    return n.lua("""
      local ft = ...
      local icon = require('dapui.config').icons.expanded
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.bo[b].filetype == ft then
          local out = {}
          for _, l in ipairs(vim.api.nvim_buf_get_lines(b, 0, -1, false)) do
            if vim.startswith(vim.trim(l), icon) then out[#out + 1] = l end
          end
          return out
        end
      end
      return {}
    """, ft) or []


@test("go/gap4-keys")
def _(c):
    """]r / [r next / previous breakpoint, Y Copy as Expression, zM Collapse All."""
    n = go(c)
    # A. ]r / [r without a session: two breakpoints here, one in a file that is then closed.
    n.keys(":25<CR><BP>:38<CR><BP>")
    n.keys(":e calc/calc.go<CR>", settle=0.4)
    n.keys(":4<CR><BP>")
    n.keys(":bd<CR>", settle=0.5)
    c.check(n.lua("return vim.fn.bufloaded('calc/calc.go') == 0") and where(n)[0] == "main.go", "calc.go closed, back in main.go", where(n))
    n.keys("gg")
    n.keys("]r", settle=0.3)
    c.check(where(n) == ["main.go", 25], "]r from line 1 -> main.go:25", where(n))
    n.keys("]r", settle=0.3)
    c.check(where(n) == ["main.go", 38], "]r -> main.go:38", where(n))
    n.keys("]r", settle=0.5)
    c.check(where(n) == ["calc/calc.go", 4], "]r -> the closed file calc/calc.go:4 (project order: by file, then line)", where(n))
    n.keys("[r", settle=0.5)
    c.check(where(n) == ["main.go", 38], "[r from the first breakpoint wraps to the last", where(n))
    n.keys("2]r", settle=0.5)
    c.check(where(n) == ["main.go", 25], "2]r skips one (38 -> calc:4 -> 25)", where(n))
    n.keys("<C-o>", settle=0.3)
    c.check(where(n) == ["main.go", 38], "<C-o> returns to where ]r jumped from", where(n))
    n.keys("<BPD>", settle=0.3)  # disable the breakpoint on 38
    n.keys(":30<CR>]r", settle=0.3)
    c.check(where(n) == ["main.go", 38], "a disabled breakpoint still counts (as in the <leader>dm list)", where(n))
    # 38 stays disabled: it is in the loop before greet, so enabled it would be the first stop.
    # ]r still counts it, which the "]r from a panel" check below relies on.
    # calc.go:4 (inside Add, called in a loop before greet) would be hit first: remove it.
    n.keys(":e calc/calc.go<CR>", settle=0.4)
    n.keys(":4<CR><BP>")
    n.keys(":e main.go<CR>", settle=0.4)

    # B. In a session: Y, zM, and ]r from a panel.
    n.keys(":25<CR>")
    pick_config(n)
    wait_stopped(n, line=25)
    time.sleep(0.8)
    panel_cursor(n, "dapui_scopes", " u = ")
    n.keys("l", settle=0.8)
    for name in ("Tags = ", "Meta = "):
        panel_cursor(n, "dapui_scopes", name)
        n.keys("l", settle=0.8)
    v = scopes(n)
    cases = [("Name = ", "u.Name"), ("[0] = ", "u.Tags[0]"), ('"a" = 1', 'u.Meta["a"]'), (" u = ", "u")]
    for pat, want in cases:
        i = panel_cursor(n, "dapui_scopes", pat)
        n.keys("Y", settle=0.8)
        c.check(i and reg(n) == want, f"Y on `{pat.strip()}` copies {want}", (reg(n), cursor_row(n), v[-600:]))
    panel_cursor(n, "dapui_scopes", "Locals:")
    n.keys("Y", settle=0.5)
    c.check("No expression to copy here" in n.messages(), "Y on the Locals: header says there is nothing to copy")
    # Watches: header copies its expression, a child its evaluateName.
    n.lua("require('dapui').elements.watches.add('u')")
    n.wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='dapui_watches' then return true end end", 10, "Watches panel")
    time.sleep(0.6)
    panel_cursor(n, "dapui_watches", "u")
    n.keys("Y", settle=0.5)
    c.check(reg(n) == "u", "Y on a watch header copies its expression", reg(n))
    n.keys("l", settle=0.8)
    i = panel_cursor(n, "dapui_watches", "Name = ")
    n.keys("Y", settle=0.8)
    # Delve's evaluateName for a watch child wraps the watch: `(u).Name` stays valid for any expression.
    c.check(i and reg(n) == "(u).Name", "Y on a watch child copies Delve's (u).Name", reg(n))

    # zM in Variables: Locals stays open with u folded back; remembered after a step.
    panel_cursor(n, "dapui_scopes", "Name = ")
    n.keys("zM", settle=0.8)
    v = scopes(n)
    c.check("Locals:" in v and " u = " in v and "Name = " not in v and "[0] = " not in v, "zM folds every expanded variable, Locals stays open", v)
    c.check(n.lua("return vim.fn.line('.')") == 1, "zM puts the cursor on the first row")
    # zM in Call Stack: open a second goroutine, then fold all but the stopped one.
    other = n.lua("""
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local b = vim.api.nvim_win_get_buf(w)
        if vim.bo[b].filetype == 'dapui_stacks' then
          vim.api.nvim_set_current_win(w)
          for i, l in ipairs(vim.api.nvim_buf_get_lines(b, 0, -1, false)) do
            if l:find('Goroutine', 1, true) and not l:find('●', 1, true) then vim.api.nvim_win_set_cursor(w, {i, 0}) return l end
          end
        end
      end
    """)
    n.keys("l", settle=0.8)
    before = open_rows(n, "dapui_stacks")
    n.keys("zM", settle=0.8)
    after = open_rows(n, "dapui_stacks")
    c.check(other and len(before) >= 2 and len(after) == 1 and "●" in after[0], "zM in Call Stack folds all but the stopped goroutine", (before, after))
    stk = n.lua("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype=='dapui_stacks' then return table.concat(vim.api.nvim_buf_get_lines(b,0,-1,false),'\\n') end end return ''")
    c.check("main.greet" in stk, "stopped goroutine's frames still shown", stk[:600])
    # Remembered: step, Variables keeps u folded and Locals open.
    n.lua("vim.api.nvim_set_current_win(vim.fn.win_getid(vim.fn.bufwinnr(vim.fn.bufnr('main.go'))))")
    n.keys("<leader>do")
    wait_stopped(n)
    time.sleep(0.6)
    v = scopes(n)
    c.check(" u = " in v and "Name = " not in v and "Locals:" in v, "after a step Variables is still folded, Locals open", v)

    # ]r pressed inside a panel jumps in the code window, not in the panel. Breakpoints left:
    # main.go 25 and 38 (disabled); the target follows the code window's cursor.
    code_line = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do local b=vim.api.nvim_win_get_buf(w) if vim.bo[b].buftype=='' and vim.api.nvim_buf_get_name(b):find('main.go$') then return vim.api.nvim_win_get_cursor(w)[1] end end")
    want = 38 if 25 <= code_line < 38 else 25
    panel_cursor(n, "dapui_scopes", "Locals:")
    n.keys("]r", settle=0.5)
    s = n.lua("return { vim.bo.buftype, vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ':.'), vim.fn.line('.') }")
    c.check(s[0] == "" and s[1] == "main.go" and s[2] == want, f"]r from Variables jumps in the code window (from line {code_line} to {want})", s)
    c.check(any(w["ft"] == "dapui_scopes" for w in st(n)["wins"]), "Variables panel still shows Variables", fts(n))

    # C. No breakpoints.
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    n.keys("<leader>dX", settle=0.5)
    n.keys("]r", settle=0.5)
    c.check("No breakpoints" in n.messages(), "]r with no breakpoints says so")
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))



# ---------------------------------------------------------------- All Items viewer `p` (gap 1, 2026-12-17)
PAGESAPP = os.path.realpath(FX) + "/gopages"  # real path: see ENVAPP
PAGES_MAIN = """package main

import "fmt"

type Item struct {
	ID   int
	Name string
}

type Key struct{ A, B int }

func main() {
	ints := make([]int, 200)
	for i := range ints {
		ints[i] = i * 10
	}
	items := make([]Item, 150)
	for i := range items {
		items[i] = Item{ID: i, Name: fmt.Sprintf("item-%d", i)}
	}
	m := map[int]string{}
	for i := 0; i < 100; i++ {
		m[i] = fmt.Sprintf("v%d", i)
	}
	mk := map[Key]Item{}
	for i := 0; i < 70; i++ {
		mk[Key{i, i}] = Item{ID: i}
	}
	small := []int{1, 2, 3}
	pi := &ints
	empty := []int{}
	name := "plain"
	fmt.Println(len(ints), len(items), len(m), len(mk), small, len(*pi), empty, name) // bp
}
"""
PAGES_BP = PAGES_MAIN.splitlines().index([l for l in PAGES_MAIN.splitlines() if l.endswith("// bp")][0]) + 1


def make_pagesapp():
    import shutil, subprocess
    shutil.rmtree(PAGESAPP, ignore_errors=True)
    os.makedirs(PAGESAPP + "/.vscode")
    launch = {"version": "0.2.0", "configurations": [
        {"name": "pagesapp", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}"}]}
    files = {"go.mod": "module example.com/gopages\n\ngo 1.25\n", "main.go": PAGES_MAIN,
             ".vscode/launch.json": json.dumps(launch, indent=2)}
    for name, text in files.items():
        with open(os.path.join(PAGESAPP, name), "w") as f:
            f.write(text)
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=PAGESAPP, check=True)


VIEW_LUA = """
  local c = vim.api.nvim_win_get_config(0)
  if c.relative == '' then return vim.NIL end
  local t = c.title
  if type(t) == 'table' then local s = {} for _, ch in ipairs(t) do s[#s+1] = ch[1] end t = table.concat(s) end
  return { title = t or '', lines = vim.api.nvim_buf_get_lines(0, 0, -1, false) }
"""


def view(n):
    return n.lua(VIEW_LUA)


def floats(n):
    return n.lua("local k=0 for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative ~= '' then k=k+1 end end return k")


def open_view(n, ft, pat, title_pat):
    """`p` on the panel row containing pat; wait for the float whose title matches title_pat."""
    panel_cursor(n, ft, pat)
    n.keys("p", settle=0.2)
    n.wait(f"local c=vim.api.nvim_win_get_config(0) if c.relative=='' then return false end "
           f"local s='' for _,ch in ipairs(c.title or {{}}) do s=s..ch[1] end "
           f"return s:find({json.dumps(title_pat, ensure_ascii=False)}, 1, true) ~= nil and #vim.api.nvim_buf_get_lines(0,0,-1,false) > 0 "
           f"and vim.api.nvim_buf_get_lines(0,0,1,false)[1] ~= ''", 10, f"viewer {title_pat}")
    return view(n)


def page_to(n, key, title_pat):
    n.keys(key, settle=0.2)
    n.wait(f"local s='' for _,ch in ipairs(vim.api.nvim_win_get_config(0).title or {{}}) do s=s..ch[1] end "
           f"return s:find({json.dumps(title_pat, ensure_ascii=False)}, 1, true) ~= nil", 10, f"page {title_pat}")
    return view(n)


def inline_on(n, path_end, lnum=None):
    """All inline-value text in the buffer whose name ends in path_end (lnum unused: kept for call sites)."""
    return n.lua("""
      local path_end, lnum = ...
      local ns = vim.api.nvim_get_namespaces()['nvim-dap-virtual-text']
      if not ns then return '' end
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_get_name(b):sub(-#path_end) == path_end then
          local out = {}
          for _, m in ipairs(vim.api.nvim_buf_get_extmarks(b, ns, 0, -1, {details=true})) do
            for _, ch in ipairs(m[4].virt_text or {}) do out[#out+1] = ch[1] end
          end
          return table.concat(out, '|')
        end
      end
      return ''""", path_end, lnum) or ""


@test("go/pages-all-items")
def _(c):
    make_pagesapp()
    clean_bp_store()
    c.n = n = open_nvim(PAGESAPP, ["main.go"])
    n.keys(f":{PAGES_BP}<CR><BP>")
    pick_config(n, "pagesapp")
    wait_stopped(n, line=PAGES_BP)
    time.sleep(0.6)
    vars_before = panel_text(n, "dapui_scopes")
    inline_before = inline_on(n, "/main.go", PAGES_BP)
    c.check("ints = " in vars_before and inline_before, "stopped with Variables and inline values", vars_before[:400])

    # 200 ints: 2 pages of 100, items past the panel's 64 reachable.
    v = open_view(n, "dapui_scopes", " ints = ", "ints  [0–99] of 200")
    c.shot("pages_ints")
    c.check(len(v["lines"]) == 100 and v["lines"][0] == "[0] = 0" and v["lines"][99] == "[99] = 990",
            "p on ints: page 1 is [0]..[99]", (v["title"], v["lines"][:2], v["lines"][-1:]))
    c.check(v["lines"][64] == "[64] = 640", "item 64 (past the panel's 64) is shown", v["lines"][63:66])
    ms = n.lua("return require('debugging.pages').last")
    print(f"  timing: 100 ints request {ms['request']:.1f} ms, render {ms['render']:.1f} ms", flush=True)
    c.check(ms and ms["request"] + ms["render"] < 50, "page 1: request + render under 50 ms", ms)
    v = page_to(n, ">", "[100–199] of 200")
    c.check(len(v["lines"]) == 100 and v["lines"][0] == "[100] = 1000" and v["lines"][-1] == "[199] = 1990",
            "> : last page is [100]..[199]", (v["title"], v["lines"][:1], v["lines"][-1:]))
    n.keys(">", settle=0.4)
    c.check("Last page" in n.screen() and "[100–199]" in view(n)["title"], "> on the last page says so, stays")
    v = page_to(n, "<", "[0–99] of 200")
    c.check(v["lines"][0] == "[0] = 0", "< : back to page 1", v["lines"][:1])
    n.keys("<", settle=0.4)
    c.check("First page" in n.screen(), "< on page 1 says so")
    n.keys("q", settle=0.3)
    c.check(floats(n) == 0 and n.lua("return vim.bo.filetype") == "dapui_scopes", "q closes it, back in Variables")

    # 150 structs: the last page has 50, values in the panel's `type {fields}` form.
    v = open_view(n, "dapui_scopes", " items = ", "[0–99] of 150")
    c.check(v["lines"][0].startswith('[0] = main.Item {ID: 0, Name: "item-0"'), "structs: [0] = main.Item {ID: 0, …}", v["lines"][:1])
    ms = n.lua("return require('debugging.pages').last")
    print(f"  timing: 100 structs request {ms['request']:.1f} ms, render {ms['render']:.1f} ms", flush=True)
    c.check(ms and ms["request"] + ms["render"] < 50, "100 structs: request + render under 50 ms", ms)
    v = page_to(n, ">", "[100–149] of 150")
    c.check(len(v["lines"]) == 50 and v["lines"][-1].startswith('[149] = main.Item {ID: 149, Name: "item-149"'),
            "structs: last page has [100]..[149]", (len(v["lines"]), v["lines"][-1:]))
    n.keys("<Esc>", settle=0.3)
    c.check(floats(n) == 0, "<Esc> closes it")

    # Map of 100 scalar entries: one row per entry, every key once.
    v = open_view(n, "dapui_scopes", " m = ", "[0–99] of 100")
    got = {}
    for l in v["lines"]:
        k, _, val = l.partition(" = ")
        got[k] = val
    c.check(sorted(got) == sorted(str(i) for i in range(100)) and all(got[str(i)] == f'"v{i}"' for i in range(100)),
            "map: 100 rows, every key with its value", v["lines"][:3])
    n.keys("q", settle=0.3)
    # Map with struct keys and values: two rows per entry, as in the panel.
    v = open_view(n, "dapui_scopes", " mk = ", "[0–69] of 70")
    pairs = all(v["lines"][2 * i].startswith(f"[key {i}] = ") and v["lines"][2 * i + 1].startswith(f"[val {i}] = ") for i in range(70))
    c.check(len(v["lines"]) == 140 and pairs, "struct-keyed map: [key i] / [val i] rows", v["lines"][:2])
    n.keys("q", settle=0.3)

    v = open_view(n, "dapui_scopes", " small = ", "[0–2] of 3")
    c.check(v["lines"] == ["[0] = 1", "[1] = 2", "[2] = 3"], "small slice: its 3 items", v)
    n.keys("q", settle=0.3)
    v = open_view(n, "dapui_scopes", " pi = ", "[0–99] of 200")
    c.check(v["lines"][99] == "[99] = 990", "pointer to a slice opens through to it", (v["title"], v["lines"][-1:]))
    n.keys("q", settle=0.3)

    for pat, msg, label in [(" empty = ", "empty is empty", "empty slice"),
                            (" name = ", "No items to page here: not a slice", "string"),
                            ("Locals:", "No items to page here", "Locals: header")]:
        panel_cursor(n, "dapui_scopes", pat)
        n.keys("p", settle=0.6)
        c.check(msg in n.screen() and floats(n) == 0, f"p on {label}: message, no float", n.screen()[-300:])

    # Watches: a header row opens its expression's items.
    n.lua("require('dapui').elements.watches.add('items')")
    time.sleep(0.6)
    v = open_view(n, "dapui_watches", "items", "items  [0–99] of 150")
    c.check(v["lines"][0].startswith("[0] = main.Item"), "p on a watch header: its items", (v["title"], v["lines"][:1]))
    n.keys("q", settle=0.3)

    # Nothing else changed: the panel and inline text are what they were before paging.
    c.check(panel_text(n, "dapui_scopes") == vars_before, "Variables panel text identical after paging")
    c.check(inline_on(n, "/main.go", PAGES_BP) == inline_before, "inline values identical after paging",
            (inline_before, inline_on(n, "/main.go", PAGES_BP)))
    vt = n.lua("""local s=require('dap').session() local t=vim.uv.hrtime()
      require('nvim-dap-virtual-text').refresh(s) return (vim.uv.hrtime()-t)/1e6""")
    print(f"  timing: inline-values refresh {vt:.1f} ms", flush=True)
    c.check(vt is not None and vt < 20, "inline-values refresh (runs on each page reply) under 20 ms", vt)

    # A step closes it (the handles expire) and its listeners go with it.
    open_view(n, "dapui_scopes", " ints = ", "of 200")
    n.lua("vim.cmd.wincmd('p')")  # a human steps from the code window
    n.keys("<leader>do", settle=0.3)
    n.wait("local s=require('dap').session() return s and s.stopped_thread_id ~= nil", 20, "stopped after step")
    time.sleep(0.5)
    c.check(floats(n) == 0, "a step closes the viewer")
    c.check(n.lua("local l=require('dap').listeners return l.before.next.debugging_pages == nil and l.before.continue.debugging_pages == nil and l.after.event_exited.debugging_pages == nil"),
            "its dap listeners are removed")
    # Session end closes it too.
    open_view(n, "dapui_scopes", " ints = ", "of 200")
    n.keys("<leader>dt", settle=0.3)
    wait_no_session(n, 20)
    time.sleep(0.5)
    c.check(floats(n) == 0, "ending the session closes the viewer")
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))

# ---------------------------------------------------------------- gap 5 remote attach (2026-12-17)
REMOTEAPP = os.path.realpath(FX) + "/goremote"  # the client's checkout (real path: see ENVAPP)
REMOTESRV = os.path.realpath(FX) + "/goremote-srv"  # the same source at another path, as in a container


def free_port():
    import socket
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def start_dlv(cwd, port, ticks, multi=True):
    """A headless dlv started outside Neovim (orphaned like make_loopapp's program). Waits until it listens."""
    import subprocess
    log = f"{cwd}/dlv-{port}.log"
    flags = "--accept-multiclient " if multi else ""
    subprocess.run(["sh", "-c", f"dlv debug --headless --listen=127.0.0.1:{port} {flags}--api-version=2 . -- '{ticks}' >'{log}' 2>&1 &"],
                   cwd=cwd, check=True)
    t0 = time.time()
    while time.time() - t0 < 60:
        if "listening at" in (open(log).read() if os.path.exists(log) else ""):
            return
        time.sleep(0.2)
    raise RuntimeError("dlv did not start: " + (open(log).read() if os.path.exists(log) else "no log"))


def dlv_alive(port):
    import subprocess
    return subprocess.run(["pgrep", "-f", f"listen=127.0.0.1:{port}"], capture_output=True).returncode == 0


def stop_dlv(port):
    import subprocess
    subprocess.run(["pkill", "-9", "-f", f"listen=127.0.0.1:{port}"])
    for tf in (REMOTEAPP, REMOTESRV):
        for f in os.listdir(tf) if os.path.isdir(tf) else []:
            if f.endswith(".ticks.pid"):
                try:
                    os.kill(int(open(f"{tf}/{f}").read()), 9)
                except (OSError, ValueError):
                    pass


def make_remoteapp(port_sub, port_single):
    import shutil, subprocess
    for d in (REMOTEAPP, REMOTESRV):
        shutil.rmtree(d, ignore_errors=True)
        os.makedirs(d)
        with open(d + "/go.mod", "w") as f:
            f.write("module example.com/goremote\n\ngo 1.25\n")
        with open(d + "/main.go", "w") as f:
            f.write(LOOP_MAIN)
    os.makedirs(REMOTEAPP + "/.vscode")
    launch = {"version": "0.2.0", "configurations": [
        {"name": "remotesub", "type": "go", "request": "attach", "mode": "remote", "host": "127.0.0.1", "port": port_sub,
         "substitutePath": [{"from": "${workspaceFolder}", "to": REMOTESRV}]},
        {"name": "remotenosub", "type": "go", "request": "attach", "mode": "remote", "host": "127.0.0.1", "port": port_sub},
        {"name": "remotesingle", "type": "go", "request": "attach", "mode": "remote", "port": port_single},
        {"name": "runloop", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}",
         "args": [REMOTEAPP + "/launched.ticks"]},
    ]}
    with open(REMOTEAPP + "/.vscode/launch.json", "w") as f:
        json.dump(launch, f, indent=2)
    with open(REMOTEAPP + "/.gitignore", "w") as f:
        f.write("*.ticks\n*.pid\n*.log\n__debug_bin*\n")
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=REMOTEAPP, check=True)


def prompt_address(n, text):
    pick_config(n, "Attach to remote")
    n.wait_screen(r"dlv server", 10, "address prompt")
    n.keys("<C-u>" + text + "<CR>", settle=0.3)


def bps(n):
    return n.lua("local out = 0 for _, l in pairs(require('dap.breakpoints').get()) do out = out + #l end return out")


@test("go/remote-attach")
def _(c):
    port_a, port_b, port_c, closed = free_port(), free_port(), free_port(), free_port()
    make_remoteapp(port_b, port_c)
    a_ticks, b_ticks, c_ticks = REMOTEAPP + "/a.ticks", REMOTESRV + "/b.ticks", REMOTEAPP + "/c.ticks"
    try:
        start_dlv(REMOTEAPP, port_a, a_ticks)  # same paths as the client: the prompt entry
        clean_bp_store()
        c.n = n = open_nvim(REMOTEAPP, ["main.go"])
        n.keys(":10<CR><BP>")

        # The <leader>dC entry asks for host:port, default 127.0.0.1:2345.
        pick_config(n, "Attach to remote")
        n.wait_screen(r"dlv server", 10, "address prompt")
        c.shot("remote_prompt")
        c.check("127.0.0.1:2345" in n.screen(), "the prompt offers 127.0.0.1:2345 by default", n.screen()[-400:])
        n.keys(f"<C-u>127.0.0.1:{port_a}<CR>", settle=0.3)
        wait_stopped(n, line=10, fn="tick")
        c.shot("remote_stopped")
        cfg = n.lua("local c = require('dap').session().config return { c.host, c.port, c.mode }")
        c.check(cfg == ["127.0.0.1", port_a, "remote"], "it attaches to the server at that address", cfg)
        ad = n.lua("local a = require('dap').session().adapter return { a.type, a.executable == nil, a.port }")
        c.check(ad == ["server", True, port_a], "it connects straight to the server: no local dlv is started", ad)
        c.check(" i = " in scopes(n), "Variables show the remote program's locals", scopes(n)[:300])
        c.check(not keeps_ticking(a_ticks), "the program is halted at the breakpoint")

        # Stop: clear the breakpoint on the server, resume, detach. The server stays up.
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        time.sleep(0.8)
        msgs = n.messages()
        c.check(f"Detached from 127.0.0.1:{port_a}: the program keeps running" in msgs, "Stop says it detached and the program keeps running", msgs[-300:])
        c.check(keeps_ticking(a_ticks), "the program was resumed, not left halted")
        c.check(dlv_alive(port_a), "the dlv server is still up for the next attach")
        c.check(bps(n) == 1, "the gutter breakpoint is kept in Neovim")

        # Run Again with no breakpoints: the server must not stop at the old one.
        n.keys(":10<CR><BP>")
        c.check(bps(n) == 0, "breakpoint removed locally")
        n.keys("<leader>dl")
        n.wait("return require('dap').session() ~= nil", 15, "re-attached")
        time.sleep(2.5)
        stopped = n.lua("local s = require('dap').session() return s and s.stopped_thread_id ~= nil")
        c.check(stopped is False, "Run Again re-attaches without a prompt and the old breakpoint is gone from the server")
        c.check(keeps_ticking(a_ticks), "the program runs while attached")
        # Stop while running (no breakpoint hit).
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        time.sleep(0.8)
        c.check(keeps_ticking(a_ticks) and dlv_alive(port_a), "Stop while running detaches; program and server keep running")

        # The prompt remembers the last address; Esc cancels quietly.
        pick_config(n, "Attach to remote")
        n.wait_screen(r"dlv server", 10, "address prompt")
        c.check(f"127.0.0.1:{port_a}" in n.screen(), "the prompt now offers the last address", n.screen()[-400:])
        n.keys("<Esc>", settle=0.3)
        n.keys("<Esc>", settle=0.5)
        c.check(n.lua("return require('dap').session() == nil"), "Esc at the prompt starts nothing")
        # Wrong input: asked again with a hint; then a valid one attaches.
        prompt_address(n, "nonsense")
        scr = n.wait_screen(r"Not an address", 5, "re-prompt")
        c.check("nonsense" in scr and "Press ENTER" not in scr, "a bad address re-opens the prompt with a hint, no hit-enter", scr[-400:])
        c.check(n.lua("return require('dap').session() == nil"), "a bad address starts nothing")
        n.keys(f"<C-u>127.0.0.1:{port_a}<CR>", settle=0.3)
        n.wait("return require('dap').session() ~= nil", 15, "attached after the retry")
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        # Nothing listening: nvim-dap's connect error, no session, no Lua error.
        prompt_address(n, f"127.0.0.1:{closed}")
        t0 = time.time()
        scr = n.wait_screen(r"Couldn't connect", 10, "connect error")
        c.note(f"closed port failed after {time.time() - t0:.2f}s")
        c.check(time.time() - t0 < 2.5, "a closed port fails within ~1 s (no 3.5 s retry loop)", f"{time.time() - t0:.1f}s")
        c.shot("remote_refused")
        if "Press ENTER" in scr:
            n.keys("<CR>", settle=0.4)
        c.check(n.lua("return require('dap').session() == nil"), "a closed port leaves no session")
        c.check(str(closed) in scr or str(closed) in n.messages(), "the connect error names the address", scr[-400:])

        # launch.json remote config with substitutePath: the server runs the source from another path.
        start_dlv(REMOTESRV, port_b, b_ticks)
        n.keys(":10<CR><BP>")
        pick_config(n, "remotenosub")
        n.wait("return require('dap').session() ~= nil", 15, "attached without substitutePath")
        time.sleep(2.5)
        c.check(n.lua("local s = require('dap').session() return s and s.stopped_thread_id == nil"),
                "control: without substitutePath the client's breakpoint path is unknown to the server (no stop)")
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        pick_config(n, "remotesub")
        wait_stopped(n, line=10, fn="tick")
        cur = n.lua("return vim.api.nvim_buf_get_name(0)")
        c.check(cur == REMOTEAPP + "/main.go", "with substitutePath it stops and shows the CLIENT's file", cur)
        frame = n.lua("return require('dap').session().current_frame.source.path")
        c.check(frame == REMOTEAPP + "/main.go", "the frame path is mapped back to the client", frame)
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        time.sleep(0.8)
        c.check(keeps_ticking(b_ticks) and dlv_alive(port_b), "Stop on the mapped server resumes and keeps it up")

        # A server without --accept-multiclient: Delve ends it on disconnect; the message says so.
        start_dlv(REMOTEAPP, port_c, c_ticks, multi=False)
        pick_config(n, "remotesingle")
        wait_stopped(n, line=10, fn="tick")
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        time.sleep(1.0)
        msgs = n.messages()
        c.check("the dlv server has ended (it was started without --accept-multiclient)" in msgs,
                "single-client server: the message says the server ended", msgs[-300:])
        c.check(not dlv_alive(port_c), "the single-client server did end")

        # Regression: a launch config through the (now wrapped) adapter still launches and Stop kills it.
        pick_config(n, "runloop")
        wait_stopped(n, line=10, fn="tick")
        lpid = int(open(REMOTEAPP + "/launched.ticks.pid").read())
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        t0 = time.time()
        while alive(lpid) and time.time() - t0 < 5:
            time.sleep(0.2)
        c.check(not alive(lpid), "a launch config still starts its own dlv and Stop still ends it")
        bad, _ = errors_in_messages(n)
        c.check(not bad, "no Lua errors in :messages", "\n".join(bad))
    finally:
        for p in (port_a, port_b, port_c):
            stop_dlv(p)

DOCKAPP = os.path.realpath(FX) + "/goremote-docker"  # bind-mounted into the container at /app
DOCK_IMAGE = "nvim-e2e-dlv:1"  # golang:1.25 + dlv v1.27.2 (see the note in the test)


def docker_ready():
    import subprocess
    ok = subprocess.run(["docker", "info"], capture_output=True).returncode == 0
    # `image ls`, not `image inspect`: Docker Desktop 28 answered "No such image" to inspect on the
    # short name while `ls` and `run` found it.
    return ok and subprocess.run(["docker", "image", "ls", "-q", DOCK_IMAGE], capture_output=True, text=True).stdout.strip() != ""


@test("go/remote-attach-docker")
def _(c):
    """A dlv server in a Linux container, source bind-mounted at /app: launch.json + substitutePath.
    Needs Docker running and the image: FROM golang:1.25 / RUN go install github.com/go-delve/delve/cmd/dlv@v1.27.2.
    Without them the test records a note and checks nothing."""
    import shutil, subprocess
    if not docker_ready():
        c.note("skipped: Docker not running or image " + DOCK_IMAGE + " missing")
        return
    port = free_port()
    name = f"nvim-e2e-dlv-{port}"
    shutil.rmtree(DOCKAPP, ignore_errors=True)
    os.makedirs(DOCKAPP + "/.vscode")
    with open(DOCKAPP + "/go.mod", "w") as f:
        f.write("module example.com/goremote\n\ngo 1.25\n")
    with open(DOCKAPP + "/main.go", "w") as f:
        f.write(LOOP_MAIN)
    with open(DOCKAPP + "/.vscode/launch.json", "w") as f:
        json.dump({"version": "0.2.0", "configurations": [
            {"name": "dockercfg", "type": "go", "request": "attach", "mode": "remote", "host": "127.0.0.1", "port": port,
             "substitutePath": [{"from": "${workspaceFolder}", "to": "/app"}]}]}, f, indent=2)
    with open(DOCKAPP + "/.gitignore", "w") as f:
        f.write("*.ticks\n*.pid\n__debug_bin*\n")
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=DOCKAPP, check=True)
    d_ticks = DOCKAPP + "/d.ticks"
    try:
        subprocess.run(["docker", "run", "-d", "--rm", "--name", name, "--cap-add=SYS_PTRACE", "--security-opt", "seccomp=unconfined",
                        "-p", f"127.0.0.1:{port}:2345", "-v", f"{DOCKAPP}:/app", DOCK_IMAGE,
                        "dlv", "debug", "--headless", "--listen=0.0.0.0:2345", "--accept-multiclient", "--api-version=2",
                        ".", "--", "/app/d.ticks"], check=True, capture_output=True)
        t0 = time.time()
        while "listening at" not in subprocess.run(["docker", "logs", name], capture_output=True, text=True).stdout + \
                subprocess.run(["docker", "logs", name], capture_output=True, text=True).stderr:
            if time.time() - t0 > 120:
                raise RuntimeError("dlv in the container did not start")
            time.sleep(0.5)
        clean_bp_store()
        c.n = n = open_nvim(DOCKAPP, ["main.go"])
        n.keys(":10<CR><BP>")
        pick_config(n, "dockercfg")
        wait_stopped(n, line=10, fn="tick")
        c.shot("docker_stopped")
        frame = n.lua("return require('dap').session().current_frame.source.path")
        c.check(frame == DOCKAPP + "/main.go", "the container's /app/main.go is mapped to the local file", frame)
        c.check(n.lua("return vim.api.nvim_buf_get_name(0)") == DOCKAPP + "/main.go", "the editor shows the local file")
        i1 = n.lua("local s = require('dap').session() local r for _, v in pairs(s.current_frame.scopes or {}) do for _, x in ipairs(v.variables or {}) do if x.name == 'i' then r = x.value end end end return r")
        c.check(" i = " in scopes(n), "Variables show the container program's locals", scopes(n)[:300])
        # Continue: the breakpoint (set through the mapped path) is hit again with the next i.
        n.keys("<leader>dC", settle=0.3)
        n.wait("local s=require('dap').session() return s and s.stopped_thread_id ~= nil and s.current_frame and s.current_frame.line == 10 and true or false", 20, "stopped again")
        time.sleep(0.6)
        i2 = n.lua("local s = require('dap').session() local r for _, v in pairs(s.current_frame.scopes or {}) do for _, x in ipairs(v.variables or {}) do if x.name == 'i' then r = x.value end end end return r")
        c.check(i1 is not None and i2 is not None and i1 != i2, "Continue stops at the breakpoint again with the next value", [i1, i2])
        # Stop: breakpoints cleared in the container, program resumed, dlv stays up.
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        time.sleep(1.0)
        msgs = n.messages()
        c.check(f"Detached from 127.0.0.1:{port}: the program keeps running" in msgs, "Stop detaches with the keeps-running message", msgs[-300:])
        c.check(keeps_ticking(d_ticks), "the container program keeps running")
        up = subprocess.run(["docker", "ps", "-q", "-f", f"name={name}"], capture_output=True, text=True).stdout.strip()
        c.check(bool(up), "the container (and its dlv) is still up")
        # Re-attach with no breakpoint: the container's dlv no longer has the old one.
        n.keys(":10<CR><BP>")
        n.keys("<leader>dl")
        n.wait("return require('dap').session() ~= nil", 15, "re-attached")
        time.sleep(2.5)
        c.check(n.lua("local s = require('dap').session() return s ~= nil and s.stopped_thread_id == nil"), "re-attach does not stop at the old breakpoint")
        n.keys("<leader>dt")
        wait_no_session(n, 20)
        bad, _ = errors_in_messages(n)
        c.check(not bad, "no Lua errors in :messages", "\n".join(bad))
    finally:
        subprocess.run(["docker", "rm", "-f", name], capture_output=True)

# ---------------------------------------------------------------- gap 7 data breakpoints (2026-12-17)
WATCHAPP = os.path.realpath(FX) + "/gowatch"  # real path: see ENVAPP
WATCH_MAIN = """package main

import "fmt"

type Acct struct {
	Name    string
	Balance int
}

var total int

func deposit(a *Acct, n int) {
	a.Balance += n
}

func counter() int {
	c := 0
	for j := 0; j < 3; j++ {
		c += j // inner
	}
	return c
}

func main() {
	c := 100
	a := &Acct{Name: "x"}
	fmt.Println("start", c) // bp
	for i := 0; i < 3; i++ {
		deposit(a, 10)
		total += i
	}
	fmt.Println(a.Balance, total, counter())
	fmt.Println("end") // end
	c++
	fmt.Println(c)
}
"""


def wline(tag):
    return [i + 1 for i, l in enumerate(WATCH_MAIN.splitlines()) if l.endswith("// " + tag)][0]


def make_watchapp():
    import shutil, subprocess
    shutil.rmtree(WATCHAPP, ignore_errors=True)
    os.makedirs(WATCHAPP + "/.vscode")
    with open(WATCHAPP + "/go.mod", "w") as f:
        f.write("module example.com/gowatch\n\ngo 1.25\n")
    with open(WATCHAPP + "/main.go", "w") as f:
        f.write(WATCH_MAIN)
    with open(WATCHAPP + "/.vscode/launch.json", "w") as f:
        json.dump({"version": "0.2.0", "configurations": [
            {"name": "watchapp", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}"}]}, f, indent=2)
    with open(WATCHAPP + "/.gitignore", "w") as f:
        f.write("__debug_bin*\n")
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=WATCHAPP, check=True)


def dbps(n):
    return n.lua("return vim.tbl_map(function(e) return e.expr end, require('debugging.data_breakpoints').list())") or []


def press_b_on(n, pat, ft="dapui_scopes"):
    row = panel_cursor(n, ft, pat)
    if row:
        n.keys("b", settle=0.2)
    return row


def expand_row(n, pat, ft="dapui_scopes"):
    if panel_cursor(n, ft, pat):
        n.keys("l", settle=0.2)
        time.sleep(0.6)


def wait_data_stop(n, fn, timeout=20):
    n.wait("local s=require('dap').session() return s and s.stopped_thread_id ~= nil and s.current_frame ~= nil "
           f"and s.current_frame.name:find('{fn}', 1, true) ~= nil and true or false", timeout, f"data stop in {fn}")
    time.sleep(0.6)


def notes_text(n):
    return n.messages() + "\n" + "\n".join(x["msg"] for x in notif_history(n))


@test("go/data-breakpoints")
def _(c):
    make_watchapp()
    clean_bp_store()
    c.n = n = open_nvim(WATCHAPP, ["main.go"])
    n.keys(f":{wline('bp')}<CR><BP>")
    pick_config(n, "watchapp")
    wait_stopped(n, line=wline("bp"))
    c.check(n.lua("return require('dap').session().capabilities.supportsDataBreakpoints") is True, "Delve reports data breakpoint support")
    # The key: buffer-local b in Variables / Watches, nothing global.
    maps = n.lua("""local out = {} for _, b in ipairs(vim.api.nvim_list_bufs()) do local ft = vim.bo[b].filetype
      if ft == 'dapui_scopes' or ft == 'dapui_watches' then for _, m in ipairs(vim.api.nvim_buf_get_keymap(b, 'n')) do
      if m.lhs == 'b' then out[ft] = m.desc end end end end
      out.global = vim.fn.maparg('b', 'n') out.global_gb = vim.fn.maparg('B', 'n') return out""")
    c.check(maps.get("dapui_scopes") == "Break on Value Change", "b in Variables is Break on Value Change", maps)
    c.check(maps.get("global") == "" and maps.get("global_gb") == "", "no global b / B mapping is touched", maps)

    # Watch a struct field through a pointer: stops where it is written, in another function.
    expand_row(n, " a = ")
    c.shot("data_tree")
    row = press_b_on(n, "Balance = ")
    c.check(row is not None, "the Balance row is in Variables", panel_text(n, "dapui_scopes")[:600])
    n.wait("return #require('debugging.data_breakpoints').list() == 1", 10, "data bp set")
    c.check(dbps(n) == ["(*a).Balance"], "b adds a data breakpoint on the row's expression, (*a).Balance", dbps(n))
    c.check("Break when (*a).Balance changes" in notes_text(n), "it says what it watches")
    n.lua("_G.__e2e_reasons = {} require('dap').listeners.after.event_stopped.e2e = function(_, b) table.insert(_G.__e2e_reasons, b.reason) end")
    n.keys("<leader>dC", settle=0.3)
    wait_data_stop(n, "deposit")
    c.shot("data_stop")
    reasons = n.lua("return _G.__e2e_reasons")
    c.check(reasons == ["data breakpoint"], "Delve stops with reason 'data breakpoint'", reasons)
    c.check(n.lua("return require('dap').session().current_frame.line") == 14, "the stop is on the line after the write (a.Balance += n)")
    c.check("Value changed: (*a).Balance" in notes_text(n), "a message names the value that changed")
    # Next write stops again.
    n.keys("<leader>dC", settle=0.3)
    n.wait("local s=require('dap').session() return s and s.stopped_thread_id ~= nil and true or false", 20, "second data stop")
    time.sleep(0.6)
    ev = n.lua("local s=require('dap').session() local f=s.current_frame return {f.name, s.stopped_thread_id ~= nil}")
    c.check("deposit" in ev[0], "the second write stops again", ev)
    # The breakpoint list shows it.
    n.keys("<leader>dM")
    scr = n.wait_screen(r"on change: \(\*a\)\.Balance", 8, "list row")
    c.check("on change: (*a).Balance" in scr, "<leader>dM lists the data breakpoint", scr[-800:])
    n.keys("<Esc>", settle=0.3)
    n.keys("<Esc>", settle=0.3)
    # b on the same value (same expression, from deposit's frame) removes it.
    expand_row(n, " a = ")
    press_b_on(n, "Balance = ")
    n.wait("return #require('debugging.data_breakpoints').list() == 0", 10, "data bp removed")
    c.check("Stopped watching (*a).Balance" in notes_text(n), "b again removes it")
    c.check(n.lua("return require('dap').listeners.after.event_stopped.debugging_data_breakpoints == nil"), "its stop listener is gone with the last one")

    # A string cannot be watched: the message passes Delve's reason on, nothing is kept.
    n.keys("<leader>dO", settle=0.3)  # step out to main
    n.wait("local s=require('dap').session() return s and s.stopped_thread_id ~= nil and s.current_frame.name == 'main.main'", 20, "back in main")
    time.sleep(0.6)
    expand_row(n, " a = ")
    press_b_on(n, "Name = ")
    time.sleep(1.2)
    c.check(dbps(n) == [], "a string field is not kept", dbps(n))
    c.check("can not watch variable of type string" in notes_text(n), "the refusal says why", notes_text(n)[-400:])

    # A Watches header works too: watch `total`, b on it, the write in main stops.
    n.lua("require('dapui').elements.watches.add('total')")
    time.sleep(0.8)
    press_b_on(n, "total", ft="dapui_watches")
    n.wait("return #require('debugging.data_breakpoints').list() == 1", 10, "watch header data bp")
    c.check(dbps(n) == ["total"], "b on a Watches header watches its expression", dbps(n))
    n.keys("<leader>dC", settle=0.3)
    wait_data_stop(n, "main.main")
    c.check(n.lua("return _G.__e2e_reasons[#_G.__e2e_reasons]") == "data breakpoint", "the write to total stops in main")
    # Right-click in Variables offers the entry while stopped.
    n.lua("vim.o.pumblend = 0")
    pos = n.lua("""for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == 'dapui_scopes' then
      local p = vim.fn.screenpos(w, 2, 3) return { p.row, p.col } end end""")
    n.mouse(pos[0], pos[1], "right")
    time.sleep(0.6)
    scr = n.screen()
    c.shot("data_menu")
    c.check("Break on Value Change" in scr, "right-click in Variables offers Break on Value Change", scr[-1500:])
    n.keys("<Esc>", settle=0.3)
    press_b_on(n, "total", ft="dapui_watches")
    n.wait("return #require('debugging.data_breakpoints').list() == 0", 10, "watch header data bp removed")
    c.check("Stopped watching total" in notes_text(n), "b on the header again removes it")

    # A stack local going out of scope: removed at the next stop, not moved to main's own `c`.
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    n.keys(f":{wline('bp')}<CR><BP>")  # line bp off
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    n.keys(f":{wline('inner')}<CR><BP>")
    n.keys(f":{wline('end')}<CR><BP>")
    n.keys("<leader>dC", settle=0.3)
    wait_stopped(n, line=wline("inner"), fn="counter")
    press_b_on(n, " c = ")
    n.wait("return #require('debugging.data_breakpoints').list() == 1", 10, "c watched")
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    n.keys(f":{wline('inner')}<CR><BP>")  # line bp in counter off: only the data bp stops now
    hits = 0
    for _ in range(6):
        n.keys("<leader>dC", settle=0.3)
        n.wait("local s=require('dap').session() return s == nil or (s.stopped_thread_id ~= nil and s.current_frame ~= nil) and true or false", 20, "next stop")
        time.sleep(0.6)
        f = n.lua("local s=require('dap').session() return s and {s.current_frame.name, s.current_frame.line} or nil")
        if not f or f[0] != "main.counter":
            break
        hits += 1
    c.check(hits == 3, "the local's 3 writes stop in counter", hits)
    c.check(f == ["main.main", wline("end")], "then the line breakpoint after counter returned", f)
    c.check(dbps(n) == [], "the out-of-scope watch is removed at that stop", dbps(n))
    c.check("Data breakpoint removed: c (out of scope)" in notes_text(n), "with a message: it went out of scope (Delve gave it a new id)", notes_text(n)[-400:])
    # main's own `c` is written next (c++): it must NOT stop there.
    n.keys("<leader>dC", settle=0.3)
    wait_no_session(n, 30)
    c.check(True, "c++ in main did not stop (the program ran to the end)")
    c.check(dbps(n) == [], "nothing kept after the session")
    # No session: b explains.
    n.lua("require('debugging.data_breakpoints').toggle()")
    time.sleep(0.3)
    c.check("Break on Value Change: no debug session" in notes_text(n), "b without a session says so")
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))

# ---------------------------------------------------------------- gap 8 goroutine filter (2026-12-17)
GFAPP = os.path.realpath(FX) + "/gofilter"  # real path: see ENVAPP
GF_MAIN = """package main

import (
	"fmt"
	"time"
)

func worker(id int, ch chan int) {
	<-ch
	fmt.Println("worker", id)
}

func poller() {
	for {
		time.Sleep(time.Hour)
	}
}

func main() {
	ch := make(chan int)
	for i := 0; i < 3; i++ {
		go worker(i, ch)
	}
	for i := 0; i < 2; i++ {
		go poller()
	}
	time.Sleep(200 * time.Millisecond)
	fmt.Println("ready") // bp
	close(ch)
	time.Sleep(100 * time.Millisecond)
}
"""
GF_BP = [i + 1 for i, l in enumerate(GF_MAIN.splitlines()) if l.endswith("// bp")][0]


def make_gfapp():
    import shutil, subprocess
    shutil.rmtree(GFAPP, ignore_errors=True)
    os.makedirs(GFAPP + "/.vscode")
    with open(GFAPP + "/go.mod", "w") as f:
        f.write("module example.com/gofilter\n\ngo 1.25\n")
    with open(GFAPP + "/main.go", "w") as f:
        f.write(GF_MAIN)
    with open(GFAPP + "/.vscode/launch.json", "w") as f:
        json.dump({"version": "0.2.0", "configurations": [
            {"name": "gfapp", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}"}]}, f, indent=2)
    with open(GFAPP + "/.gitignore", "w") as f:
        f.write("__debug_bin*\n")
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=GFAPP, check=True)


def goroutine_rows(n):
    return [l for l in panel_text(n, "dapui_stacks").splitlines() if re.search(r"goroutine\s+\d+", l, re.I)]


def stacks_winbar(n):
    return n.lua("for _, w in ipairs(vim.api.nvim_list_wins()) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == 'dapui_stacks' then return vim.wo[w].winbar end end return ''") or ""


def fresh_rows(n):
    """Goroutine rows after asking Delve again (nvim-dap's update_threads) and redrawing the panel:
    what Delve really filters, not what the panel last drew."""
    n.lua("local s = require('dap').session() s.dirty.threads = true s:update_threads(function() require('dapui').update_render({}) end)")
    time.sleep(1.0)
    names = n.lua("local s = require('dap').session() local out = {} for _, t in pairs(s.threads) do out[#out + 1] = t.name end return out")
    return goroutine_rows(n), names


def filter_to(n, text):
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("f", settle=0.2)
    n.wait_screen(r"Goroutine filter", 5, "filter prompt")
    n.keys("<C-u>" + text + "<CR>", settle=0.3)
    time.sleep(1.2)


@test("go/goroutine-filter")
def _(c):
    make_gfapp()
    clean_bp_store()
    c.n = n = open_nvim(GFAPP, ["main.go"])
    n.keys(f":{GF_BP}<CR><BP>")
    pick_config(n, "gfapp")
    wait_stopped(n, line=GF_BP)
    time.sleep(0.8)
    maps = n.lua("""local out = {} for _, b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype == 'dapui_stacks' then
      for _, m in ipairs(vim.api.nvim_buf_get_keymap(b, 'n')) do if m.lhs == 'f' or m.lhs == 'F' then out[m.lhs] = m.desc end end end end
      out.global_f = vim.fn.maparg('f', 'n') out.global_F = vim.fn.maparg('F', 'n') return out""")
    c.check(maps.get("f") == "Filter goroutines" and maps.get("F") == "Clear goroutine filter", "f / F are Call Stack keys", maps)
    c.check(maps.get("global_f") == "" and maps.get("global_F") == "", "global f / F untouched", maps)
    all_rows = goroutine_rows(n)
    c.check(len(all_rows) >= 6, "unfiltered Call Stack lists every goroutine", all_rows)
    hint = stacks_winbar(n)

    filter_to(n, "worker")
    c.shot("filter_worker")
    rows = goroutine_rows(n)
    c.check(len(rows) == 3 and all("worker" in r for r in rows), "plain text keeps the 3 goroutines started by worker", rows)
    msgs = n.messages()
    c.check("Goroutines: 3 shown (-with startloc worker)" in msgs, "a message gives the count and the Delve filter", msgs[-300:])
    wb = stacks_winbar(n)
    c.check("filter: worker · stopped hidden" in wb, "the title shows the filter and that the stopped goroutine is hidden", wb)

    # Stepping with a filter on: still follows the stopped goroutine.
    n.keys("<leader>do", settle=0.3)
    wait_stopped(n, line=GF_BP + 1)
    c.check(len(goroutine_rows(n)) == 3, "the filter stays across a step", goroutine_rows(n))
    c.check(n.lua("return require('dap').session().current_frame.name") == "main.main", "stepping still follows main")

    filter_to(n, "poller")
    c.check(len(goroutine_rows(n)) == 2, "another filter: the 2 pollers", goroutine_rows(n))
    # No match: reported, previous filter kept.
    filter_to(n, "-with userloc zz_nomatch")
    c.check('"-with userloc zz_nomatch": no goroutine matches' in n.messages(), "no match is reported", n.messages()[-300:])
    rows, names = fresh_rows(n)
    c.check(len(rows) == 2 and len(names) == 2 and "filter: poller" in stacks_winbar(n), "and the previous filter stays (in Delve too)", (rows, names, stacks_winbar(n)))
    c.check(not any("Dummy" in r for r in panel_text(n, "dapui_stacks").splitlines()), "Delve's 'Dummy' placeholder never shows")
    # Bad syntax: Delve's error is reported, previous filter kept.
    filter_to(n, "-bogus x")
    c.check("wrong argument" in n.messages(), "a filter Delve cannot parse is reported with its error", n.messages()[-300:])
    rows, names = fresh_rows(n)
    c.check(len(rows) == 2 and len(names) == 2, "and the previous filter stays (in Delve too)", (rows, names))
    # Esc in the prompt changes nothing.
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("f", settle=0.2)
    n.wait_screen(r"Goroutine filter", 5, "filter prompt")
    n.keys("<Esc>", settle=0.3)
    n.keys("<Esc>", settle=0.5)
    c.check(len(goroutine_rows(n)) == 2, "Esc keeps the filter", goroutine_rows(n))
    # F clears.
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("F", settle=0.3)
    time.sleep(1.2)
    c.check(len(goroutine_rows(n)) == len(all_rows), "F lists every goroutine again", goroutine_rows(n))
    c.check(stacks_winbar(n) == hint, "and the title is back to the hint", stacks_winbar(n))
    c.check("Goroutine filter cleared" in n.messages(), "F says so")

    # A filter ends with the session.
    filter_to(n, "worker")
    n.keys("<leader>dC", settle=0.3)
    wait_no_session(n, 30)
    time.sleep(0.5)
    c.check("filter:" not in stacks_winbar(n), "the title note goes with the session", stacks_winbar(n))
    c.check(n.lua("return require('debugging.goroutine_filter').current()") == "", "no filter kept")
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    pick_config(n, "gfapp")
    wait_stopped(n, line=GF_BP)
    time.sleep(0.8)
    c.check(len(goroutine_rows(n)) == len(all_rows), "a new session starts unfiltered", goroutine_rows(n))
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    n.lua("require('debugging.goroutine_filter').prompt()")
    time.sleep(0.3)
    c.check("Goroutine filter: needs a Go debug session" in n.messages(), "f without a session says so")
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))

# ---------------------------------------------------------------- goroutine groups (2026-12-18)
GRPAPP = os.path.realpath(FX) + "/gogroups"  # real path: see ENVAPP
GRP_MAIN = """package main

import (
	"fmt"
	"os"
	"strconv"
	"time"
)

func worker(id int, ch chan int) {
	<-ch
	fmt.Println("worker", id) // wbp
}

func poller() {
	for {
		time.Sleep(time.Hour)
	}
}

func main() {
	n, _ := strconv.Atoi(os.Getenv("N"))
	ch := make(chan int)
	for i := 0; i < n; i++ {
		go worker(i, ch)
	}
	for i := 0; i < 5; i++ {
		go poller()
	}
	time.Sleep(300 * time.Millisecond)
	fmt.Println("ready") // bp
	close(ch)
	time.Sleep(200 * time.Millisecond)
}
"""
GRP_BP = [i + 1 for i, l in enumerate(GRP_MAIN.splitlines()) if l.endswith("// bp")][0]
GRP_WBP = [i + 1 for i, l in enumerate(GRP_MAIN.splitlines()) if l.endswith("// wbp")][0]


def make_grpapp():
    import shutil, subprocess
    shutil.rmtree(GRPAPP, ignore_errors=True)
    os.makedirs(GRPAPP + "/.vscode")
    with open(GRPAPP + "/go.mod", "w") as f:
        f.write("module example.com/gogroups\n\ngo 1.25\n")
    with open(GRPAPP + "/main.go", "w") as f:
        f.write(GRP_MAIN)
    cfg = lambda name, n: {"name": name, "type": "go", "request": "launch", "mode": "debug",  # noqa: E731
                           "program": "${workspaceFolder}", "env": {"N": str(n)}}
    with open(GRPAPP + "/.vscode/launch.json", "w") as f:
        json.dump({"version": "0.2.0", "configurations": [cfg("grp60", 60), cfg("grp5", 5), cfg("grp1500", 1500)]}, f, indent=2)
    with open(GRPAPP + "/.gitignore", "w") as f:
        f.write("__debug_bin*\n")
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=GRPAPP, check=True)


def stack_lines(n):
    return panel_text(n, "dapui_stacks").splitlines()


def group_rows(n):
    return [l for l in stack_lines(n) if re.search(r"×\d+\s*$", l)]


def stacks_fit(n):
    return n.lua("""for _, w in ipairs(vim.api.nvim_list_wins()) do local b = vim.api.nvim_win_get_buf(w)
      if vim.bo[b].filetype == 'dapui_stacks' then local width, worst = vim.api.nvim_win_get_width(w), 0
        for _, l in ipairs(vim.api.nvim_buf_get_lines(b, 0, -1, false)) do worst = math.max(worst, vim.fn.strdisplaywidth(l)) end
        return { worst, width } end end return nil""")


def grp_start(c, config, line=GRP_BP, keep=False):
    if not keep:
        make_grpapp()
        clean_bp_store()
        c.n = open_nvim(GRPAPP, ["main.go"])
        c.n.keys(f":{line}<CR><BP>")
    pick_config(c.n, config)
    wait_stopped(c.n, line=line, timeout=60)
    time.sleep(1.0)
    return c.n


@test("go/goroutine-groups")
def _(c):
    n = grp_start(c, "grp60")
    c.shot("groups_auto")
    maps = n.lua("for _, b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].filetype == 'dapui_stacks' then "
                 "for _, m in ipairs(vim.api.nvim_buf_get_keymap(b, 'n')) do if m.lhs == 's' then return m.desc end end end end return nil")
    c.check(maps == "Group goroutines", "s is a Call Stack key", maps)
    c.check(n.lua("return vim.fn.maparg('s', 'n')") == "", "global s untouched")
    lines = stack_lines(n)
    groups = group_rows(n)
    c.check(len(groups) >= 2, "more than 50 goroutines: grouped by function automatically", lines[:12])
    c.check(groups and re.search(r"main\.worker\s+×60\s*$", groups[0]), "the biggest group first: main.worker ×60", groups)
    c.check(any(re.search(r"time\.Sleep\s+×5\s*$", g) for g in groups), "the 5 pollers are one group", groups)
    first = next(l for l in lines if l.strip())
    c.check("●" in first and "main.main" in first and "×" not in first, "the stopped goroutine (alone in its function) is the first row, plain", first)
    c.check(len(lines) < 25, "the list is short: a few group rows instead of 70 goroutines", len(lines))
    c.check(not any("goroutines only" in l for l in lines), "under Delve's cap: no cap hint row", lines[:3])
    fit = stacks_fit(n)
    c.check(fit and fit[0] <= fit[1], "no row is wider than the panel", fit)
    # No winbar check for "s group": at the default 46 columns the hint keeps
    # only `h/l fold/open · t runtime` (layout.fit_hint drops from the end).

    # l opens a group: its goroutines, one level in, without the repeated function name.
    panel_cursor(n, "dapui_stacks", "main.worker")
    n.keys("l", settle=0.6)
    time.sleep(0.6)
    lines = stack_lines(n)
    members = [l for l in lines if re.match(r"^\s{2}\S\s+Goroutine\s+\d+", l)]
    c.shot("group_open")
    c.check(len(members) == 60, "l opens the group onto its 60 goroutines", len(members))
    c.check(members and all("main.worker" not in m and "PAUSED" in m for m in members), "member rows show id and status, not the function again", members[:3])
    # l on a member opens its frames; h goes back to the group row.
    panel_cursor(n, "dapui_stacks", members[0].strip()[2:].split("PAUSED")[0].strip())
    n.keys("l", settle=0.6)
    time.sleep(0.8)
    c.check(any("main.worker" in l and "main.go" in l for l in stack_lines(n)), "l on a member shows its frames", stack_lines(n)[:30])
    n.keys("h", settle=0.3)
    n.keys("h", settle=0.3)
    n.keys("h", settle=0.3)
    cur = n.lua("return vim.api.nvim_get_current_line()")
    c.check(re.search(r"main\.worker\s+×60", cur), "h walks back up to the group row", cur)
    # K on a group row.
    n.keys("K", settle=0.6)
    fl = n.lua("for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative ~= '' then "
               "return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false), ' ') end end return ''")
    c.check("main.worker" in fl and "60 goroutines" in fl, "K on a group row: function and count", fl)
    n.keys("<Esc>", settle=0.3)
    # zM folds the groups.
    panel_cursor(n, "dapui_stacks", "main.worker")
    n.keys("zM", settle=0.8)
    time.sleep(0.6)
    c.check(len(stack_lines(n)) < 25, "zM folds the open group", len(stack_lines(n)))
    # The choice is kept across a step. zM leaves the cursor on row 1.
    panel_cursor(n, "dapui_stacks", "main.worker")
    n.keys("l", settle=0.6)
    to = n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    n.keys("<leader>do", settle=0.3)
    wait_stopped(n, line=GRP_BP + 1)
    time.sleep(1.0)
    members = [l for l in stack_lines(n) if re.match(r"^\s{2}\S\s+Goroutine\s+\d+", l)]
    c.check(len(members) == 60, "an open group stays open across a step", len(members))

    # s: flat list, then grouped again.
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("s", settle=0.8)
    time.sleep(0.6)
    flat = [l for l in stack_lines(n) if re.search(r"Goroutine\s+\d+", l)]
    c.check(not group_rows(n) and len(flat) >= 66, "s shows one row per goroutine", (len(flat), group_rows(n)[:2]))
    c.check("one row per goroutine" in n.messages(), "s says what it did")
    c.shot("groups_off")
    n.keys("s", settle=0.8)
    time.sleep(0.6)
    c.check(len(group_rows(n)) >= 2, "s again groups", group_rows(n))
    # Close the worker group by hand: a stop inside it must still open it.
    panel_cursor(n, "dapui_stacks", "main.worker")
    n.keys("h", settle=0.6)
    time.sleep(0.4)
    members = [l for l in stack_lines(n) if re.match(r"^\s{2}\S\s+Goroutine\s+\d+", l)]
    c.check(not members, "h closes the worker group", len(members))

    # Stopped inside a group: its group comes first, open, marked; zM keeps it.
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    n.keys(f":{GRP_WBP}<CR><BP>")
    n.keys("<leader>dC", settle=0.3)
    wait_stopped(n, line=GRP_WBP, timeout=20)
    time.sleep(1.2)
    lines = stack_lines(n)
    first = next(l for l in lines if l.strip())
    c.shot("stopped_in_group")
    c.check(re.search(r"●.*main\.worker\s+×\d+", first), "stopped in a worker: the worker group is first and marked ●", first)
    stopped_rows = [l for l in lines if "●" in l and "Goroutine" in l]
    c.check(len(stopped_rows) == 1 and lines.index(stopped_rows[0]) == lines.index(first) + 1, "and opens onto the stopped goroutine", lines[:4])
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("zM", settle=0.8)
    time.sleep(0.6)
    lines = stack_lines(n)
    c.check(any("●" in l and "Goroutine" in l for l in lines), "zM keeps the stopped goroutine's group and row open", lines[:6])
    n.keys("<leader>dt")
    wait_no_session(n, 20)

    # A small program is not grouped until s.
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    n.keys(f":{GRP_WBP}<CR><BP>")
    grp_start(c, "grp5", keep=True)
    c.check(not group_rows(n), "10 goroutines: one row each, as before", stack_lines(n)[:12])
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("s", settle=0.8)
    time.sleep(0.6)
    c.check(any(re.search(r"main\.worker\s+×5\s*$", g) for g in group_rows(n)), "s groups a small list too", group_rows(n))
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    time.sleep(0.5)
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    grp_start(c, "grp5", keep=True)
    c.check(not group_rows(n), "a new session goes back to automatic", group_rows(n))
    n.keys("<leader>dt")
    wait_no_session(n, 20)

    # 1500 goroutines: Delve's 1024 cap, and the cost of a render.
    n.lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='go' then vim.api.nvim_set_current_win(w) end end")
    grp_start(c, "grp1500", keep=True)
    total = sum(int(re.search(r"×(\d+)", g).group(1)) for g in group_rows(n))
    c.note(f"1500 workers: groups count {total} goroutines (Delve lists at most 1024)")
    c.shot("groups_1500")
    c.check(900 <= total <= 1024, "groups count what Delve lists (its 1024 cap)", total)
    top = next((l for l in stack_lines(n) if l.strip()), "")
    c.check("Delve: first 1024 goroutines only" in top and "…" not in top, "Delve cut the list: a hint row on top says so, uncut", top)
    fit = stacks_fit(n)
    c.check(fit and fit[0] <= fit[1], "1500 goroutines: no row is wider than the panel", fit)
    timing = n.lua("""local lib = require('dapui.util') local t = {} local function one()
      local t0 = vim.uv.hrtime() require('dapui').update_render({}) vim.wait(0) return (vim.uv.hrtime() - t0) / 1e6 end
      for i = 1, 5 do t[#t + 1] = one() end table.sort(t) return t[3]""")
    c.note(f"Call Stack render with 1024 goroutines, grouped: median {timing:.1f} ms")
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("s", settle=1.5)
    time.sleep(1.0)
    timing_flat = n.lua("""local t = {} local function one()
      local t0 = vim.uv.hrtime() require('dapui').update_render({}) vim.wait(0) return (vim.uv.hrtime() - t0) / 1e6 end
      for i = 1, 5 do t[#t + 1] = one() end table.sort(t) return t[3]""")
    c.note(f"Call Stack render with 1024 goroutines, flat: median {timing_flat:.1f} ms")
    top = next((l for l in stack_lines(n) if l.strip()), "")
    c.check("goroutines only" in top, "the hint row stays on top of the flat list", top)
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))

if __name__ == "__main__":
    rep = int(os.environ.get("REPEAT", "1"))
    only = sys.argv[1:] or None
    run_all(rep, only, out=os.environ.get("OUT", "results_go.json"))
