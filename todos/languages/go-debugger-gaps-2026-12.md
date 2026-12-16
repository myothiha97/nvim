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
- **Order:** today-sized first (1, 2, 3, 4, local part of 5), then 6 and 7.

## Gaps, with what was verified in Delve 1.27.2's source

Source: `~/go/pkg/mod/github.com/go-delve/delve@v1.27.2/service/dap/server.go`.

| # | Gap | Verified | Plan | Effort incl. E2E |
|---|---|---|---|---|
| 1 | Slices / maps over 64 items unreachable in Variables | `onVariablesRequest`: `filter = "indexed"` + `start` / `count` -> `maybeLoadResliced`; children carry `indexedVariables` | In our `lua/debugging/variables.lua` (owns the rows): when `indexedVariables` > children loaded, render VS Code-style range rows `[0..63]`, `[64..127]` … that fetch their range on expand. Other rows unchanged. `maxArrayValues` is also a launch attribute (`types.go`), not needed | ~2 h |
| 2 | Stop kills an attached process | `onDisconnectRequest`: an attached process (`AttachPid != 0`) is killed only with `terminateDebuggee = true`; Delve starts with `SupportTerminateDebuggee = false` | In `controls.lua` stop: for Go attach sessions (`config.request == "attach"`) send `disconnect { terminateDebuggee = false }` instead of nvim-dap's terminate path. Update the README line "Stop ends the debuggee for attached processes too" | ~30 min |
| 3 | No `envFile` | vscode-go reads it client-side; Delve doesn't | `delve.lua` `on_config`: read `envFile` (string or list, `${workspaceFolder}` expanded), parse `KEY=VALUE` / `export`, quotes, `#` comments; merge under `env` (launch.json `env` wins). Only when `envFile` is set | ~45 min |
| 4 | Keys | see Decisions | next/prev breakpoint (keys to agree), `zM` collapse all, `Y` Copy as Expression (`evaluateName`, fall back to the row path from `copy.lua`) | ~1 h |
| 5 | Remote / Docker attach to a headless dlv | `case "remote"` in attach; `substitutePath` supported (client<->server rules) | New `<leader>dC` entry "Attach to remote dlv (host:port)" with a host:port prompt; `substitutePath` from launch.json. Test locally: `dlv debug --headless --listen=:2345 --accept-multiclient --api-version=2`. Docker test needs Docker Desktop running (it was stopped on 2026-12-16) | ~1.5–2 h |
| 6 | Core dumps | `mode = "core"` + `coreFilePath` in launch. `pkg/proc/core` reads Linux ELF cores and Delve's own dumps; **no macOS core reader** | New picker entry (binary + core path prompts). On the Mac: cores from Linux servers / containers with the matching Linux binary. Testing needs Docker | ~1 h + Docker |
| 7 | Data breakpoints ("break on value change") | `SupportsDataBreakpoints = true`; `onDataBreakpointInfoRequest` (by variable name + frame, struct fields too) | Custom layer: Variables key / right-click "Break on Value Change" -> `dataBreakpointInfo` -> `setDataBreakpoints` (always the full list). Session-only (not persisted, like VS Code). Show them in the breakpoint list; handle stops with reason "data breakpoint". Limits to surface: few hardware watchpoints (4), removed when the variable leaves scope. nvim-dap never sends `setDataBreakpoints`, so it can't clobber them | ~3–4 h |

## Gap 1 risk notes (highest regression risk of the set)

`variables.lua` draws Variables, Watch children and the Evaluate float, and replaces a
dap-ui internal module. Keep the paging in its own module that `variables.lua` calls
only when `indexedVariables` > children loaded, and check before commit:

- Maps: Delve counts map entries differently from slice items (`maybeLoadResliced`
  wants `2 * count` children for a map); do the range math per kind.
- `y` / `K` on an element inside a range row: `copy.lua` `row_path` walks up to named
  rows, and a `[64..127]` row has no `DapUIVariable` name. `copy.lua` must learn range
  rows (start offset) or those keys break.
- `h` / `l` (`tree_keys.lua`), the changed-value highlight (path keys), pointer
  skipping (`values.unwrap`) and `<leader>dH` details must behave the same inside ranges.
- New fixture: a slice of 200 items and a map of 100 entries, plus every existing
  panel scenario on branch and `main`.

Fallback if paging proves too invasive: the `maxArrayValues` launch attribute
(`delve.lua` opts), zero UI change, but every stop then loads up to that many
elements per large slice in scope (slower stops, heavier rows). VS Code pages instead.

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
