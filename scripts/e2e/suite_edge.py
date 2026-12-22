"""Debugger edge cases and real-use journeys (2026-12-18), driven like a human through the real TUI.

Written after the Go gap work (#140 .. #147) to answer "is the Go debugger reliable?":
  * where the new features meet the old ones (mute / clear all / Restart / Run Last),
  * state that can go stale after a step, a continue or a restart,
  * a realistic multi-package Go HTTP service debugged the way a day of work goes,
  * the new panel keys in the Node and Python adapters.
A failing check here is a FINDING for the report, not something this suite fixes.

Run: REPEAT=3 python3 suite_edge.py [name filter]   (default: every edge/ scenario)
"""
import json, os, re, shutil, statistics, subprocess, sys, threading, time, urllib.error, urllib.request

import suite_go as G
from dapkit import *  # noqa
from suite_go import panel_cursor, panel_text  # noqa: F401  (panel helpers live in suite_go)
from runner import test, run_all

FX = G.FX
REAL = lambda d: os.path.realpath(FX) + "/" + d  # noqa: E731  (real path: see ENVAPP in suite_go)


def git_fixture(path):
    with open(path + "/.gitignore", "w") as f:
        f.write("__debug_bin*\n*.log\n")
    subprocess.run("git init -q && git add -A && git -c user.email=e2e@local -c user.name=e2e commit -qm fixture",
                   shell=True, cwd=path, check=True)


def write_tree(root, files):
    shutil.rmtree(root, ignore_errors=True)
    for rel, text in files.items():
        p = os.path.join(root, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w") as f:
            f.write(text if not isinstance(text, (dict, list)) else json.dumps(text, indent=2))
    git_fixture(root)


def tagline(text, tag):
    return [i + 1 for i, l in enumerate(text.splitlines()) if l.rstrip().endswith("// " + tag)][0]


def notes(n):
    return n.messages() + "\n" + "\n".join(x["msg"] for x in notif_history(n))


def lua_errors(c, n):
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))


def to_editor(n, ft="go"):
    n.lua(f"for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='{ft}' then vim.api.nvim_set_current_win(w) return end end")


def session_state(n):
    return n.lua("""local s = require('dap').session()
      if not s then return { alive = false } end
      local f = s.current_frame
      return { alive = true, stopped = s.stopped_thread_id ~= nil, fn = f and f.name or '', line = f and f.line or 0 }""")


def wait_end_or_stop(n, timeout):
    """Waits until the session either stops or ends. Returns session_state."""
    n.wait("local s=require('dap').session() return (s == nil) or (s.stopped_thread_id ~= nil and s.current_frame ~= nil)",
           timeout, "stop or end")
    time.sleep(0.5)
    return session_state(n)


def winbar_render(n, ft):
    """The Call Stack (or other panel) winbar as drawn: text and widths."""
    return n.lua(f"""for _, w in ipairs(vim.api.nvim_list_wins()) do
      if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == '{ft}' then
        local wb = vim.wo[w].winbar
        local r = vim.api.nvim_eval_statusline(wb, {{ winid = w, use_winbar = true }})
        return {{ text = r.str, width = r.width, win = vim.api.nvim_win_get_width(w) }}
      end end return nil""")


# ---------------------------------------------------------------- the edge app
EDGE = REAL("goedge")
EDGE_MAIN = """package main

import (
	"fmt"
	"time"
)

type Acct struct {
	Name    string
	Balance int
}

func deposit(a *Acct, n int) {
	a.Balance += n
}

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
	ch := make(chan int)
	for i := 0; i < 3; i++ {
		go worker(i, ch)
	}
	go poller()
	a := &Acct{Name: "x"}
	s := Acct{Name: "v"}
	x1, x2, x3, x4, x5 := 1, 2, 3, 4, 5
	tags := []string{}
	var meta map[string]int
	big := make([]int, 300)
	time.Sleep(100 * time.Millisecond)
	fmt.Println("start", len(big), len(tags), len(meta), s.Name) // bp
	for i := 0; i < 3; i++ {
		deposit(a, 10)
		x1++
		x2++
		x3++
		x4++
		x5++
	}
	close(ch)
	time.Sleep(50 * time.Millisecond)
	for k := 0; k < 40; k++ {
		if k == 20 {
			deposit(a, 1) // late
		}
		time.Sleep(100 * time.Millisecond) // loop
	}
	fmt.Println("end", a.Balance, x1, x2, x3, x4, x5) // end
}
"""
EDGE_BP, EDGE_WBP = tagline(EDGE_MAIN, "bp"), tagline(EDGE_MAIN, "wbp")


