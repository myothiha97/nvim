# Debugging (DAP)

Everything debugger-related lives here. Imported from `lua/config/lazy.lua`
as `{ import = "debugging.plugins" }`. Built on LazyVim's `dap.core` and
`lang.*` extras; nothing extra is installed.

**Need to change or fix something? Start with `MAINTENANCE.md`** (situations, steps, rollbacks).

Plan and research: `/mnt/project-files/go-debugger/go-debugger-gui-plan.md`
(project files), freeze trace: `todos/freeze/freeze-override-2026-11-04-debugger-gui.md`.

## Files

| File | What |
|---|---|
| `plugins/core.lua` | nvim-dap spec: keys, session listeners, Delve config hook, breakpoint restore at startup |
| `plugins/ui.lua` | nvim-dap-ui spec (replaces LazyVim's open/close listeners) + inline values |
| `plugins/go.lua` | mason-nvim-dap Delve handler (no duplicate Go configs); `Attach to remote dlv (host:port)` config provider |
| `plugins/node.lua`, `node.lua` | Node/JS/TS: `npm script…` and `Attach to port 9229` configs (nvim-dap config provider) on top of LazyVim's js-debug setup; Debug Test via neotest |
| `plugins/csharp.lua`, `csharp.lua` | C# / .NET: easy-dotnet.nvim (native arm64 netcoredbg, builds first, launchSettings.json profiles); `<leader>dC` entries that Restart / Run Again can repeat; Debug Test via its test keys |
| `plugins/python.lua`, `python.lua` | Python: `Module… (python -m)` and `Django: runserver` configs on top of LazyVim's nvim-dap-python/debugpy; Debug Test via neotest |
| `delve.lua` | Delve launch options, function breakpoints, remote attach (`mode = "remote"` connects to a running dlv server) |
| `breakpoints.lua` | Persistence per project: line (+condition/hit/log) and function breakpoints |
| `prompts.lua` | Floating prompts for condition / hit count / log message; Esc cancels |
| `controls.lua` | The control bar, built in full (no patching of dap-ui's string) |
| `layout.lua` | When panels open/close, which panels, titles, fixed sizes |
| `mouse.lua` | Click the gutter (sign area or line number) to toggle a breakpoint without moving the cursor; fold cells still fold |
| `menu.lua` | Right-click menu: debug entries for the clicked line, at most 5, chosen per state (stopped / breakpoint / test file); in test files also Run Test, Run File Tests, Show Test Output (not counted in the 5) |
| `hover.lua` | While stopped, mouse hover shows the value of the hovered expression (called from `config/mouse-hover.lua`; LSP hover is the fallback). A value Delve cut at 256 bytes is fetched again in full (`clipboard` context), for `inline.lua` too |
| `copy.lua` | Copy Value: `y` or right-click in Variables / Watches copies the full value (adapter's clipboard context); `K` / `<leader>k` there shows it in a float; `Y` copies the row as an expression; `p` opens `pages.lua` |
| `inline.lua` | While stopped, `<leader>k` on a code line shows its inline values in full in a float (none on the line, or no stopped session: LSP hover); the float `K` / `<leader>k` in Variables / Watches uses too |
| `data_breakpoints.lua` | Break on Value Change: `b` / right-click in Variables / Watches. Delve hardware watchpoints on writes, session only (listed in `<leader>dM`), end with Restart; re-checked on each stop while any exist, so a local that went out of scope is removed instead of moving to another variable. Mute All / Clear Project cover them (applied at the next stop when pressed while running) |
| `stacks.lua` | Call Stack panel (replaces dap-ui's): goroutine and frame rows, `K` / hover on a row, the sessions list (Node), `s` goroutine groups, the 1024-goroutine hint row |
| `goroutine_filter.lua` | Call Stack filter: `f` / `F` in Call Stack set / clear Delve's `goroutineFilters` (plain text = start function); checks Delve's answer (no match, parse error: previous filter kept); title note through `layout.lua` `set_note`, updated on every stop; kept across Restart |
| `pages.lua` | All Items: `p` on a slice, array or map row in Variables / Watches shows every item in a float, 100 per page (`>` / `<`), past the panel's first 64; closes when the program runs. Finds the row with `copy.lua`'s lookup, so it shares that row's upstream internals |
| `tree_keys.lua` | `h` / `l` in Variables, Call Stack, Watches and the Evaluate float, like the Snacks explorer; `zM` (Collapse All) in Variables and Call Stack |
| `values.lua` | How a value reads in a panel row: type only where Delve's value carries it, `len:3, cap:8`, error messages, decimal integers, cut to fit (pure string functions) |
| `variables.lua`, `watches.lua` | Variables and Watches rows, VS Code-style `name = type preview…`, one line each (replace dap-ui's row renderers) |
| `highlights.lua` | Panel colours: dap-ui groups linked to theme roles (names teal, types and files dimmed, runtime frames dimmer), re-applied on `:colorscheme` |
| `scopes.lua` | Variables scope headers (`Locals:`); leaves out a scope with no variables (replaces dap-ui's scopes component) |
| `evaluate.lua` | Evaluate float (`<leader>de`, right-click → Evaluate) in the same row format (replaces dap-ui's hover component) |
| `repl_complete.lua` | REPL completion: blink source fed by the adapter's `completions` request (dap-repl only) |
| `list.lua` | Breakpoint list picker (`<leader>dm` file, `<leader>dM` project), same look as `<leader>xd` |

## How a session looks

1. **Start** (`<leader>dc` or `<leader>dC`): only the bottom tray opens: REPL/output with the
   control bar (Continue/Pause · Step Over · Step Into · Step Out · Restart · Stop).
2. **First stop**: the left sidebar opens: VARIABLES + CALL STACK (goroutines).
   Nothing else moves for the rest of the session.
3. **Watches** join the sidebar only while you have at least one watch
   (`<leader>dW` opens them as a float until then).
4. **Breakpoints list** is never in the layout: `<leader>dp` opens it as a float.
5. **Terminal pane** joins the tray only if the adapter runs the program in a
   terminal (Python, Rust, C/C++ do; Delve sends output to the REPL instead).
6. **Several sessions** (Node runs the program in a child session): a list of
   sessions heads the CALL STACK panel; double-click (or `<CR>` / `o`) one to
   switch to it. With one session (Go always) nothing is added.
7. **End**: panels stay; the bar shows `Run Again · Close  exited (code N)`.
   Click Close (or `<leader>du`) to close everything; `<leader>dT` stops and closes in one go.

Run to Cursor is `<leader>dc` (right-click menu in phase 2).

## Breakpoint signs

JetBrains-style, one shape, colour carries the meaning (icons in `plugins/core.lua`, the
disabled one in `breakpoints.lua`; colours link to diagnostic groups so they follow the theme).
The breakpoint dot and the disabled ring are sized like JetBrains' (about 0.6 of the line
height); the other signs keep the smaller dot:

| Sign | Meaning |
|---|---|
| red dot | breakpoint |
| red ◉ (dot in a ring) | condition (a hit count alone keeps the plain red dot: nvim-dap picks the sign from condition, then log message) |
| yellow dot | log point (doesn't stop) |
| hollow grey dot | disabled (`<leader>db`) or muted (`<leader>dD`) |
| hollow red dot | rejected by the adapter during a session |
| yellow arrow + line highlight | stopped here (LazyVim's) |

## Keys (changed or added vs LazyVim)

| Key | Action |
|---|---|
| `<leader>du` | Toggle debug panels (tray + sidebar) |
| `<leader>dd` | Toggle breakpoint (saved immediately). LazyVim has this on `<leader>db` |
| `<leader>dB` | Clear breakpoints in this file |
| `<leader>dX` | Clear all breakpoints in this project (incl. function breakpoints and Break on Value Change) |
| `<leader>dm` / `dM` | Breakpoint list (current file / project) in a picker with preview; `<CR>` jumps |
| `]r` / `[r` | Next / previous breakpoint across the project, in `<leader>dm`'s order (by file, then line; closed files and disabled breakpoints included). Wraps around; a count skips; `<C-o>` jumps back. From a panel it jumps in the code window |
| `<leader>dn` / `dh` / `dL` | Condition / hit count / log message for the line's breakpoint (float; empty answer clears that field) |
| `<leader>dF` | Toggle function breakpoint by name (saved) |
| `<leader>dC` | Start (pick a config) / continue. LazyVim has this on `<leader>dc` |
| `<leader>dc` | No session: start (pick a config). In a session: Run to Cursor. LazyVim has this on `<leader>dC` |
| `<leader>do` / `dO` | Step over / step out (swapped vs LazyVim) |
| `<leader>dR` / `dt` | Restart / Terminate the top-level session (Node runs the program in a child session) |
| `<leader>dT` | Terminate and close the debug panels (`dt` keeps them open to read the output) |
| `<leader>dl` | Run last: reruns the file you originally debugged (the bar's Run Again does the same) |
| `<leader>dx` | Exception breakpoint filters |
| `<leader>db` | Disable / enable the line's breakpoint (kept as a hollow grey sign, saved; condition/hit/log kept). Also right-click → Disable / Enable Breakpoint. A click or `<leader>dd` on a disabled one removes it |
| `<leader>dD` | Mute / unmute all breakpoints (line, function and Break on Value Change, listed as `(muted)` in `<leader>dM`). Not saved; breakpoints added while muted are active |
| `<leader>dI` | Smart Step Into: pick which call on the line to step into (Python, Node; elsewhere a plain Step Into). Also right-click on the current line |
| `<leader>dg` | Jump to Line (LazyVim's; Python only). Also right-click while stopped |
| `<leader>de` | Evaluate the name under the cursor or the selection (keywords, operators, literals are skipped, as in the right-click menu) |
| `<leader>dv` `dG` `dW` `dp` | Focus Variables / Call Stack / Watches / Breakpoints |
| `<leader>dH` | Show / hide debug details: unreadable `~r0` rows, empty scopes, a channel's runtime fields. Hidden by default; the choice lasts until Neovim restarts |
| `<leader>dr` | Jump to the tray's REPL (opens the tray if closed); again jumps back. LazyVim's `dap.repl.toggle()` opened a second REPL split |

In the REPL: completion from the adapter while typing (blink menu). Delve
has no completion support, so in Go the menu offers words from the REPL
buffer, as before.

In panels: double-click expands, `l` expands (or opens a frame, like
`<CR>`), `h` collapses or jumps to the parent row (Variables, Call Stack,
Watches, Evaluate float), `e` edits a value, a watch or the Evaluate
expression in a floating input (`<CR>` applies, `<Esc>` cancels), `w` (or right-click →
Add to Watches) watches a variable, `y` (or right-click → Copy Value) copies
the full value to the clipboard (Variables, Watches; `v`/`V` then `y` still
yanks panel text), `K` or `<leader>k` shows the row's full value in a float (Variables,
Watches; closes when the cursor moves, `K` twice enters it; a row with no
value, such as `Locals:`, says so), `Y` copies an expression for the row
(Copy as Expression: Delve's `evaluateName`, e.g. `u.Tags[0]`; a watch header
copies its own expression; Variables, Watches), `p` shows every item of a
slice, array or map in a float, 100 per page, `>` / `<` to page, `q` closes
(All Items: the panels stop at 64 items; Variables, Watches), `b` (or right-click →
Break on Value Change) stops the program the next time that value is written,
`b` again removes it (data breakpoint, Go / Delve; Variables, Watches; see
`data_breakpoints.lua`), `zM` folds everything but the
top level (Variables: Locals / Globals stay open; Call Stack: the stopped
goroutine stays open), `o` opens a frame,
`t` toggles runtime-internal frames (Call Stack) or enables/disables (Breakpoints),
`f` / `F` filter / unfilter goroutines in Call Stack (Go; Delve does the filtering,
`goroutine_filter.lua`, MAINTENANCE.md §3), `s` groups goroutines by function in Call
Stack (`net/http.(*conn).serve  ×912`; automatic above 50 goroutines, `s` switches it
for the session; Go only, `stacks.lua`). When Delve cuts the list at 1024 goroutines,
a dim row on top of Call Stack says so.
In Call Stack, `K`, `<leader>k` or resting the mouse on a frame / goroutine row shows its
full function name and `file:line` (the row cuts them); the float closes when
the cursor or mouse leaves the row. `y` (or right-click → Copy Stack) copies the stopped thread's
frames as text; right-click → Reset Frame re-runs the current frame (Node only;
double-click a frame first to reset another one).

Two kinds of "disabled": `t` in the Breakpoints panel is dap-ui's own,
kept only in memory (no sign, lost on restart); `<leader>db` / right-click is
ours (grey sign, saved, listed as "disabled" in `<leader>dm`), and those do
not appear in the Breakpoints panel.

## How values and goroutines read

One line per variable, VS Code-style, in Variables, Watches, the Evaluate
float and mouse hover (`values.lua`, `variables.lua`, `watches.lua`,
`evaluate.lua`, `hover.lua`):

```
 ▸ jobs = chan main.Order len:3, cap:8
 ▸ srv = *main.Server {mu: sync.Mutex {_: sync.noCopy {}, mu: in…
 ▸ orders = []main.Order len:3, cap:3 [{ID: 1, Status: "new", …
 ▸ err = error(*errors.errorString) "order rejected: bad status"
   i = 3
```

- The type shows only where Delve's value carries it (compound values, nil
  pointers, interfaces), dimmed; scalars and strings read `i = 3` as in VS
  Code. Unsigned integers lose Delve's ` = 0x…`; `time.Time` shows its
  readable form.
- Slices and channels show `len:N, cap:M`; an error shows its message.
- A struct, map or pointer shows a preview of its fields, cut with `…`:
  expand for the rest. A long interface type keeps its concrete type
  (`*context.timerCtx`).
- Colours (`highlights.lua`) are links to theme roles: names in the field
  teal, types dimmed, strings and numbers in their syntax colours.
- Until 2026-12-15 rows were GoLand-style `name = {type} value` with a cut
  struct shown as `{…}`.
- Every row is cut to the panel width with `…`. Double-click (or `<CR>`) on a
  cut value that has no children opens the whole value in a float.
- A pointer or interface expands straight to its fields (Delve's unnamed /
  `data` level is skipped).
- Other adapters (js-debug, debugpy, netcoredbg) get the same one-line rows;
  their values pass through unchanged apart from the cut.
- Mouse hover shows the whole value (the tooltip wraps); the Evaluate float is
  as wide as 90% of the screen and expands like Variables.
- A value that changed since the previous stop is highlighted until the next
  stop (GoLand), also after you expand a row in between.

Checked against Delve's own data by the e2e scenario `go/display-correctness`:
every row's type and value must come from what Delve sent (nothing invented,
nothing contradicted), and every variable must be shown except the hidden
details below. It fails, for example, if a channel's len and cap are swapped.

Hidden until `<leader>dH` (details nobody reads while debugging; GoLand has a
"Show unreadable variables" setting for the first):

- rows Delve can't read, e.g. `~r0 = (unreadable could not find loclist …)`,
  the unnamed return value before the function returns
- scopes with no variables (Delve sends an empty `Globals (package main)`)
- a channel's runtime bookkeeping: `elemsize`, `elemtype`, `sendx`, `recvx`,
  `lock`, `timer`, `bubble`. An expanded channel keeps `qcount` (len),
  `dataqsiz` (cap), `closed`, `buf`, `recvq`, `sendq`, and a dim line says
  how many fields are hidden. `p ch.elemtype` in the REPL reads any of them.

Call Stack lists every goroutine, runtime ones included (`hideSystemGoroutines =
false`, VS Code's default), as `Goroutine 7  main.worker`, pprof labels after
the function, and a VS Code status at the right edge: `PAUSED`, and for the
stopped goroutine `PAUSED ON BREAKPOINT` / `STEP` / `PANIC` (just the reason
when the panel is narrow). The stopped goroutine is listed first, marked `●`
and expanded; the rest follow by id, collapsed, and fetch no frames until
opened. Frames sit in columns (function, file, line), each cut with `…` so no
row wraps; runtime frames are dimmed, and `t` on a goroutine hides or shows
them. Delve's `*` (selected) and `(Thread N)` (was on an OS thread) are dropped.

A Go panic (or fatal error) notifies its message, e.g. `panic: assignment to
entry in nil map`, and the editor stops on your line that panicked instead of
Go's `runtime/panic.go` (`delve.lua`). Its runtime frames are dimmed in
Call Stack; `t` hides them.

Inline values in the code (nvim-dap-virtual-text, `plugins/ui.lua`) follow
GoLand too: `name: value` after the end of the line, cleaned the same way and
capped at 60 characters, so the code never shifts while you step. On a line
longer than the window the value sits past the right edge; the panel and hover
still show it, and `<leader>k` on the line shows every value there in full in a float
(`inline.lua`; on a line without inline values, or with no stopped session,
`<leader>k` is the LSP hover as usual; `K` in code is always the LSP hover). They use the warm `comment.neutral` grey from the
palette (`highlights.lua`), not `Comment`.

## Languages

| Language | Adapter (installed by) | Start | Tests |
|---|---|---|---|
| Go | Delve (LazyVim `lang.go`) | `<leader>dC` → Debug / Debug Package / Attach / Attach to remote dlv (host:port) | right-click Debug Test, `<leader>td` |
| Node / JS / TS | js-debug (LazyVim `lang.typescript`) | `<leader>dC` → npm script… (e.g. `dev`), Launch file (scripts; TS via `tsx`, `npm i -g tsx`), Attach, Attach to port 9229 | vitest + jest via neotest: right-click Debug Test, `<leader>td` |
| Python | debugpy (LazyVim `lang.python`; interpreter from `<leader>cv` venv, else ./venv / ./.venv) | `<leader>dC` → file, file:args, Module… (`uvicorn main:app`, `flask run`), Django: runserver, attach | pytest via neotest: right-click Debug Test, `<leader>td`; `<leader>dPt` / `dPc` method / class |
| C# / .NET | netcoredbg bundled with easy-dotnet's server (`dotnet tool install -g EasyDotnet`, done on first use) | `<leader>dC` → Debug startup project, Debug project… (pick project + launch profile), Attach to .NET process… | xUnit / NUnit / MSTest: right-click Debug Test, `<leader>td` (easy-dotnet's in-file test keys) |

Each language lives in its own file; shared code (panels, bar, menu, hover,
breakpoints) has no language-specific branches except two lookup tables
that only map to that language's file: the menu's Debug Test table (by
filetype) and controls.lua's Restart / Run Again table (by adapter type, C#
only, because its sessions attach to a one-off debug server).

Stop on an attached Go process detaches and leaves it running, as GoLand / VS
Code do ("Detached: process N keeps running"); Run Again re-attaches to it.
Stop on a remote dlv server (local headless or Docker, MAINTENANCE.md §2) first
clears this session's breakpoints on the server and resumes the program, then
detaches; the dlv server stays up for the next attach (needs `--accept-multiclient`).
Node's js-debug detaches by itself. Other languages keep nvim-dap's default
Stop. Launch sessions always end the program.

Per-project settings (args, env, a `.env` file via `envFile`, a different entry point): `.vscode/launch.json`, see MAINTENANCE.md §2.

## Goroutine list freshness

nvim-dap only refetches the thread list when the adapter sends `thread`
events, and Delve never does. `plugins/core.lua` marks it stale before every
stop and refetches on Delve's `invalidated` event, so new goroutines appear
and `dlv config hideSystemGoroutines true` takes effect immediately.

## Breakpoint persistence

Saved to `stdpath("data")/debugging/breakpoints/<cwd>.json` on every
breakpoint key, on buffer unload, at session start and on exit. Restored when
a file is opened. Opening a file that has saved breakpoints loads nvim-dap at
that moment (its signs must exist); files without breakpoints cost one table
lookup.

## Upstream internals we depend on (check after plugin updates)

These use plugin internals, not public APIs. nvim-dap and nvim-dap-ui are
`pin = true` (plugins/core.lua, plugins/ui.lua), so `:Lazy update` never moves
them; nothing here changes until you unpin one on purpose. After updating nvim-dap or
nvim-dap-ui, run one Go debug session and check each item (easy-dotnet and neotest are not
pinned; check their rows after `:Lazy update`):

| File | Internal used | Check | Rollback |
|---|---|---|---|
| `stacks.lua` + `plugins/ui.lua` | replaces `dapui.components.threads` | Call Stack shows every goroutine with a status, frames in columns, click/za collapses | delete the `package.loaded[...]` line in `plugins/ui.lua` |
| `variables.lua` + `plugins/ui.lua` | replaces `dapui.components.variables` (based on upstream at the pinned commit) | Variables shows `name = type preview…` rows; expand a struct and a pointer; `e` edits; `w` adds a watch; the e2e scenario `go/panel-rows` | delete the `dapui.components.variables` line in `plugins/ui.lua` |
| `scopes.lua` + `plugins/ui.lua` | replaces `dapui.components.scopes` (based on upstream at the pinned commit) | Variables shows `Locals:` and its rows; a click on the header folds it; `go/panel-details` | delete the `dapui.components.scopes` line in `plugins/ui.lua` (empty scope headers come back) |
| `evaluate.lua` + `plugins/ui.lua` | replaces `dapui.components.hover` (the Evaluate float behind `dapui.eval`) | `<leader>de` on a struct shows `name = type preview…`, `<CR>` expands, `e` edits; `go/panel-details` | delete the `dapui.components.hover` line in `plugins/ui.lua` |
| `delve.lua` (panic stop) | nvim-dap `session:_frame_set` (internal; dap-ui uses it to open a frame from Call Stack) | debug the e2e fixture with argument `panic`: the editor stops on `main.go:58` and the message is notified; `go/panic-exception-stop` | delete the two `debugging_panic` listeners in `plugins/core.lua` (stops in runtime/panic.go again, no message) |
| `watches.lua` + `plugins/ui.lua` | replaces `dapui.components.watches` (based on upstream at the pinned commit) | add a watch (`<leader>dW`, `i`), expand, edit (`e`), remove (`d`); `go/panel-rows` | delete the `dapui.components.watches` line in `plugins/ui.lua` |
| `controls.lua` | replaces `dapui.controls.controls` | bar shows 6 buttons; after exit shows Run Again + exit code; after Close -> Run Again the first stop shows Continue (not Pause) | remove `require("dapui.controls").controls = M.render` |
| `plugins/core.lua` | nvim-dap `session.dirty`, `session:update_threads` | `dlv config hideSystemGoroutines true` updates Call Stack at once | delete the two `debugging_threads` listeners |
| `layout.lua` | dap-ui `require("dapui.windows").layouts[i]:is_open()` (no public "is this layout open") | first stop opens the sidebar once; first watch swaps in the Watches variant; `<leader>du` toggles | none short of rewriting the open/close logic; if it breaks, panels may open twice or not swap |
| `layout.lua` (`drop_float_close_keys`) | dap-ui maps its float close keys on the panel buffer with rhs `<Cmd>q<CR>` (`windows/init.lua` `open_float`) and never removes them | `<leader>dW` (Watches float), add a watch, then `<Esc>` in the sidebar's Watches panel: the panel stays; `go/panel-edit-and-width` | delete the `drop_float_close_keys` call (then `<Esc>` / `q` close a sidebar panel that was once a float) |
| `variables.lua` (`e` refresh) | dap-ui's `scopes` listeners redraw Variables / Watches / Call Stack on a `scopes` response, except for requests its own client sent (`request_seqs` in `dapui/client/init.lua`), so the refresh goes through nvim-dap's `session:request` | `e` on a struct field, enter a new value: the row, the parent's preview and a watch on it show the new value; `go/panel-edit-and-width` | replace the `session:request("scopes", …)` block with `send_ready()` (the panel then shows the old value until the next stop) |
| `layout.lua` (`refit`), `variables.lua` (`drawn_width`) | dap-ui's public `update_render` re-renders every panel | narrow the sidebar (`:vertical resize 36` in Call Stack): rows re-fit within ~0.1 s; `go/panel-edit-and-width` | delete the two `refit(...)` calls (rows then keep their old width until the next stop) |
| `menu.lua`, `hover.lua` | nvim-dap `session.stopped_thread_id`, `session.current_frame` (fields, not functions; nvim-dap's own `run_to_cursor` uses the first) | right-click while stopped shows Run to Cursor; hovering a variable shows its value | hover: delete the `package.loaded["dap"]` block in `config/mouse-hover.lua`; menu: remove `require("debugging.menu").setup()` in `plugins/core.lua` |
| `plugins/testing.lua` (`discover` consumer, `<leader>tD`) | neotest `Client._adapters`, `Client:_update_positions` (no public "discover now"; checked on neotest 27bf921). neotest is NOT pinned: `:Lazy update` can move it | after updating neotest, press `<leader>tD` in a Go project: fidget shows "N tests in M files". If an update renamed them it says "needs updating" and does nothing; the rest of neotest still works | delete the `discover` consumer and the `<leader>tD` key in `plugins/testing.lua` |
| `testing/coverage.lua` (`<leader>tcf` / `tca`) | nvim-coverage `require("coverage.signs").is_enabled()` (no public "are signs shown"), used only to repaint a covered file opened after a coverage run. nvim-coverage is NOT pinned | after a coverage run, open a covered source file that was not open: its gutter shows coverage. If an update renamed it, the pcall turns the repaint into a no-op (the rest still works) | delete the `TestingCoverage` autocmd in `testing/coverage.lua` (files opened later then show no coverage until the next run) |
| `testing/adapters.lua` (`known_roots` consumer) | wraps neotest's internal `AdapterGroup:adapters_matching_open_bufs` (via the metatable of `require("neotest.adapters")()`) so open test files under an already registered root are not registered again. Checked on neotest 27bf921 | after updating neotest: open a Go test, run it, open a file in another folder (e.g. `docs/…`), `<leader>ts`: one `neotest-golang` tree. If the name changed nothing is wrapped and a duplicate tree can come back | delete the `known_roots` consumer in `plugins/testing.lua` and `testing/adapters.lua` |
| `testing/marks.lua` (`<leader>tx`) | neotest `config.status.virtual_text` (read on every redraw; no public "hide marks") and the autocmd group name `neotest.Client` (show replays its BufEnter). Checked on neotest 27bf921 | after updating neotest: run a test, `<leader>tx` hides the ✓/✗ marks, `<leader>tx` again shows them without a rerun | delete the `marks` consumer and the `<leader>tx` key in `plugins/testing.lua` |
| `plugins/testing.lua` (`ui` consumer, `q` in `<leader>to` raw panel) | neotest's raw output panel buffer name `Neotest Output Panel` (to give a recreated panel buffer its filetype back) | open the raw panel (`P` in Test Results), `q`, run again, open it, `q` closes it again | delete the `BufWinEnter` autocmd in the `ui` consumer (`q` then works only the first time) |
| `tree_keys.lua` | dap-ui's panel keymaps carry the action name as `desc` (`util.apply_mapping`), so `"expand"` finds the row's expand action; rows start with the `config.icons` fold icon or a blank slot | in Variables `l` on a struct expands it, `h` on a field jumps to it, `h` again folds it; `go/panel-tree-keys` | delete `require("debugging.tree_keys").setup()` in `plugins/ui.lua` (h/l move the cursor again) |
| `copy.lua` | dap-ui's rendering: highlight groups `DapUIVariable` / `DapUIScope` / `DapUIWatchesValue` / `DapUIWatchesError` / `DapUIDecoration` and `dapui.render.canvas`.namespace, to tell which variable a row shows | `y` on a nested variable in Variables and on a watch copies its value | delete `require("debugging.copy").setup()` in `plugins/ui.lua` (if it breaks, `y` only says "Nothing to copy here") |
| `stacks.lua` (sessions list), `breakpoints.lua` (`each_session`) | nvim-dap `session.children` (undocumented field; `dap.sessions()` returns top-level sessions only; nvim-dap's own breakpoint commands walk it too) | Node: Call Stack lists the parent and child session; double-click switches | the list is drawn only with 2+ sessions; delete `render_sessions(canvas)` in `stacks.lua` |
| `plugins/csharp.lua` | wraps easy-dotnet `terminal.tabline.destroy` (it deletes the global `<LeftMouse>` / `<2-LeftMouse>` maps) | after `:Dotnet run` and closing its panel, a gutter click in a Go file still toggles a breakpoint | delete the `tabline.destroy` block (gutter clicks then stop working after that panel closes, until restart) |

## Known limits

See "Known Ceiling" in `todos/languages/nvim-dap-webstorm-parity-and-enhancements.md`
and §7 of the plan. In short: no deferred-call view, no set-next-statement,
no single-click tree expansion, no draggable panels.

- Run to Cursor (nvim-dap) clears all breakpoints until the next stop, then puts them back. Saving is paused in that window (breakpoints.lua), so quitting or closing a buffer then can't persist the cleared state.
- Copy Value: netcoredbg (C#) has no clipboard context, so it copies the value as the panel shows it (long strings may be shortened by the adapter).
- REPL completion: none from Delve (Go); buffer words remain.
- Smart Step Into: Python, Node only (Delve's DAP server lacks it, though GoLand has it; netcoredbg too). Reset Frame: Node only. Jump to Line: Python only. Menu entries for them appear only where supported.
- Hover shows a one-line value; nested values are expanded with right-click → Evaluate.


Trade-offs accepted with `h`/`l` and the Call Stack float (2026-12-15, PR #135):

- `h` / `l` no longer move the cursor left / right in Variables, Call Stack, Watches and the Evaluate float. `w`, `b`, `0`, `$` still do.
- `h` finds the parent by reading the fold icon at the start of each row (`tree_keys.lua`). If a dap-ui update changes the row layout, `h` can jump to the wrong row; nothing else breaks. `go/panel-tree-keys` in `scripts/e2e/suite_go.py` catches it.
- `l` on a row with nothing to expand shows dap-ui's "No expand action for current line", the same as `<CR>`.
- The mouse-hover float in Call Stack opens below the pointer and can cover a few rows until the mouse moves off the row.
- The Watches hint says `d del` (not `d remove`) so `h/l fold` fits the 46-column sidebar.
