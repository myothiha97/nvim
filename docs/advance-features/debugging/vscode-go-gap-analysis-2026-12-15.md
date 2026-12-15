# Go debugger: gaps vs VS Code (research, 2026-12-15)

Goal (Myo, 2026-12-15): make the Go debugger fully functional and its UI as close to
VS Code's as Neovim allows, starting with the goroutine / Call Stack panel. Language order
after Go: Node, Rust, Python, C#.

This file is research and a gap list, not a plan. Decisions per gap come next, after Myo's
VS Code screenshots.

## Sources and how sure each part is

| Source | What it gave | Certainty |
|---|---|---|
| Delve 1.27.2 source, `service/dap/server.go` (module cache) | the DAP capabilities Delve really sends | exact |
| vscode-go 0.58.0 `package.json` (installed in `~/.vscode/extensions`) | Go debug commands, menus, launch.json attributes | exact |
| Cursor's bundled VS Code `nls.messages.json` | every debug UI label (menus, views, actions) | exact labels, no layout |
| nvim-dap / nvim-dap-ui source at the pinned commits | what the client actually requests and renders | exact |
| code.visualstudio.com debugging docs, vscode-go `docs/debugging.md`, release notes 1.145 to 1.150 | behaviour, keys, launch options | docs |
| GitHub READMEs: nvim-dap, nvim-dap-ui, nvim-dap-view, nvim-dap-virtual-text, nvim-dap-disasm | ecosystem features and activity | docs |

**Not verified: VS Code's visual layout** (row spacing, where the stop reason sits, how
greyed frames look). The labels exist; how they are drawn needs Myo's screenshots.

## Versions (2026-12-15)