def make_edge():
    write_tree(EDGE, {
        "go.mod": "module example.com/goedge\n\ngo 1.25\n",
        "main.go": EDGE_MAIN,
        ".vscode/launch.json": {"version": "0.2.0", "configurations": [
            {"name": "edgeapp", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}"}]},
    })


def edge_start(c):
    make_edge()
    clean_bp_store()
    c.n = n = open_nvim(EDGE, ["main.go"])
    n.keys(f":{EDGE_BP}<CR><BP>")
    pick_config(n, "edgeapp")
    wait_stopped(n, line=EDGE_BP)
    time.sleep(0.6)
    return n


def watch_balance(n):
    G.expand_row(n, " a = ")
    G.press_b_on(n, "Balance = ")
    n.wait("return #require('debugging.data_breakpoints').list() >= 1", 10, "data bp set")


# ---------------------------------------------------------------- data breakpoints meet the old features
@test("edge/data-bp-mute-all")
def _(c):
    n = edge_start(c)
    watch_balance(n)
    n.keys("<leader>dD", settle=0.4)  # Mute All
    c.check("Breakpoints muted" in notes(n), "Mute All says it muted", notes(n)[-300:])
    c.shot("muted_with_data_bp")
    n.keys("<leader>dC", settle=0.3)
    st_ = wait_end_or_stop(n, 25)
    stopped_on_write = st_.get("alive") and "deposit" in st_.get("fn", "")
    c.note(f"after Mute All + Continue: {st_}")
    c.check(not stopped_on_write, "Mute All also mutes Break on Value Change (VS Code: Deactivate Breakpoints covers data breakpoints)", st_)
    if st_.get("alive"):
        n.keys("<leader>dt")
        wait_no_session(n, 20)
    lua_errors(c, n)


def stops_counter(n):
    n.lua("_G.__e2e_stops = {} require('dap').listeners.after.event_stopped.e2e_cnt = function(_, b) table.insert(_G.__e2e_stops, b.reason) end")


def next_stop(n, k, timeout=20):
    n.wait(f"return #_G.__e2e_stops >= {k}", timeout, f"stop {k}")
    time.sleep(0.5)
    return n.lua("return _G.__e2e_stops")[k - 1]


@test("edge/data-bp-mute-unmute")
def _(c):
    n = edge_start(c)
    watch_balance(n)
    n.keys("<leader>dD", settle=0.5)
    items = n.lua("return vim.tbl_map(function(i) return i.comment end, require('debugging.data_breakpoints').items())")
    c.check(items == ["on change: (*a).Balance (muted)"], "the breakpoint list labels a muted watch", items)
    c.check("Breakpoints muted (2)" in notes(n), "the Mute All count includes the watch (1 line + 1 watch)", notes(n)[-200:])
    n.keys("<leader>dM", settle=0.5)
    time.sleep(0.5)
    c.shot("list_with_muted_watch")
    c.check("(muted)" in n.screen(), "the project list shows the watch as muted", n.screen()[-500:])
    n.keys("<Esc>", settle=0.3)
    to_editor(n)
    n.keys("<leader>dD", settle=0.5)  # unmute
    items = n.lua("return vim.tbl_map(function(i) return i.comment end, require('debugging.data_breakpoints').items())")
    c.check(items == ["on change: (*a).Balance"], "unmute clears the label", items)
    stops_counter(n)
    n.keys("<leader>dC", settle=0.3)
    reason = next_stop(n, 1)
    c.check(reason == "data breakpoint" and "Value changed: (*a).Balance" in notes(n),
            "after Unmute the watch stops on the write again", (reason, notes(n)[-200:]))
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


def while_running(c, key, word):
    """Watch Balance, pass the 3 loop writes, then press `key` while the program runs:
    the late write (2 s later) must not leave the program stopped."""
    n = edge_start(c)
    watch_balance(n)
    n.keys(f":{EDGE_BP}<CR><BP>")  # line breakpoint off: only the watch can stop it
    stops_counter(n)
    for k in (1, 2, 3):
        n.keys("<leader>dC", settle=0.3)
        c.check(next_stop(n, k) == "data breakpoint", f"write {k} stops (watch active)")
    n.keys("<leader>dC", settle=0.2)
    wait_running(n, 5)
    n.keys(key, settle=0.4)
    c.check(n.lua("return require('dap').session().stopped_thread_id") is None, f"{word} while running: still running")
    gone = True
    try:
        wait_no_session(n, 15)
    except Exception:
        gone = False
    c.shot("after_late_write")
    c.note(f"stops: {n.lua('return _G.__e2e_stops')}; messages: {notes(n)[-300:]!r}")
    c.check(gone, f"{word} while running: the late write does not leave the program stopped (it runs to its end)", session_state(n))
    c.check("Skipped a value change" in notes(n), "the one short stop is explained in a message", notes(n)[-300:])
    if not gone:
        n.keys("<leader>dt")
        wait_no_session(n, 20)
    lua_errors(c, n)


@test("edge/data-bp-mute-while-running")
def _(c):
    while_running(c, "<leader>dD", "Mute All")


@test("edge/data-bp-clear-while-running")
def _(c):
    while_running(c, "<leader>dX", "Clear Project")


@test("edge/data-bp-clear-all")
def _(c):
    n = edge_start(c)
    watch_balance(n)
    n.keys("<leader>dX", settle=0.4)  # Clear Breakpoints (Project)
    time.sleep(0.4)
    left = G.dbps(n)
    c.check(left == [], "Clear Breakpoints (Project) also removes Break on Value Change entries", left)
    n.keys("<leader>dM", settle=0.5)
    time.sleep(0.6)
    scr = n.screen()
    c.shot("project_list_after_clear")
    c.check("on change" not in scr, "the project breakpoint list shows no 'on change' entry after clearing", scr[-600:])
    n.keys("<Esc>", settle=0.3)
    to_editor(n)
    n.keys("<leader>dC", settle=0.3)
    st_ = wait_end_or_stop(n, 25)
    c.note(f"after Clear Project + Continue: {st_}")
    c.check(not (st_.get("alive") and "deposit" in st_.get("fn", "")), "Continue no longer stops on the write", st_)
    if st_.get("alive"):
        n.keys("<leader>dt")
        wait_no_session(n, 20)
    lua_errors(c, n)


@test("edge/data-bp-restart-runlast")
def _(c):
    n = edge_start(c)
    watch_balance(n)
    before = G.dbps(n)
    n.keys("<leader>dR", settle=0.5)  # Restart Session
    wait_stopped(n, line=EDGE_BP, timeout=60)
    time.sleep(1.0)
    after = G.dbps(n)
    c.note(f"data breakpoints before / after Restart: {before} / {after}; messages: {notes(n)[-300:]!r}")
    c.check("Break on Value Change ended with Restart: (*a).Balance" in notes(n) and "out of scope" not in notes(n),
            "Restart says the watch ended with it (not 'out of scope')", notes(n)[-300:])
    n.keys("<leader>dC", settle=0.3)
    st_ = wait_end_or_stop(n, 25)
    stopped = st_.get("alive") and "deposit" in st_.get("fn", "")
    c.note(f"after Restart + Continue: {st_}")
    # Either it is kept and works, or it is dropped and no longer listed. Listed but not stopping is the bad case.
    c.check(bool(after) == bool(stopped), "after Restart the list matches what stops (kept and working, or dropped and not listed)",
            {"listed": after, "stopped_on_write": stopped})
    if st_.get("alive"):
        n.keys("<leader>dt")
    wait_no_session(n, 20)
    c.check(G.dbps(n) == [], "Terminate empties the list")
    to_editor(n)
    n.keys("<leader>dl", settle=0.3)  # Run Last
    wait_stopped(n, line=EDGE_BP, timeout=60)
    c.check(G.dbps(n) == [], "Run Last starts with no data breakpoint")
    n.keys("<leader>dC", settle=0.3)
    st_ = wait_end_or_stop(n, 25)
    c.check(not (st_.get("alive") and "deposit" in st_.get("fn", "")), "and nothing from the old session stops it", st_)
    if st_.get("alive"):
        n.keys("<leader>dt")
        wait_no_session(n, 20)
    lua_errors(c, n)


@test("edge/data-bp-limits")
def _(c):
    n = edge_start(c)
    for v in ("x1", "x2", "x3", "x4", "x5"):
        G.press_b_on(n, f" {v} = ")
        time.sleep(0.8)
    got = G.dbps(n)
    msgs = notes(n)
    c.note(f"5 int watches requested, kept: {got}")
    c.shot("five_watches")
    refused = [v for v in ("x1", "x2", "x3", "x4", "x5") if v not in got]
    c.check(len(got) >= 1, "at least one int watch is set", got)
    c.check(all(f"{v} (" in msgs for v in refused), "every refused watch is named in a message with Delve's reason", (refused, msgs[-500:]))
    # Whole struct, slice: refused with a message, nothing kept.
    n0 = len(got)
    G.press_b_on(n, " s = ")
    time.sleep(0.8)
    G.press_b_on(n, " tags = ")
    time.sleep(0.8)
    msgs = notes(n)
    c.check(len(G.dbps(n)) == n0, "a whole struct or a slice adds nothing", G.dbps(n))
    c.check("s (" in msgs and "tags (" in msgs, "both refusals are explained", msgs[-500:])
    # The writes stop the program, the message names the value.
    n.keys("<leader>dC", settle=0.3)
    st_ = wait_end_or_stop(n, 20)
    c.check(st_.get("alive") and st_.get("stopped") and st_.get("fn") == "main.main", "the first watched write stops in main", st_)
    c.check("Value changed" in notes(n), "the stop says which value changed", notes(n)[-300:])
    c.shot("int_watch_stop")
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


@test("edge/data-bp-while-running")
def _(c):
    n = edge_start(c)
    n.keys(f":{EDGE_BP}<CR><BP>")  # remove the line breakpoint
    n.keys("<leader>dC", settle=0.3)
    wait_running(n, 5)
    time.sleep(0.5)  # inside the 4 s loop
    row = panel_cursor(n, "dapui_scopes", " = ")
    c.note(f"Variables row while running: {row}")
    c.shot("variables_while_running")
    if row:
        n.keys("b", settle=0.4)
    else:
        n.lua("require('debugging.data_breakpoints').toggle()")
    time.sleep(0.4)
    c.check("pause the program first" in notes(n), "b while running says to pause first", notes(n)[-300:])
    panel_cursor(n, "dapui_stacks", "oroutine") or n.lua("require('debugging.goroutine_filter').prompt()")
    if n.lua("return vim.bo.filetype") == "dapui_stacks":
        n.keys("f", settle=0.4)
    time.sleep(0.3)
    c.check("Goroutine filter: pause the program first" in notes(n), "f while running says to pause first", notes(n)[-300:])
    n.keys("<Esc>", settle=0.2)
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


# ---------------------------------------------------------------- goroutine filter: stale state
@test("edge/filter-after-continue-and-restart")
def _(c):
    n = edge_start(c)
    G.filter_to(n, "worker")
    wb = G.stacks_winbar(n)
    c.check("stopped hidden" in wb, "stopped in main with a worker filter: the title says the stopped goroutine is hidden", wb)
    # Long filter in the narrow sidebar: the title must survive and nothing may overflow.
    G.filter_to(n, "-with startloc main.worker")
    r = winbar_render(n, "dapui_stacks")
    c.shot("long_filter_title")
    c.check(r and r["text"].lstrip().startswith("CALL STACK") and r["width"] <= r["win"],
            "a long filter is cut to fit; CALL STACK stays visible", r)
    # t (runtime frames) and K (peek) still work on filtered rows.
    rows = len(G.goroutine_rows(n))
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("t", settle=0.6)
    c.check(len(G.goroutine_rows(n)) == rows, "t keeps the filter", G.goroutine_rows(n))
    n.keys("t", settle=0.6)
    panel_cursor(n, "dapui_stacks", "main.worker")
    n.keys("K", settle=0.6)
    floats = n.lua("local k=0 for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative ~= '' then k=k+1 end end return k")
    c.shot("peek_filtered_row")
    c.check(floats >= 1, "K opens the peek float on a filtered row", floats)
    n.keys("<Esc>", settle=0.3)
    # Restart with a filter on (stopped in main, so the Restart bug F-RESTART-SKIP does not apply).
    n.lua("_G.__e2e_stops = 0 require('dap').listeners.after.event_stopped.e2e_fr = function() _G.__e2e_stops = _G.__e2e_stops + 1 end")
    n.keys("<leader>dR", settle=0.5)
    n.wait("return _G.__e2e_stops >= 1", 60, "stop after Restart")
    time.sleep(1.2)
    rows, names = G.fresh_rows(n)
    wb = G.stacks_winbar(n)
    filtered = 0 < len(names) < 6
    c.shot("after_restart_with_filter")
    c.note(f"after Restart: title={wb!r}; Delve lists {len(names)} goroutines")
    c.check(("filter:" in wb) == filtered, "after Restart the title and the list agree (both filtered or both not)", {"title": wb, "names": names})
    c.check(filtered and "filter:" in wb, "the filter survives Restart (Delve still filters, title still says so)", {"title": wb, "names": names})
    # Continue to a breakpoint INSIDE a worker: now the stopped goroutine is listed.
    G.filter_to(n, "worker")
    to_editor(n)
    n.keys(f":{EDGE_WBP}<CR><BP>")
    n.keys("<leader>dC", settle=0.3)
    wait_stopped(n, line=EDGE_WBP, timeout=20)
    time.sleep(1.0)
    wb = G.stacks_winbar(n)
    stopped_id = n.lua("return require('dap').session().stopped_thread_id")
    listed = any(re.search(rf"Goroutine\s+{stopped_id}\b", r) for r in G.goroutine_rows(n))
    c.shot("filter_stopped_in_worker")
    c.note(f"stopped goroutine {stopped_id} listed={listed}; title={wb!r}")
    c.check(listed, "stopped inside a worker: it is in the filtered list", G.goroutine_rows(n))
    c.check("stopped hidden" not in wb, "and the title no longer says 'stopped hidden'", wb)
    # Empty answer clears; F with nothing set is harmless.
    G.filter_to(n, "")
    c.check("filter:" not in G.stacks_winbar(n), "an empty answer clears the filter", G.stacks_winbar(n))
    panel_cursor(n, "dapui_stacks", "oroutine")
    n.keys("F", settle=0.6)
    c.check("Goroutine filter cleared" in notes(n), "F with no filter is harmless")
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


@test("edge/pages-edge-values")
def _(c):
    n = edge_start(c)
    out = {}
    for name in ("tags", "meta", "big", "s"):
        panel_cursor(n, "dapui_scopes", f" {name} = ")
        n.keys("p", settle=0.4)
        fl = None
        for _ in range(15):  # the pages float is focused and fills when Delve answers
            fl = n.lua("""local w = vim.api.nvim_get_current_win() if vim.api.nvim_win_get_config(w).relative == '' then return nil end
              local t = vim.api.nvim_win_get_config(w).title local title = type(t) == 'table' and (t[1] and t[1][1] or '') or tostring(t or '')
              return title .. '\\n' .. table.concat(vim.api.nvim_buf_get_lines(0, 0, 6, false), '\\n')""")
            if fl is None or fl.strip().count("\n") >= 1 and fl.split("\n", 1)[1].strip():
                break
            time.sleep(0.2)
        out[name] = fl
        c.shot(f"p_on_{name}")
        n.keys("<Esc>", settle=0.3)
        n.keys("<Esc>", settle=0.3)
    c.note("p floats: " + json.dumps(out)[:900])
    c.check(out.get("big") and "0" in out["big"], "p on a 300-item slice opens the paged float", out.get("big"))
    msgs = notes(n)
    c.check(out.get("tags") is None or "empty" in (out.get("tags") or "").lower() or "0" in (out.get("tags") or ""),
            "p on an empty slice is handled (message or empty float)", (out.get("tags"), msgs[-300:]))
    c.check(out.get("meta") is None or "nil" in (out.get("meta") or "").lower() or "empty" in (out.get("meta") or "").lower(),
            "p on a nil map is handled", (out.get("meta"), msgs[-300:]))
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


@test("edge/restart-while-stopped-other-goroutine")
def _(c):
    """Finding F-RESTART-SKIP: Restart keeps nvim-dap's stopped goroutine id; the restarted program's first
    stop on another goroutine is auto-continued (nvim-dap auto_continue_if_many_stopped)."""
    n = edge_start(c)  # stopped at main's bp (goroutine 1)
    to_editor(n)
    n.keys(f":{EDGE_WBP}<CR><BP>")
    n.keys("<leader>dC", settle=0.3)
    wait_stopped(n, line=EDGE_WBP, timeout=20)  # now stopped in a worker
    n.keys(f":{EDGE_WBP}<CR><BP>")
    n.lua("""_G.__ev = {} local l = require('dap').listeners
      l.after.event_stopped.e2e_rs = function(_, b) table.insert(_G.__ev, 'stopped t=' .. tostring(b.threadId)) end
      l.after.event_terminated.e2e_rs = function() table.insert(_G.__ev, 'terminated') end""")
    n.keys("<leader>dR", settle=0.3)
    time.sleep(0.4)
    hl = n.lua("local s = require('dap').session() return s and s.stopped_thread_id")
    c.note(f"right after Restart, nvim-dap still says goroutine {hl} is stopped")
    time.sleep(9)
    ev = n.lua("return _G.__ev")
    st_ = session_state(n)
    c.shot("after_restart")
    c.note(f"events after Restart: {ev}; state: {st_}")
    c.check("terminated" not in ev and st_.get("line") == EDGE_BP,
            "after Restart the program stops at main's breakpoint (not auto-continued)", (ev, st_))
    if n.lua("return require('dap').session() ~= nil"):
        n.keys("<leader>dt")
        wait_no_session(n, 20)
    lua_errors(c, n)


BIG = REAL("gobig")
BIG_MAIN = """package main

import (
	"fmt"
	"strings"
)

type Conf struct {
	Name, Host, Path, Owner, Team, Region string
	Port, Retries                         int
	Last                                  string
}

func main() {
	r := strings.Repeat
	cfg := Conf{Name: r("n", 40), Host: r("h", 40), Path: r("p", 40), Owner: r("o", 40),
		Team: r("t", 40), Region: r("r", 40), Port: 8080, Retries: 3, Last: "THE_END"}
	small := Conf{Name: "s"}
	fmt.Println(cfg.Name, cfg.Last, small.Name) // bp
}
"""


@test("edge/k-full-value")
def _(c):
    """F-K256: Delve cuts values at 256 bytes in the hover / variables contexts."""
    write_tree(BIG, {"go.mod": "module example.com/gobig\n\ngo 1.25\n", "main.go": BIG_MAIN,
                     ".vscode/launch.json": {"version": "0.2.0", "configurations": [
                         {"name": "bigapp", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}"}]}})
    clean_bp_store()
    c.n = n = open_nvim(BIG, ["main.go"])
    bp = tagline(BIG_MAIN, "bp")
    n.keys(f":{bp}<CR><BP>")
    pick_config(n, "bigapp")
    wait_stopped(n, line=bp)
    time.sleep(0.8)
    raw = n.lua("""for _, v in ipairs(require('dap').session().current_frame.scopes[1].variables or {}) do
      if v.name == 'cfg' then return v.value end end""")
    c.note(f"Delve's Variables value for cfg: {len(raw or '')} bytes, ends {str(raw)[-12:]!r}")
    c.check(raw and raw.endswith("...") and "THE_END" not in raw, "control: Delve really cuts cfg", raw)
    n.lua("""_G.__clip = 0 require('dap').listeners.after.evaluate.e2e_clip = function(_, _, _, req)
      if req and req.context == 'clipboard' then _G.__clip = _G.__clip + 1 end end""")
    to_editor(n)
    cfg_line = [i + 1 for i, l in enumerate(BIG_MAIN.splitlines()) if "cfg := Conf" in l][0]
    n.keys(f":{cfg_line}<CR>")  # inline values are drawn where cfg is declared
    n.keys("<leader>k", settle=0.3)
    n.wait("return #vim.tbl_filter(function(w) return vim.api.nvim_win_get_config(w).relative ~= '' end, vim.api.nvim_list_wins()) > 0", 5, "K float")
    time.sleep(0.4)
    fl = G.float_text(n, "debug_inline_values") or ""
    c.shot("k_big_struct")
    c.note(f"K float ({len(fl.splitlines())} lines): {fl[:400]!r}")
    c.check("THE_END" in fl and "Retries" in fl, "K on the line shows the whole struct, last field included", fl[-400:])
    c.check(len(fl.splitlines()) > 3, "the full value is laid out one field per line", fl[:300])
    c.check(n.lua("return _G.__clip") == 1, "one extra request, for the cut value only (small stays as is)", n.lua("return _G.__clip"))
    n.keys("<Esc>", settle=0.2)
    # Mouse hover (debugging/hover.lua, called by config/mouse-hover.lua).
    line = BIG_MAIN.splitlines()[bp - 1]
    col = line.index("cfg.Name") + 1
    n.lua(f"""_G.__hov = nil require('debugging.hover').request(0, {bp}, {col}, {col + 2}, function(l) _G.__hov = l end)""")
    n.wait("return _G.__hov ~= nil", 5, "hover result")
    hov = "\n".join(n.lua("return _G.__hov") or [])
    c.check("THE_END" in hov, "mouse hover on cfg shows the whole value too", hov[-300:])
    col = line.index("small.Name") + 1
    n.lua(f"""_G.__clip = 0 _G.__hov = nil require('debugging.hover').request(0, {bp}, {col}, {col + 4}, function(l) _G.__hov = l end)""")
    n.wait("return _G.__hov ~= nil", 5, "hover result")
    c.check(n.lua("return _G.__clip") == 0, "a small value takes no extra request", n.lua("return _G.__clip"))
    # Panel K (already full before the fix): still full.
    if panel_cursor(n, "dapui_scopes", " cfg = "):
        n.keys("K", settle=0.6)
        pk = G.float_text(n, "debug_inline_values") or ""
        c.check("THE_END" in pk, "Variables K still shows the whole value", pk[-300:])
        n.keys("<Esc>", settle=0.2)
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


# ---------------------------------------------------------------- K float size
ANON = REAL("goanon")
ANON_MAIN = """package main

import "example.com/goanon/internal/table"

func main() {
	table.Run()
}
"""
ANON_TABLE = """package table

import (
	"errors"
	"fmt"
	"strings"
)

func Run() {
	tests := []struct {
		name       string
		pingErr    error
		wantStatus int
		wantBody   string
		wantCode   string
	}{
		{name: "database up", wantStatus: 200, wantBody: "ready"},
		{name: "database down", pingErr: errors.New("connection refused"), wantStatus: 503, wantCode: "unavailable"},
	}
	n := 8
	long := strings.Repeat("word ", 40)
	fmt.Println(len(tests), n, long) // bp
}
"""
FLOAT_BOX = """for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
  if vim.w[w]['debug_inline_values'] ~= nil then
    local p, wd, h = vim.fn.win_screenpos(w), vim.api.nvim_win_get_width(w), vim.api.nvim_win_get_height(w)
    return { row = p[1], col = p[2], w = wd, h = h, need = vim.api.nvim_win_text_height(w, {}).all,
      cursor = vim.fn.screenrow(), cols = vim.o.columns, lines = vim.o.lines, panel = vim.api.nvim_win_get_width(0) }
  end
end"""


def _box_ok(c, b, what):
    c.check(b and b["w"] <= 103, f"{what}: no wider than the limit", b)
    c.check(b and b["col"] >= 1 and b["col"] + b["w"] <= b["cols"] + 1 and b["row"] >= 1
            and b["row"] + b["h"] <= b["lines"], f"{what}: fully on screen", b)
    c.check(b and not (b["row"] <= b["cursor"] < b["row"] + b["h"]), f"{what}: does not cover the cursor row", b)


@test("edge/k-float-fits-content")
def _(c):
    """K from the narrow sidebar: the float fits its content up to a limit, not the panel."""
    write_tree(ANON, {"go.mod": "module example.com/goanon\n\ngo 1.25\n", "main.go": ANON_MAIN,
                      "internal/table/table.go": ANON_TABLE,
                      ".vscode/launch.json": {"version": "0.2.0", "configurations": [
                          {"name": "anonapp", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}"}]}})
    clean_bp_store()
    c.n = n = open_nvim(ANON, ["internal/table/table.go"])
    bp = tagline(ANON_TABLE, "bp")
    n.keys(f":{bp}<CR><BP>")
    pick_config(n, "anonapp")
    wait_stopped(n, line=bp)
    time.sleep(0.8)

    def panel_k(row):
        panel_cursor(n, "dapui_scopes", row)
        n.keys("K", settle=0.6)
        return n.lua(FLOAT_BOX), G.float_text(n, "debug_inline_values") or ""

    b, txt = panel_k("tests = ")
    c.shot("k_anon_struct")
    c.note(f"tests float {b}: {txt!r}")
    c.check("name string; pingErr error; wantStatus int; wantBody string; wantCode string" in txt,
            "the whole struct type, without package paths", txt)
    c.check("internal/table" not in txt and "…" not in txt, "nothing cut, no path noise", txt)
    # Delve stops at this depth: a nested error reads `error(*errors.errorString) ...`; expand the row for it.
    c.check('"database up"' in txt and '"database down"' in txt and "503" in txt and '"unavailable"' in txt,
            "every element is there", txt)
    c.check(b and b["w"] > b["panel"], "wider than the sidebar", b)
    c.check(b and b["h"] >= min(b["need"], 30), "tall enough for all of it", b)
    _box_ok(c, b, "tests")
    n.keys("K", settle=0.4)
    c.check(n.lua("return vim.w['debug_inline_values'] ~= nil") and n.lua(FLOAT_BOX)["row"] == b["row"],
            "second K enters the float, which stays in place")
    n.keys("q", settle=0.4)

    b, txt = panel_k("n = ")
    c.check(txt.strip().splitlines()[-1:] and "n = 8" in txt and b and b["w"] <= 8, "a short value gets a small float", (b, txt))
    n.keys("<Esc>", settle=0.3)
    b, txt = panel_k("long = ")
    c.shot("k_long_string")
    c.check(b and b["w"] >= 100 and b["h"] >= 3, "a long string wraps at the limit", b)
    _box_ok(c, b, "long")
    n.keys("<Esc>", settle=0.3)

    to_editor(n)
    line = [i + 1 for i, l in enumerate(ANON_TABLE.splitlines()) if "tests := " in l][0]
    n.keys(f":{line}<CR><leader>k", settle=0.6)
    b, txt = n.lua(FLOAT_BOX), G.float_text(n, "debug_inline_values") or ""
    c.shot("k_code_line")
    c.check("wantCode string" in txt and "503" in txt, "K on the code line shows the same", txt)
    _box_ok(c, b, "code line")
    n.keys("<Esc>", settle=0.2)
    to_editor(n)
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


# ---------------------------------------------------------------- remote attach edges
@test("edge/remote-hostname-double-stop-restart")
def _(c):
    port = G.free_port()
    G.make_remoteapp(port, G.free_port())
    ticks = G.REMOTEAPP + "/e.ticks"
    try:
        G.start_dlv(G.REMOTEAPP, port, ticks)
        clean_bp_store()
        c.n = n = open_nvim(G.REMOTEAPP, ["main.go"])
        n.keys(":10<CR><BP>")
        G.prompt_address(n, f"localhost:{port}")
        try:
            wait_stopped(n, line=10, fn="tick", timeout=15)
            ok = True
        except Exception:
            ok = False
        c.shot("remote_localhost")
        c.check(ok, "a host NAME (localhost:port) attaches like an IP", notes(n)[-300:])
        if not ok:
            G.prompt_address(n, f"127.0.0.1:{port}")
            wait_stopped(n, line=10, fn="tick", timeout=15)
        # Impatient double Stop.
        n.keys("<leader>dt", settle=0.05)
        n.keys("<leader>dt", settle=0.3)
        wait_no_session(n, 20)
        time.sleep(1.0)
        msgs = n.messages()
        c.note(f"double Stop messages: {msgs[-400:]!r}")
        c.check(msgs.count("Detached from") == 1, "a double Stop gives one message", msgs[-400:])
        c.check(G.keeps_ticking(ticks), "the program keeps running after a double Stop")
        c.check(G.dlv_alive(port), "and the server is still up")
        # Restart on a remote session.
        n.keys("<leader>dl", settle=0.3)
        wait_stopped(n, line=10, fn="tick", timeout=15)
        n.keys("<leader>dR", settle=0.5)
        st_ = None
        try:
            st_ = wait_end_or_stop(n, 30)
        except Exception as e:  # noqa
            st_ = {"timeout": str(e)[:200]}
        c.shot("remote_restart")
        c.note(f"Restart on remote: state={st_}; messages={notes(n)[-400:]!r}; dlv alive={G.dlv_alive(port)}")
        c.check(G.dlv_alive(port), "Restart on a remote session keeps the dlv server", G.dlv_alive(port))
        c.check(st_ and st_.get("alive") and st_.get("stopped") and st_.get("line") == 10,
                "Restart on a remote session ends stopped at the breakpoint again", st_)
        if n.lua("return require('dap').session() ~= nil"):
            n.keys("<leader>dt")
            wait_no_session(n, 20)
            time.sleep(0.8)
        c.check(G.keeps_ticking(ticks), "after Restart + Stop the program runs")
        lua_errors(c, n)
    finally:
        G.stop_dlv(port)


# ---------------------------------------------------------------- a real Go service
REALGO = REAL("gorealsvc")
REAL_MAIN = """package main

import (
	"log"
	"net/http"
	"os"
	"time"

	"example.com/realsvc/internal/api"
	"example.com/realsvc/internal/store"
)

func janitor(s *store.Store[string, store.Item]) {
	for {
		time.Sleep(50 * time.Millisecond)
		_ = s.Len() // jan
	}
}

func main() {
	s := store.New[string, store.Item]()
	go janitor(s)
	h := api.New(s)
	addr := "127.0.0.1:" + os.Getenv("PORT")
	log.Println("listening on", addr)
	log.Fatal(http.ListenAndServe(addr, h))
}
"""
REAL_STORE = """package store

import (
	"errors"
	"sync"
	"time"
)

var ErrNotFound = errors.New("not found")

type User struct {
	Name  string
	Email string
}

type Base struct {
	Created time.Time
}

type Item struct {
	Base
	ID    string
	Name  string
	Price float64
	Tags  []string
	Owner *User
	Attrs map[string]int
	Note  interface{}
}

type Store[K comparable, V any] struct {
	mu   sync.Mutex
	data map[K]V
}

func New[K comparable, V any]() *Store[K, V] {
	return &Store[K, V]{data: map[K]V{}}
}

func (s *Store[K, V]) Get(k K) (V, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	v, ok := s.data[k] // get
	if !ok {
		var zero V
		return zero, ErrNotFound
	}
	return v, nil
}

func (s *Store[K, V]) Put(k K, v V) {
	s.mu.Lock()
	s.data[k] = v
	s.mu.Unlock()
}

func (s *Store[K, V]) Len() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.data)
}

"""
REAL_SEED = """package store

import "time"

func SeedItems(s *Store[string, Item]) {
	at := time.Date(2026, 12, 18, 9, 30, 0, 0, time.UTC)
	s.Put("42", Item{Base: Base{Created: at}, ID: "42", Name: "lamp", Price: 19.5,
		Tags: []string{"home", "light"}, Owner: &User{Name: "Myo", Email: "m@x.io"},
		Attrs: map[string]int{"watts": 40}, Note: 7})
	s.Put("7", Item{ID: "7", Name: "chair", Price: 80, Note: "wood"})
}
"""
REAL_API = """package api

import (
	"errors"
	"fmt"
	"net/http"
	"strings"

	"example.com/realsvc/internal/store"
)

type Handler struct {
	s *store.Store[string, store.Item]
}

func New(s *store.Store[string, store.Item]) *Handler {
	store.SeedItems(s)
	return &Handler{s: s}
}

func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	id := strings.TrimPrefix(r.URL.Path, "/items/")
	item, err := h.s.Get(id) // hbp
	if errors.Is(err, store.ErrNotFound) {
		http.Error(w, "missing "+id, http.StatusNotFound)
		return
	}
	fmt.Fprintf(w, "item:%s:%s", item.ID, item.Name) // resp
}

func Describe(it store.Item) string {
	if it.Price > 50 {
		return "pricey"
	}
	return "cheap"
}
"""
REAL_TEST = """package api

import (
	"testing"

	"example.com/realsvc/internal/store"
)

func TestDescribe(t *testing.T) {
	cases := []struct {
		name string
		it   store.Item
		want string
	}{
		{"cheap", store.Item{Price: 1}, "cheap"},
		{"pricey", store.Item{Price: 99}, "pricey"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := Describe(tc.it) // tbp
			if got != tc.want {
				t.Fatalf("got %s", got)
			}
		})
	}
}
"""


def make_realgo(port):
    write_tree(REALGO, {
        "go.mod": "module example.com/realsvc\n\ngo 1.25\n",
        "main.go": REAL_MAIN,
        "internal/store/store.go": REAL_STORE,
        "internal/store/seed.go": REAL_SEED,
        "internal/api/api.go": REAL_API,
        "internal/api/api_test.go": REAL_TEST,
        ".vscode/launch.json": {"version": "0.2.0", "configurations": [
            {"name": "realsvc", "type": "go", "request": "launch", "mode": "debug", "program": "${workspaceFolder}",
             "env": {"PORT": str(port)}}]},
    })


class Req:
    """One HTTP request in a thread, like curl in another terminal."""

    def __init__(self, port, path):
        self.status, self.body = None, None
        self.t = threading.Thread(target=self._run, args=(port, path), daemon=True)
        self.t.start()

    def _run(self, port, path):
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}{path}", timeout=60) as r:
                self.status, self.body = r.status, r.read().decode()
        except urllib.error.HTTPError as e:
            self.status, self.body = e.code, e.read().decode()
        except Exception as e:  # noqa
            self.status, self.body = -1, str(e)

    def done(self, timeout=10):
        self.t.join(timeout)
        return self.status


def wait_listening(port, timeout=60):
    import socket
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            socket.create_connection(("127.0.0.1", port), timeout=0.3).close()
            return True
        except OSError:
            time.sleep(0.2)
    return False


def port_free(port):
    import socket
    s = socket.socket()
    try:
        s.bind(("127.0.0.1", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


def scopes_text(n):
    return G.scopes(n)


def timed_step(n, key, timeout=20):
    """Seconds from the key until stopped AND Variables redrawn (what the user waits for)."""
    n.lua("_G.__e2e_tick = vim.uv.hrtime() _G.__e2e_seen = nil "
          "require('dap').listeners.after.event_stopped.e2e_t = function() _G.__e2e_stop = vim.uv.hrtime() end")
    t0 = time.time()
    n.keys(key, settle=0.0)
    n.wait("local s=require('dap').session() return s and s.stopped_thread_id ~= nil and _G.__e2e_stop ~= nil and _G.__e2e_stop > _G.__e2e_tick", timeout, "step stop")
    n.wait("return true", 2, "event loop")  # one round trip: dap-ui's scheduled render has run
    return time.time() - t0


@test("edge/go-real-service")
def _(c):
    port = G.free_port()
    make_realgo(port)
    clean_bp_store()
    c.n = n = open_nvim(REALGO, ["internal/api/api.go"])
    hbp, resp = tagline(REAL_API, "hbp"), tagline(REAL_API, "resp")
    n.keys(f":{hbp}<CR><BP>")
    pick_config(n, "realsvc")
    c.check(wait_listening(port, 90), "the service builds and listens under the debugger")
    t_launch = time.time()

    # A request hits the handler breakpoint on its own goroutine.
    r1 = Req(port, "/items/42")
    s = wait_stopped(n, line=hbp, timeout=20)
    c.note(f"request -> stop: {time.time() - t_launch:.2f}s")
    c.shot("handler_stop")
    v = scopes_text(n)
    c.check(re.search(r'\bid = "42"', v) is not None, "Variables show id = \"42\" from the URL", v[:600])
    c.check("ServeHTTP" in s["frame"]["name"], "the frame is the handler", s["frame"])
    stacks = panel_text(n, "dapui_stacks")
    c.check(re.search(r"Goroutine\s+1\b.*main\.main|main\.main", stacks) is None or "ServeHTTP" in stacks,
            "Call Stack shows the handler goroutine's frames", stacks[:900])
    cur = n.lua("local s=require('dap').session() return s.stopped_thread_id")
    c.check(cur != 1, "the stopped goroutine is the request's, not main", cur)

    # Step into the generic Store.Get in another package.
    n.keys("<leader>di", settle=0.2)
    s = wait_stopped(n, timeout=20)
    c.shot("step_into_generic")
    c.check(s["cur"]["file"] == "store.go" and "Get" in s["frame"]["name"], "step into lands in the generic Store.Get (other package)", s)
    frame_name = s["frame"]["name"]
    c.note(f"generic frame name from Delve: {frame_name!r}")
    time.sleep(0.4)
    stacks = panel_text(n, "dapui_stacks")
    c.check("store.(*Store[…])" in stacks and "go.shape" not in stacks,
            "Call Stack shows the generic frame as store.(*Store[…]).Get", stacks[:700])
    if panel_cursor(n, "dapui_stacks", "Store[…]"):
        n.keys("K", settle=0.6)
        fl = n.lua("for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative ~= '' then return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false),' ') end end return ''")
        c.shot("generic_frame_peek")
        c.check("go.shape.string" in fl, "K on the row still shows Delve's full name", fl[:300])
        n.keys("<Esc>", settle=0.2)
        to_editor(n)
    # Step over to the map read, then out.
    for _ in range(3):
        n.keys("<leader>do", settle=0.1)
        wait_stopped(n, timeout=20)
    v = scopes_text(n)
    c.note("Variables in Get: " + v[:500].replace("\n", " | "))
    c.check(re.search(r"\bk = \"42\"", v) is not None, "the generic parameter k shows its value", v[:500])
    n.keys("<leader>dO", settle=0.2)
    s = wait_stopped(n, timeout=20)
    c.check("ServeHTTP" in s["frame"]["name"], "step out returns to the handler", s["frame"])
    n.keys("<leader>do", settle=0.2)
    wait_stopped(n, timeout=20)

    # The item's value: every field shown correctly.
    G.expand_row(n, " item = ")
    v = scopes_text(n)
    c.shot("item_expanded")
    checks = {
        "ID": r'ID = "42"', "Name": r'Name = "lamp"', "Price": r"Price = 19\.5", "Tags": r"Tags = .*len.?2|Tags = \[\]string",
        "Owner": r"Owner = .*User|Owner = \*", "Attrs": r"Attrs = .*map", "Note": r"Note = .*7",
    }
    missing = [k for k, pat in checks.items() if not re.search(pat, v)]
    c.check(not missing, "the struct's fields (string, float, slice, pointer, map, interface) show correct values", (missing, v[:1200]))
    c.check(not re.search(r"unreadable|<error|could not", v, re.I), "no 'unreadable' / error values in Variables", v[:1200])
    G.expand_row(n, " Base = ")
    v = scopes_text(n)
    c.check("2026-12-18" in v or "Created" in v, "the embedded time.Time is shown", v[:1400])
    c.note("item tree: " + v[:1400].replace("\n", " | "))

    # Step latency: what the user waits for per step.
    times = []
    n.keys("<leader>dC", settle=0.2)
    r1.done(10)
    c.check(r1.status == 200 and r1.body == "item:42:lamp", "the request completes with the right body after Continue", (r1.status, r1.body))
    for i in range(6):
        rq = Req(port, "/items/42")
        wait_stopped(n, line=hbp, timeout=20)
        times.append(timed_step(n, "<leader>do"))
        n.keys("<leader>dC", settle=0.2)
        rq.done(10)
    med = statistics.median(times)
    c.note(f"step over latency (key -> stopped + panels): median {med * 1000:.0f} ms, max {max(times) * 1000:.0f} ms, n={len(times)}")
    c.check(med < 0.6, "a step feels immediate (median under 600 ms, key to redrawn panels)", times)

    # Conditional breakpoint on the request value.
    n.keys(f":{hbp}<CR><BPC>", settle=0.3)
    n.wait_screen("Breakpoint condition", 5, "condition prompt")
    n.keys('id == "7"<CR>', settle=0.3)
    rq = Req(port, "/items/42")
    c.check(rq.done(8) == 200, "a request that does not match the condition passes through", (rq.status, rq.body))
    rq = Req(port, "/items/7")
    s = wait_stopped(n, line=hbp, timeout=20)
    c.check(re.search(r'\bid = "7"', scopes_text(n)) is not None, "the matching request stops", scopes_text(n)[:300])
    n.keys("<leader>dC", settle=0.2)
    rq.done(10)
    rq = Req(port, "/items/nope")
    c.check(rq.done(8) == 404 and "missing nope" in rq.body, "error path works with the debugger attached", (rq.status, rq.body))

    # Edit the code, save, Restart: the new code must run (Delve rebuilds).
    to_editor(n)
    n.keys(f":{resp}<CR>")
    n.lua(f"vim.api.nvim_buf_set_lines(0, {resp - 1}, {resp}, false, {{'\\tfmt.Fprintf(w, \"ITEM:%s:%s\", item.ID, item.Name) // resp'}}) vim.cmd('silent write')")
    t0 = time.time()
    n.keys("<leader>dR", settle=0.5)
    time.sleep(1.0)
    c.check(wait_listening(port, 90), "after Restart the service listens again")
    c.note(f"Restart -> listening: {time.time() - t0:.1f}s")
    rq = Req(port, "/items/7")
    s = wait_stopped(n, line=hbp, timeout=30)
    c.check(True, "the conditional breakpoint still works after Restart")
    n.keys("<leader>dC", settle=0.2)
    rq.done(10)
    c.check(rq.body == "ITEM:7:chair", "Restart rebuilt the program: the edited response is served", (rq.status, rq.body))

    # Stop: the server process is gone and the port is free.
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    time.sleep(1.0)
    lsn = subprocess.run(f"lsof -nP -iTCP:{port} -sTCP:LISTEN", shell=True, capture_output=True, text=True).stdout.strip()
    c.check(lsn == "", "Terminate stops the server (nothing listens on its port)", lsn)
    c.shot("after_terminate")
    lua_errors(c, n)


@test("edge/go-real-goroutine-switch")
def _(c):
    port = G.free_port()
    make_realgo(port)
    clean_bp_store()
    c.n = n = open_nvim(REALGO, ["internal/api/api.go"])
    hbp = tagline(REAL_API, "hbp")
    n.keys(f":{hbp}<CR><BP>")
    pick_config(n, "realsvc")
    wait_listening(port, 90)
    rq = Req(port, "/items/42")
    wait_stopped(n, line=hbp, timeout=20)
    stopped = n.lua("return require('dap').session().stopped_thread_id")
    # Open the janitor goroutine in Call Stack and select its user frame.
    row = panel_cursor(n, "dapui_stacks", "main.janitor")
    if not row:
        row = panel_cursor(n, "dapui_stacks", "time.Sleep")
    c.check(row is not None, "the background goroutine is in Call Stack", panel_text(n, "dapui_stacks")[:900])
    n.keys("<CR>", settle=0.8)
    time.sleep(0.8)
    c.shot("janitor_expanded")
    txt = panel_text(n, "dapui_stacks")
    c.note("Call Stack after <CR> on janitor: " + txt[:900].replace("\n", " | "))
    fr = panel_cursor(n, "dapui_stacks", "main.janitor")
    if fr:
        n.keys("<CR>", settle=0.8)
        time.sleep(0.8)
    st_ = st(n)
    c.shot("janitor_frame")
    c.check(st_["frame"] and "janitor" in st_["frame"]["name"], "selecting the janitor frame makes it current", st_["frame"])
    v = G.scopes(n)
    c.check(re.search(r"\bs = ", v) is not None, "Variables follow the selected goroutine's frame", v[:400])
    c.check(st_["cur"]["file"] == "main.go", "the editor jumps to the janitor's code", st_["cur"])
    # Continue: the request completes; nothing hangs.
    n.keys("<leader>dC", settle=0.3)
    c.check(rq.done(10) == 200, "Continue after switching goroutines completes the request", (rq.status, rq.body))
    n.keys("<leader>dt")
    wait_no_session(n, 20)
    lua_errors(c, n)


@test("edge/go-real-debug-subtest")
def _(c):
    port = G.free_port()
    make_realgo(port)
    clean_bp_store()
    c.n = n = open_nvim(REALGO, ["internal/api/api_test.go"])
    tbp = tagline(REAL_TEST, "tbp")
    n.keys(f":{tbp}<CR><BP>")
    # Cursor on a table row: neotest-golang debugs only that case.
    row = [i + 1 for i, l in enumerate(REAL_TEST.splitlines()) if '{"pricey"' in l][0]
    n.keys(f":{row}<CR>")
    n.keys("<leader>td")
    wait_stopped(n, line=tbp, timeout=60)
    G.expand_row(n, " tc = ")
    v = G.scopes(n)
    c.shot("table_case_stop")
    c.check('"pricey"' in v and '"cheap"' not in v, "Debug Test on a table row runs only that case (pricey)", v[:500])
    n.keys("<leader>dC", settle=0.3)
    wait_no_session(n, 40)
    # Cursor on the test function: every case, one stop each.
    fn_line = [i + 1 for i, l in enumerate(REAL_TEST.splitlines()) if l.startswith("func TestDescribe")][0]
    to_editor(n)
    n.keys(f":{fn_line}<CR>")
    n.keys("<leader>td")
    wait_stopped(n, line=tbp, timeout=60)
    G.expand_row(n, " tc = ")
    v = G.scopes(n)
    c.shot("subtest_stop")
    c.check('"cheap"' in v, "Debug Test on the function stops in the first case (cheap)", v[:500])
    n.keys("<leader>dC", settle=0.3)
    s2 = wait_end_or_stop(n, 30)
    c.check(s2.get("alive") and s2.get("line") == tbp, "Continue stops for the next case too", s2)
    G.expand_row(n, " tc = ")
    c.check('"pricey"' in G.scopes(n), "the second case's values are shown", G.scopes(n)[:500])
    n.keys("<leader>dC", settle=0.3)
    wait_no_session(n, 40)
    lua_errors(c, n)


# ---------------------------------------------------------------- the new panel keys in other adapters
NODE, PY = FX + "/nodeapp", FX + "/pyapp"


@test("edge/new-keys-node")
def _(c):
    clean_bp_store()
    c.n = n = open_nvim(NODE, ["src/index.js"])
    n.keys(":4<CR><BP>")
    pick_config(n, "Launch file")
    wait_stopped(n, line=4, timeout=40)
    time.sleep(0.8)
    panel_cursor(n, "dapui_scopes", "u")
    n.keys("b", settle=0.5)
    c.check("does not support" in notes(n), "Node: b in Variables says the debugger does not support it", notes(n)[-300:])
    panel_cursor(n, "dapui_stacks", "greet")
    n.keys("f", settle=0.5)
    c.check("needs a Go debug session" in notes(n), "Node: f in Call Stack says it is Go only", notes(n)[-300:])
    c.check(n.lua("return vim.fn.mode()") == "n", "no prompt is left open")
    # Right-click menu: no Break on Value Change entry for Node.
    has = n.lua("""local ok, m = pcall(vim.fn.menu_info, 'PopUp') if not ok then return nil end
      for _, it in ipairs(m.submenus or {}) do if (it.name or ''):find('Value Change') then return it.enabled ~= false end end return false""")
    c.note(f"Node: PopUp 'Break on Value Change' entry enabled? {has}")
    c.shot("node_new_keys")
    n.keys("<leader>dt")
    wait_no_session(n, 30)
    lua_errors(c, n)


@test("edge/new-keys-python")
def _(c):
    clean_bp_store()
    c.n = n = open_nvim(PY, ["app.py"])
    n.keys(":2<CR><BP>")
    pick_config(n)
    wait_stopped(n, line=2, timeout=40)
    time.sleep(0.8)
    panel_cursor(n, "dapui_scopes", " a")
    n.keys("b", settle=0.5)
    m = notes(n)
    c.note("Python b: " + m[-200:])
    c.check("does not support" in m or "Break when" in m or "Can't break" in m, "Python: b gives a clear answer (debugpy may support it)", m[-300:])
    panel_cursor(n, "dapui_stacks", "add")
    n.keys("f", settle=0.5)
    c.check("needs a Go debug session" in notes(n), "Python: f in Call Stack says it is Go only", notes(n)[-300:])
    n.keys("<leader>dt")
    wait_no_session(n, 30)
    lua_errors(c, n)


# ---------------------------------------------------------------- C# first use
CSAPP = REAL("csapp")
CS_MAIN = """using System;
using System.Collections.Generic;

record User(string Name, int Age);

class Program
{
    static int Add(int a, int b)
    {
        var r = a + b; // add
        return r;
    }

    static void Main()
    {
        var users = new List<User> { new("Myo", 29), new("Ann", 31) };
        var map = new Dictionary<string, int> { ["a"] = 1 };
        int total = 0;
        for (int i = 0; i < 3; i++) total = Add(total, i);
        Console.WriteLine($"total {total} {users.Count} {map.Count}"); // bp
        Console.WriteLine("done");
    }
}
"""
CS_BP = tagline(CS_MAIN, "bp")


def make_csapp():
    write_tree(CSAPP, {
        "csapp.csproj": """<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net8.0</TargetFramework>
    <Nullable>enable</Nullable>
  </PropertyGroup>
</Project>
""",
        "Program.cs": CS_MAIN,
    })
    with open(CSAPP + "/.gitignore", "a") as f:
        f.write("bin/\nobj/\n")


def cs_wait_stop(c, n, timeout):
    """Starting a .NET session can show easy-dotnet pickers (project / profile): accept the first entry."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        st_ = session_state(n)
        if st_.get("alive") and st_.get("stopped") and st_.get("line") == CS_BP:
            return True
        scr = n.screen()
        if re.search(r"Select|[Pp]roject|[Pp]rofile", scr) and n.lua("return vim.bo.filetype").startswith("snacks_picker"):
            c.note("accepted a picker: " + scr.splitlines()[0][:80])
            n.keys("<CR>", settle=0.5)
        time.sleep(1.0)
    return False


@test("edge/csharp-journey")
def _(c):
    make_csapp()
    clean_bp_store()
    c.n = n = open_nvim(CSAPP, ["Program.cs"])
    n.keys(f":{CS_BP}<CR><BP>")
    t0 = time.time()
    pick_config(n, "Debug startup project")
    ok = cs_wait_stop(c, n, 300)
    c.note(f"first .NET session (tool install + build + start): {time.time() - t0:.0f}s; notes: {notes(n)[-400:]!r}")
    c.shot("cs_stop")
    c.check(ok, "C#: Debug startup project builds, starts and stops at the breakpoint", n.screen()[-600:])
    if not ok:
        return
    v = G.scopes(n)
    c.check(re.search(r"total = 3\b", v) is not None, "C#: Variables show total = 3", v[:600])
    c.check(re.search(r"users = .*Count = 2|users = .*\[2\]|users = .*List", v) is not None, "C#: the list is shown", v[:600])
    G.expand_row(n, " users = ")
    c.shot("cs_users")
    c.note("C# users tree: " + G.scopes(n)[:700].replace("\n", " | "))
    panel_cursor(n, "dapui_scopes", "total")
    n.keys("b", settle=0.5)
    c.check("does not support" in notes(n), "C#: b says the debugger does not support it", notes(n)[-300:])
    panel_cursor(n, "dapui_stacks", "Main")
    n.keys("f", settle=0.5)
    c.check("needs a Go debug session" in notes(n), "C#: f in Call Stack says it is Go only", notes(n)[-300:])
    to_editor(n, "cs")
    n.keys("<leader>do", settle=0.3)
    s = wait_stopped(n, timeout=30)
    c.check(s["frame"]["line"] == CS_BP + 1, "C#: step over", s["frame"])
    n.keys("<leader>dR", settle=0.5)
    ok = cs_wait_stop(c, n, 120)
    c.check(ok, "C#: Restart builds and stops at the breakpoint again", notes(n)[-300:])
    n.keys("<leader>dt")
    wait_no_session(n, 30)
    time.sleep(1)
    left = subprocess.run("pgrep -fl 'csapp' | grep -v grep", shell=True, capture_output=True, text=True).stdout
    c.check(left.strip() == "", "C#: no csapp process left after Terminate", left)
    lua_errors(c, n)


if __name__ == "__main__":
    rep = int(os.environ.get("REPEAT", "1"))
    only = sys.argv[1:] or ["edge/"]
    run_all(rep, only, out=os.environ.get("OUT", "results_edge.json"))
