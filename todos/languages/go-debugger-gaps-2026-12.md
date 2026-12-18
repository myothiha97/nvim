# Go debugger: close gaps 1–5, 7, 8 (handoff, 2026-12-16)

Status: DONE 2026-12-17. Gap 3 envFile (#140, #142), gap 2 detach on Stop (#143),
gap 4 keys (#144), gap 1 All Items `p` (#145), gaps 5 remote / Docker attach, 7 Break
on Value Change `b`, 8 Call Stack filter `f` / `F` (one PR, one commit each). Gap 6
(core dumps) stays deferred. The plan below is kept as the record.

Written at the end of the session that shipped PR #138 (`K` float for inline /
Variables / Watches values, neutral grey inline values).

Background: `docs/advance-features/debugging/vscode-go-gap-analysis-2026-12-15.md`
(the full VS Code gap list). Audit result on 2026-12-16: for daily Go use the debugger
covers roughly 85–90% of VS Code / GoLand; by feature count about 50%. Gaps 1–4 close
most of the daily-use rest.

## Gate (Myo, 2026-12-16): no regressions, or no merge

Every feature must, before commit:

1. **Be contained:** active only in Go/Delve sessions or behind its own new key. No
   change to shared paths (other languages, non-debug Neovim) unless that is the
   feature, and then named to Myo first.
2. **Stay off hot paths:** nothing per keystroke / cursor move / redraw. Startup
   measured against `main` (`scripts/e2e/startup.py 15`).
3. **Be reversible:** one line or flag turns it off (add it to `lua/debugging/MAINTENANCE.md` §8).
4. **Be proven:** full `suite_go.py` + `suite_node_py.py` on the branch AND on `main`
   (control); identical results except the new checks. Every new check also fails on
   a deliberately broken version (negative control). Any difference blocks the commit.
5. **Name behaviour changes first:** anything that changes current behaviour is told to
   Myo before it is written.

One branch + PR per feature, or one PR with one commit per feature. Worktree from
`origin/main`, test config via `NVIM_APPNAME` (see "Test setup").

## Decisions already made

- **Gap 2, Stop on an attached process: always detach, GoLand style** (Myo,
  2026-12-16). No prompt. Launch sessions keep terminating as now. Node already detaches.
- **Gap 4 keys:** `<leader>dk` / `<leader>dj` (frame up / down) ALREADY EXIST (LazyVim
  `dap.core`); nothing to do there. Next / prev breakpoint needs free keys: NOT
  `]b`/`[b` (buffers), NOT `]B`/`[B` (bufferline move), NOT `]p`/`[p` (native: paste
  with indent). Probe candidates against native Vim, LazyVim and this config, then ask
  Myo. Collapse all: `zM` in Call Stack / Variables (Vim convention, aerial uses it
  too). Copy as Expression: `Y` in Variables / Watches (next to `y` Copy Value).
- **Order (Myo, 2026-12-16), by value for real Go work:**
  1. **Gap 3 `envFile`** first: ledgerflow (`~/Desktop/projects/ledgerflow`) reads
     `DATABASE_URL` / `PORT` / `APP_ENV` with `os.Getenv` and only the Makefile loads
     `.env` (`-include .env`), so every Delve launch of that server starts without
     them and `config.Load()` fails.
  2. **Gap 2** detach on Stop (safety).
  3. **Gap 4** keys.
  4. **Gap 1** big slices, as option C (separate viewer; Myo chose it over deferring).
     Low frequency (a few times a month at most); workarounds until then: Watch /
     Evaluate `rows[100]` or `rows[64:128]`, or a conditional breakpoint in the loop.
  5. **Gap 5** remote / Docker attach (ledgerflow has `docker-compose.yml`).
  6. **Gap 7** data breakpoints (Myo, 2026-12-16: included for its value when a
     "who mutated this?" bug hits).
  7. **Gap 8** Call Stack filter, Delve-side (see "Gap 8 plan").
- **Gap 6 core dumps: DEFERRED** (Myo, 2026-12-16). Very low value: panics are logged
  by the recovery middleware, hangs use SIGQUIT / pprof, Delve reads no macOS cores.
- **Variables filter: SKIPPED** (Myo, 2026-12-16). Few locals per frame; `/` search
  already jumps to a name.

## Gaps, with what was verified in Delve 1.27.2's source

Source: `~/go/pkg/mod/github.com/go-delve/delve@v1.27.2/service/dap/server.go`.

| # | Gap | Verified | Plan | Effort incl. E2E |
|---|---|---|---|---|
| 1 | Slices / maps over 64 items unreachable in Variables | `onVariablesRequest`: `filter = "indexed"` + `start` / `count` -> `maybeLoadResliced`; children carry `indexedVariables` | **Option C (Myo, 2026-12-16): a separate "all items" viewer, no change to the panels.** See "Gap 1 plan" below | ~2 h |
| 2 | Stop kills an attached process | `onDisconnectRequest`: an attached process (`AttachPid != 0`) is killed only with `terminateDebuggee = true`; Delve starts with `SupportTerminateDebuggee = false` | In `controls.lua` stop: for Go attach sessions (`config.request == "attach"`) send `disconnect { terminateDebuggee = false }` instead of nvim-dap's terminate path. Update the README line "Stop ends the debuggee for attached processes too" | ~30 min |
| 3 | No `envFile` | vscode-go reads it client-side; Delve doesn't | `delve.lua` `on_config`: read `envFile` (string or list, `${workspaceFolder}` expanded), parse `KEY=VALUE` / `export`, quotes, `#` comments; merge under `env` (launch.json `env` wins). Only when `envFile` is set | ~45 min |
| 4 | Keys | see Decisions | next/prev breakpoint (keys to agree), `zM` collapse all, `Y` Copy as Expression (`evaluateName`, fall back to the row path from `copy.lua`) | ~1 h |
| 5 | Remote / Docker attach to a headless dlv | `case "remote"` in attach; `substitutePath` supported (client<->server rules) | New `<leader>dC` entry "Attach to remote dlv (host:port)" with a host:port prompt; `substitutePath` from launch.json. Test locally: `dlv debug --headless --listen=:2345 --accept-multiclient --api-version=2`. Docker test needs Docker Desktop running (it was stopped on 2026-12-16) | ~1.5–2 h |
| 6 | Core dumps | `mode = "core"` + `coreFilePath` in launch. `pkg/proc/core` reads Linux ELF cores and Delve's own dumps; **no macOS core reader** | New picker entry (binary + core path prompts). On the Mac: cores from Linux servers / containers with the matching Linux binary. Testing needs Docker | ~1 h + Docker |
| 7 | Data breakpoints ("break on value change") | `SupportsDataBreakpoints = true`; `onDataBreakpointInfoRequest` (by variable name + frame, struct fields too) | Custom layer: Variables key / right-click "Break on Value Change" -> `dataBreakpointInfo` -> `setDataBreakpoints` (always the full list). Session-only (not persisted, like VS Code). Show them in the breakpoint list; handle stops with reason "data breakpoint". Limits to surface: few hardware watchpoints (4), removed when the variable leaves scope. nvim-dap never sends `setDataBreakpoints`, so it can't clobber them | ~3–4 h |

## Gap 1 plan: option C, separate viewer (Myo, 2026-12-16: safest, no previous code affected)

Options weighed: A paging rows inside Variables (VS Code style) changes
`variables.lua` (Variables, Watch children, Evaluate float), `copy.lua` row lookup and
`tree_keys.lua`: highest regression risk. B raising `maxArrayValues` changes no code
but makes EVERY stop load up to N items per large slice in scope: rejected, it
changes current performance. **C chosen.**

- New module (e.g. `lua/debugging/pages.lua`) + one new buffer-local key in
  Variables / Watches (pick it after a conflict check, ask Myo). `variables.lua`,
  `watches.lua`, `scopes.lua`, `evaluate.lua` stay byte-identical.
- The key resolves the row's variable with `copy.lua`'s existing lookup (the one `y`
  and `K` use; reuse it, do not change its behaviour), then requests ranges itself:
  `variables { variablesReference, filter = "indexed", start, count }`.
- Own float: `[64] = value` one line per item (`values.value_text`, cut to width),
  next / previous page keys, page counter in the title. Read-only.
- Lives only while stopped: closed on continue / step / session end (handles expire).
- Rows the panel shows today (items 0–63) are unchanged; the viewer is extra.
- Rollback: delete the one line that registers the key.

### Performance budget (measure, do not assume)

- Work runs only on the key press and on a page change. No autocmds, timers or
  per-keystroke code; the close-on-continue hook is a dap listener added when the
  float opens and removed when it closes.
- Page size 100 (maps: Delve loads 2 children per entry). Stop rule: one page request
  + render under 50 ms for 100 struct items on the fixture; measure with
  `vim.uv.hrtime` around request and render and record the numbers in the PR.
- Known side effect to measure: nvim-dap-virtual-text refreshes on every `variables`
  reply (`after.variables` listener), so each page request also redraws the inline
  values. Measure that refresh on a real file; E2E must show the inline text is
  identical before and after paging. If the refresh is costly, report it before
  committing (do not patch the plugin).
- Normal stops must cost the same as on `main`: time a step on the fixture with and
  without the branch (no new work per stop).

### Tests

- Fixture: a slice of 200 ints, a slice of 150 structs, a map of 100 entries, a
  small slice of 3 (viewer says there is nothing more to page, or shows the 3).
- Viewer: items 64+ reachable, last page, map keys and values right, closes on step,
  key on a non-slice row gives a message, no Lua errors.
- Regression: every existing panel scenario (`panel-rows`, `panel-tree-keys`,
  `panel-edit-and-width`, `panel-details`, `display-correctness`,
  `function-bp-watches-eval-repl-copy`, `inline-values-K`) identical on branch and
  `main`. Negative control: viewer key disabled -> the new checks fail.

Gap 7 is low risk to existing behaviour (own requests, nvim-dap never sends
`setDataBreakpoints`); its limits are Delve / hardware ones, same as VS Code.

## Gap 8 plan: Call Stack filter done by Delve (Myo, 2026-12-16)

Delve filters goroutines itself (`goroutineFilters`, parsed by
`service/api/command.go` `ParseGoroutineArgs`): `-with` / `-without` on `curloc`,
`userloc`, `goloc`, `startloc` (location regexp), `label key=value`, `running`,
`user`. So no change to how Call Stack draws rows:

- `f` in Call Stack: prompt (`prompts.lua` floating input) for a filter; plain text
  becomes `-with curloc <text>`; full Delve syntax passes through. Sent as
  `dlv config goroutineFilters <filter>` through the REPL evaluate path; Delve answers
  with `invalidated`, and `plugins/core.lua` already refetches threads on it.
- `F`: clear (`dlv config goroutineFilters` with an empty value; verify the exact form).
- Panel title shows `filter: <text>` while set (`layout.lua` TITLES hint).
- Check before building: is the stopped goroutine still listed when it does not
  match? If Delve hides it, keep it visible or say so in the title.
- Keys `f` / `F` must be free in `dapui_stacks` (conflict check, ask Myo).
- Session-only; cleared when the session ends.

## Test setup (worked on 2026-12-16)

- Worktree: `git worktree add -b <branch> .claude/worktrees/<name> origin/main`
- Test config: `ln -s <worktree> ~/.config/nvim-e2e-<name>` and
  `ln -s ~/.local/share/nvim ~/.local/share/nvim-e2e-<name>`, then run suites with
  `NVIM_APPNAME=nvim-e2e-<name>`. Control: same command without `NVIM_APPNAME` (live
  config on `main`, must be clean).
- Python deps: `python3 -m venv <scratch>/venv && <scratch>/venv/bin/pip install pynvim pyte pillow`
- Fixtures: `scripts/e2e/setup.sh` (writes `/tmp/nvim-e2e-fx`).
- Known failure on both branch and `main`: `node/typescript-launch-sourcemaps` (no
  `tsx` on PATH, `todos/languages/ts-launch-needs-tsx.md`).
- Python loads the suite file at start: editing a test while a suite runs does not
  take effect until the next run.
- This config shows `vim.notify` in the command line and `:messages` (no notifier
  history), so check messages with `n.messages()` / the screen, not `notif_history`.
- dap-ui redraws Variables, Watches and Call Stack on every `scopes` reply; a float
  opened from a panel after sending `scopes` is closed by that redraw (see
  `copy.lua` `resolve`, which reuses `session.current_frame.scopes`).

## Cleanup after each merge

Remove the worktree and both `nvim-e2e-<name>` links, and the
`~/.local/state/nvim-e2e-<name>` / `~/.cache/nvim-e2e-<name>` dirs. Never delete
branches unless Myo asks.

## Remaining gaps NOT in this plan (record, 2026-12-16)

Status of every other row of `docs/advance-features/debugging/vscode-go-gap-analysis-2026-12-15.md`
after PR #135 and #138. Pick from here only with a real need (rules.md rule 9).

Done since 2026-12-15: 1.1 stop reason, 1.10 frame columns (#135); 2.6 full value view
(`K` float, #138); 5.5 inline values in full (`K`, #138); 8.7 debug state in the
statusline (`Stopped at line N`, LazyVim lualine).

| # | Gap | Status | Note |
|---|---|---|---|
| 6 (audit) | Core dumps (`dlv core`) | deferred | see Decisions |
| 1.2 | Runtime frames folded per run ("Show N More Stack Frames") | partial | `t` hides / shows them per goroutine |
| 1.3 | Frames past 100 (`stackTraceDepth`); paged stack loading | gap | raise the limit per project in launch.json if ever needed |
| 1.4 | Frame-fetch cost with hundreds of goroutines | to measure | collapsed goroutines fetch no frames |
| 1.11 | Different editor decoration for a selected non-top frame | to check | |
| 2.2 | Filter Variables | skipped | `/` search |
| 2.4 / 6.2 | Memory view (read / write) | gap, low | Delve supports readMemory / writeMemory |
| 2.7 | Registers scope (`showRegisters`) | gap, trivial, low value | one option in `delve.lua` |
| 2.8 | Read-only / deprecated rows styled (presentationHint) | gap, low | |
| 3.1 | Watch section always visible | by choice | joins the sidebar once a watch exists |
| 3.2 | Watches while running show "not available" | to check | |
| 4.1 | One consistent Breakpoints view (two kinds of "disabled") | partial | dap-ui `t` vs our saved `db` |
| 4.2 | Triggered breakpoint ("wait for breakpoint") | gap | client-side, buildable on nvim-dap |
| 4.3 | Inline / column breakpoints | gap, low | nvim-dap is per line; large custom layer |
| 4.4 | Unverified breakpoint shows the reason | partial | hollow red sign, no reason |
| 4.6 | Breakpoints in the scrollbar | gap, low | |
| 5.1 | Exception widget under the panicking line | partial | notify + jump to your frame |
| 5.2 | "debug test" CodeLens | partial | right-click Debug Test, `<leader>td` |
| 5.7 | F-key layer (F5 / F9 / F10 / F11) | gap | keymap decision |
| 6.1 | Disassembly, instruction stepping | gap, low | nvim-dap-disasm exists |
| 7.1 | Filter / find in the REPL | gap | |
| 8.3 | preLaunchTask / postDebugTask | gap | overseer.nvim could provide it |
| 8.4 | Compound configs | gap, low | |
| 8.5 | serverReadyAction | gap, low | |
| 8.6 | stdin for the program (`integratedTerminal`) | gap | only for interactive CLIs |
| 8.11 | Send a session snapshot to the AI chat | gap, optional | CodeCompanion |

Blocked for everyone, including VS Code (Delve's DAP has no support): set next
statement, step into target, restart frame, per-goroutine pause / step, goroutine
state / created-by / wait reason (GoLand gets them over Delve's JSON-RPC), REPL
completion. Go has no hot reload; step back needs `rr` (Linux only).

Neovim UI limits: no expandable tree inside a hover tooltip (the `K` float and
`<leader>de` cover it), no drag-and-drop panes, no graphical hex / memory editor.

Other languages: `todos/languages/debugger-other-languages.md` (2026-12-16 audit
section) and `todos/languages/ts-launch-needs-tsx.md`.
