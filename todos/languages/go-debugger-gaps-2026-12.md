# Go debugger: close gaps 1–7 (handoff, 2026-12-16)

Status: open. Planned for a fresh session. Written at the end of the session that
shipped PR #138 (`K` float for inline / Variables / Watches values, neutral grey
inline values), so the next session needs nothing from that conversation.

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
- **Gaps 6 and 7: recommended to DEFER** (awaiting Myo's confirmation). 6 core dumps:
  very low value (panics are logged by the recovery middleware; hangs use SIGQUIT /
  pprof; Delve reads no macOS cores). 7 data breakpoints: about once a month or less,
  but saves an hour when a "who mutated this?" bug hits; build it then. Alternatives
  today: `gr` on the field + breakpoints at each write, conditional breakpoints,
  `go test -race`.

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

Not today (gap 8, design agreed in principle): filter mode in Variables / Call Stack,
`f` set or edit a filter (input prompt), `F` clear; title shows `filter: <text>`;
matches plus their parents; Call Stack matches goroutine id / function / pprof label.
Searches loaded rows only (same as VS Code). Plain `/` search already works.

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