| Plugin | Pinned | Upstream | Notes |
|---|---|---|---|
| nvim-dap | `cfa2d58` 2026-09-11 | `844fb68` 2026-12-10 | 2 commits behind, both test/version bumps. Last tag 0.10.0 |
| nvim-dap-ui | `cc9dd33` 2026-07-14 | same | slow: last release v4.0.0 (2024-03), 106 open issues. 2026 adds: wrap element text, scope "send to watches" |
| nvim-dap-go | `b442115` 2025-07-11 | same | static; `${file}` launch bug fixed in our `delve.lua` (PR #132) |
| nvim-dap-virtual-text | `fbdb48c` 2025-05-25 | same | static |
| nvim-dap-view (not installed) | | 1.4.0, 2026-12-08 | very active alternative to dap-ui, see the end |
| Delve | 1.27.2 (mason) | | |

## What Delve 1.27.2 supports, and whether Neovim uses it

| DAP capability | Delve | nvim-dap / dap-ui | Our config |
|---|---|---|---|
| conditional, hit-count, log breakpoints | yes | yes | yes (`dn` `dh` `dL`) |
| function breakpoints | yes | API only | yes (`dF`, saved) |
| exception filters: Unrecovered Panics, Fatal Throws (both default on) | yes | yes | yes (`dx`) |
| exceptionInfo (panic message) | yes | diagnostic only | yes (notify + jump to user frame) |
| setVariable | yes | yes | yes (`e`) |
| clipboard context (full value) | yes | yes | yes (`y`) |
| delayed stack loading (frames in pages) | yes | **no** (fetches all, capped by `stackTraceDepth` 100) | no |
| variables paging (start/count) | yes (`maybeLoadResliced`) | **no** | no: only the first 64 items of a slice/map are reachable |
| data breakpoints (watchpoints) | yes on darwin/linux arm64/amd64 | **no UI** (type stubs only) | no |
| readMemory / writeMemory | yes | **no UI** | no |
| disassemble, instruction breakpoints | yes | **no UI** (nvim-dap-disasm plugin exists) | no |
| restart | yes (since 1.25.1) | yes | yes |
| stepping granularity (instruction) | yes | yes | not exposed |
| stepInTargets, gotoTargets, restartFrame | **no** | yes | menu hides them for Go (correct) |
| completions | **no** | yes | buffer words only |
| loadedSources, setExpression, terminate, cancel, stepBack | **no** (stepBack only with rr) | | |
| per-goroutine pause/continue | **no** (Go issues 25578, 31132) | | |

## Gap list

Status: **Gap** = VS Code has it, we don't. **Partial** = we have a weaker form.
**Done** = at VS Code level or better. **Blocked** = Delve or Neovim can't do it.
Effort is a rough guess: S (< 1 h), M (1 to 3 h), L (a session or more).

### 1. Call Stack / goroutines (priority)

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 1.1 | Stopped goroutine row shows the stop reason ("Paused on breakpoint", "Paused on exception", "Paused on step") | stopped goroutine listed first and highlighted, no reason | Gap | S |
| 1.2 | Runtime frames greyed and folded in place into one "Show N More Stack Frames" row per run, expandable one group at a time | `t` hides or shows all runtime frames at once, for the whole panel | Gap | M |
| 1.3 | "Load More Stack Frames" row; frames load in pages (`supportsDelayedStackTraceLoading`) | all frames fetched at once, cut at 100; frames past 100 unreachable | Gap | M |
| 1.4 | Frames of other goroutines load only when that goroutine is expanded | to measure: how dap-ui fetches with hundreds of goroutines (cost and freshness) | To check | S |
| 1.5 | Session is the top-level row (config name + state) | session list only with several sessions | Partial (by choice) | S |
| 1.6 | Context menu "Go: Toggle Hide System Goroutines" | REPL `dlv config hideSystemGoroutines false` only | Gap | S |
| 1.7 | Type-to-filter in the tree (find widget) | none; panel has no goroutine filter | Gap | M |
| 1.8 | "Collapse Stack Frames" (collapse all) | none | Gap | S |
| 1.9 | Navigate Up / Down / Top / Bottom of Call Stack (commands, keys) | nvim-dap `up`/`down` exist, not mapped in our keys | Gap | S |
| 1.10 | Frame row: function, file and line (dim, right side) | to compare against screenshot | To check | S |
| 1.11 | Focused frame that is not the top one gets its own editor decoration (different colour than the stopped line) | to check | To check | S |
| 1.12 | Copy Call Stack | `y` / right-click, stopped goroutine only | Done | |
| 1.13 | pprof labels as goroutine names | yes (`showPprofLabels = {"*"}`) | Done | |
| 1.14 | Goroutine state, "created by", wait reason | not in VS Code either (Delve's DAP doesn't send them; GoLand gets them over JSON-RPC) | Blocked (same as VS Code) | |
| 1.15 | Per-goroutine pause / continue / step | not in VS Code either | Blocked | |
| 1.16 | Restart Frame | Delve has no `restartFrame` | Blocked | |

### 2. Variables

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 2.1 | Large slice / map / array paged in chunks ("Load more", `maxArrayValues` 64) | only the first 64 items; no way to reach item 65+ in the panel | Gap (real bug for big data) | M |
| 2.2 | Filter Variables by name or value (Ctrl+Alt+F) | none | Gap | M |
| 2.3 | "Break on Value Change" (data breakpoint, hexagon sign, listed in Breakpoints) | none | Gap, Delve supports it | L |
| 2.4 | "View Binary Data" (memory / hex view, read + write) | none | Gap, Delve supports it | L |
| 2.5 | Copy as Expression (`srv.orders[2].ID`) | Copy Value only | Gap | S |
| 2.6 | "Go: Open in new Document" (value with `\r\n\t` shown) | double-click a cut value opens a float | Partial | S |
| 2.7 | Registers scope (`showRegisters`) | option not set | Gap (trivial, low value) | S |
| 2.8 | Read-only / deprecated rows dimmed or struck through (presentationHint) | not styled | Gap, low value for Go | S |
| 2.9 | Set Value, Add to Watch, Copy Value, changed-value highlight, shadowed `(x)` names | yes | Done | |
| 2.10 | Hover: expandable tree | one-line hover + Evaluate float (`de`) | Blocked in tooltip, covered by float | |

### 3. Watch

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 3.1 | Watch section always in the Run view, add with "+", edit an expression in place, Remove All | watches join the sidebar only once one exists; `dW` float before that | Partial (by choice) | to compare |
| 3.2 | Watches evaluated while not stopped show "not available" | to check | To check | S |

### 4. Breakpoints

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 4.1 | One Breakpoints view: checkboxes, file grouping (tree mode), pencil to edit, exception filters section, "+" function breakpoint, Toggle Activate, Enable All / Disable All / Remove All | float list + picker; two kinds of "disabled" (dap-ui's in-memory `t` and ours saved `db`); ours don't show in the panel | Partial, inconsistent | M |
| 4.2 | Triggered breakpoint ("Wait for Breakpoint": stays off until another one is hit) | none (client-side feature, buildable on nvim-dap) | Gap | M |
| 4.3 | Inline / column breakpoint (Shift+F9), for several calls or closures on one line | none (nvim-dap breakpoints are per line) | Gap, low value | L |
| 4.4 | Unverified breakpoint: hollow grey, hover shows why | hollow red "rejected" sign, no reason shown | Partial | S |
| 4.5 | Go to Next / Previous Breakpoint | picker (`dm`) only | Gap | S |
| 4.6 | Breakpoints in the scrollbar (overview ruler) | none | Gap, low | S |
| 4.7 | Data breakpoints and instruction breakpoints in the list | none | Gap (with 2.3 / 6.1) | |
| 4.8 | Conditional, hit count, logpoint, function breakpoints, persistence | yes, and ours persist across restarts | Done (better on persistence) | |

### 5. Editor

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 5.1 | Exception widget: a peek box under the panicking line with the panic message | notify + jump to the user frame | Partial | M |
| 5.2 | "debug test" CodeLens above each `func Test…` | right-click Debug Test, `<leader>td` | Partial (no lens) | M |
| 5.3 | Run to Cursor | `<leader>dC` (clears breakpoints until the stop, see README) | Done, with a caveat | |
| 5.4 | Jump to Cursor (set next statement), Step Into Target | Delve has no gotoTargets / stepInTargets | Blocked | |
| 5.5 | Inline values | GoLand style at end of line | Done | |
| 5.6 | Debug: Show Hover from the keyboard | `<leader>de` | Done | |
| 5.7 | F-keys: F5 continue, F9 breakpoint, F10 over, F11 into, Shift+F11 out, Shift+F5 stop, Cmd+Shift+F5 restart | leader keys only (F-key layer was phase 5, never built) | Gap (keymap change) | S |

### 6. Disassembly and memory

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 6.1 | Disassembly view, instruction stepping, instruction breakpoints | none; nvim-dap-disasm plugin exists (integrates with dap-ui) | Gap, low value for daily Go | M |
| 6.2 | Memory view (see 2.4) | none | Gap | L |

### 7. Debug Console (REPL)

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 7.1 | Filter and Find in the console | none | Gap | M |
| 7.2 | Expandable results, multiline input, history | nvim-dap REPL has all three | Done | |
| 7.3 | Completion | Delve sends none (VS Code has none either for Go) | Blocked | |
| 7.4 | `dlv help`, `dlv config`, `dlv sources`, `call f()` | same Delve commands work in our REPL | Done | |

### 8. Launch, sessions, toolbar

| # | VS Code (Go) | Ours today | Status | Effort |
|---|---|---|---|---|
| 8.1 | `envFile` (`.env` loaded before launch; the vscode-go client reads it, Delve doesn't) | not supported by nvim-dap-go | Gap (common in Go backends) | S |
| 8.2 | Attach: Stop asks Disconnect or Terminate, default Disconnect | Stop terminates attached processes too (README) | Gap: can kill a running server | S |
| 8.3 | `preLaunchTask` / `postDebugTask` | none (overseer.nvim can provide it) | Gap | M |
| 8.4 | Compound configs (several sessions at once, `stopAll`) | none | Gap, low | M |
| 8.5 | `serverReadyAction` (open URL when the server prints it) | none | Gap, low | S |
| 8.6 | `console: integratedTerminal` (stdin for the program) | Delve output goes to the REPL; no stdin | Gap (only for interactive CLIs) | M |
| 8.7 | Debug state in the status bar | none (`dap.status()` exists) | Gap | S |
| 8.8 | Toolbar: floating or docked, session dropdown | control bar in the tray, session list in Call Stack | Done | |
| 8.9 | launch.json with inputs, OS sections | nvim-dap reads it | Done | |
| 8.10 | Debug Subtest / table-test row at cursor | `<leader>td` (neotest) debugs one row | Done (better) | |
| 8.11 | "Add to Chat": send a session snapshot (stack, variables, watches, console) to the AI chat (VS Code 1.150) | none; CodeCompanion could take the same snapshot | Gap, optional | M |

### 9. Blocked for everyone (no action)

Goroutine state / created-by / wait reason, per-goroutine run control, set next statement,
step into target, restart frame, Go REPL completion: Delve's DAP server doesn't offer them,
so VS Code lacks them too.

## Note on nvim-dap-view

nvim-dap-view (igorlfs) is the active alternative to dap-ui: 1.4.0 on 2026-12-08, monthly
releases, one window with winbar tabs (watches, scopes, exceptions, breakpoints, threads,
REPL, console, sessions, disassembly), thread filter, conditional exception breakpoints,
editable breakpoint conditions. Not a reason to switch: our layer replaces most dap-ui
components already (Call Stack, Variables, Watches, scopes, hover, controls), and a switch
would redo that work. It is a source of ideas, for example its thread filter (1.7).

## Screenshots wanted from VS Code (Go)

1. Call Stack while stopped at a breakpoint in a program with several goroutines: the
   stopped goroutine, one other goroutine expanded, a "Show N More Stack Frames" row.
2. Same, after a panic (stop reason row + the exception widget in the editor).
3. Variables with a struct, a pointer, a slice of more than 100 items expanded (the paging
   rows), a map, an error.
4. Right-click menus: a variable, a goroutine, a stack frame, the Breakpoints view.
5. Breakpoints view with a condition, a logpoint, a function breakpoint, a disabled one,
   and the exception filters.
6. Watch with one valid and one invalid expression.
7. Debug toolbar and the status bar while stopped.
