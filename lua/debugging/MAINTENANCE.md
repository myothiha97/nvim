# Debugger maintenance: when you need to touch this, and what to do

Normally you never need to. nvim-dap and nvim-dap-ui are `pin = true`, so
`:Lazy update` can't break anything here. Everything else uses public APIs.
Find your situation below; each one says what to do and which file, if any.

| Situation | Touch the config? | Go to |
|---|---|---|
| Upgraded Go | No | [1](#1-you-upgraded-go) |
| A project needs args, env, build tags, another `main` | No | [2](#2-a-project-needs-its-own-launch-settings) |
| Server with hundreds of goroutines | No | [3](#3-too-many-goroutines-in-call-stack) |
| Something misbehaves mid-debug | No, collect info first | [4](#4-something-misbehaves) |
| Breakpoints missing or on wrong lines | No | [5](#5-breakpoints-missing-or-on-the-wrong-line) |
| Upgraded Neovim | No, smoke test | [6](#6-you-upgraded-neovim) |
| Want a newer nvim-dap / nvim-dap-ui | Yes, one line | [7](#7-you-want-a-newer-nvim-dap-or-nvim-dap-ui) |
| One custom feature breaks | Yes, one line | [8](#8-roll-back-one-feature) |
| Need the stock LazyVim debugger back | Yes, one line | [9](#9-turn-the-whole-thing-off) |
| Adding Node / Python / Rust / C / C# | Yes | [10](#10-adding-another-language) |

## 1. You upgraded Go

Run `:MasonUpdate` (or `:Mason`, update `delve`). Delve must support your Go
version; an old Delve fails at session start with a Go-version error. No
config change.

## 2. A project needs its own launch settings

Put a `.vscode/launch.json` in the project root. nvim-dap reads it, and our
Delve defaults (`delve.lua`) still apply unless the file sets them. Pick it
from `<leader>dC`.

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Server (dev)",
      "type": "go",
      "request": "launch",
      "mode": "debug",
      "program": "${workspaceFolder}/cmd/server",
      "args": ["--port", "8080"],
      "env": { "APP_ENV": "dev" },
      "buildFlags": "-tags=integration"
    }
  ]
}
```

For a test package use `"mode": "test"` and `"program": "${workspaceFolder}/pkg/x"`.

Settings in a `.env` file (read by `os.Getenv`, loaded only by a Makefile's
`-include .env`): add `"envFile": "${workspaceFolder}/.env"` (a string or a list;
later files win). `KEY=VALUE`, `export KEY=VALUE`, quotes and `#` comments are
read; `env` in the same configuration wins over the file. The file is re-read on
every launch. If it is missing, the launch stops with "envFile not found or
unreadable: <path>", as in VS Code. Delve has no such option, so `delve.lua` reads
it (`apply_env_file`).

A program running under a headless dlv (on this machine or in Docker): start it
with `dlv debug ./cmd/server --headless --listen=:2345 --accept-multiclient --api-version=2`
(in Docker publish the port, `-p 2345:2345`, and run dlv with `--listen=0.0.0.0:2345`).
Then `<leader>dC` → `Attach to remote dlv (host:port)` asks for the address; it
works as is when the server sees the same file paths. For Docker, where the
source sits at another path, add a config with `substitutePath` (`from` = your
side, `to` = the container's side):

```json
{
  "name": "Server (Docker)",
  "type": "go",
  "request": "attach",
  "mode": "remote",
  "host": "127.0.0.1",
  "port": 2345,
  "substitutePath": [{ "from": "${workspaceFolder}", "to": "/app" }]
}
```

Stop clears your breakpoints on the server, resumes the program and detaches.
Without `--accept-multiclient`, Delve ends the program and the server on Stop.

## 3. Too many goroutines in Call Stack

During a session: `f` in Call Stack filters (`goroutine_filter.lua`). Plain text
keeps the goroutines STARTED by a matching function (`worker` =
`-with startloc worker`); Delve syntax passes through (`-with userloc handler`,
`-with label k=v`, `-without user`, ...; several combine). `F` clears it. The
title shows the filter while set, and says "stopped hidden" when the stopped
goroutine does not match (Delve then leaves it out; stepping still follows it).
A filter that matches nothing, or that Delve cannot parse, is reported and the
previous one stays. The title is worked out again after every stop. Restart
keeps the filter (the session's config carries it, as `goroutineFilters`); a
new session starts without one.

`s` in Call Stack groups goroutines by function, with a count per group
(`stacks.lua`, no extra request). It is automatic above 50 goroutines
(`GROUP_AUTO`); `s` switches it on or off until the session ends. A group
opens with `l`, and a stop inside a group opens that group. Grouping and the
filter combine: the groups count what the filter keeps.

Delve loads at most 1024 goroutines per stop (`maxGoroutines` in its DAP
server; VS Code has the same cap) and filters after that cut. When it cuts,
Call Stack shows "Delve: first 1024 goroutines only" on top, from Delve's own
"Too many goroutines" console line. Goroutines past the cut are never listed,
filtered or grouped.

Per project, add to that launch.json configuration:
`"goroutineFilters": "-with userloc main"` (only goroutines running your code).
Live, in the REPL: `dlv config goroutineFilters -with userloc main`.
To hide runtime goroutines too (shown since 2026-12-15, as VS Code does): `"hideSystemGoroutines": true`,
or live `dlv config hideSystemGoroutines true`.

## 4. Something misbehaves

Collect before changing anything:

1. `:DapSetLogLevel TRACE`, reproduce, then read `~/.local/state/nvim/dap.log`
   (not `~/.cache`). Set it back with `:DapSetLogLevel INFO`; TRACE grows fast.
2. `:checkhealth dap` for adapter problems.
3. Note the exact steps and take a screenshot of the panels.

Known Delve behaviour, not bugs:
- A conditional breakpoint on a `for` header stops early. Put it on the first
  line of the loop body.
- "could not find statement": the line has no code (comment, blank, `}`).
- Calling your own functions in Evaluate / Watches fails; type `call f(x)` in
  the REPL instead.
- Set next statement, restart frame, smart step into: Delve can't, in any IDE.
- Delve cuts a value at 256 bytes in panel rows. `K`, mouse hover, `y` and the
  Variables `K` ask again for the whole value (`hover.lua` `M.full`).
- A Break on Value Change watch ends with Restart: Delve drops every watch when
  it relaunches the program, so the list says so and empties.
- Mute All / Clear Project pressed while the program runs: Delve refuses watch
  changes then, so they apply at the next stop. If that stop is the muted or
  cleared watch itself, the program resumes by itself, with a message.

## 5. Breakpoints missing or on the wrong line

Saved per project (the directory nvim was started in) at
`~/.local/share/nvim/debugging/breakpoints/<cwd with / as %>.json`.
- Started nvim from another directory: they're in that directory's file.
- File edited outside nvim: lines shift; saved breakpoints keep their old
  line numbers. Fix them in the gutter; they save immediately.
- To start clean for a project: `<leader>dX` (clears loaded, unloaded and
  function breakpoints).
- Break on Value Change (`b`) refused: Delve watches only fixed-size values
  (ints, bools, pointers, struct fields of those; not a string, slice or map as a
  whole: watch its length or a field instead), only a few at once (the CPU's
  watch registers), and only while paused. The message says which. They last
  for the session only, and a watched local is removed (with a message) at the
  first stop after its function returns.

## 6. You upgraded Neovim

Low risk (public APIs only). One Go session, check: gutter click toggles a
breakpoint, right-click shows the debug entries, hover shows a value while
stopped, `<leader>de` opens Evaluate.

## 7. You want a newer nvim-dap or nvim-dap-ui

1. Delete the `pin = true` line in `plugins/core.lua` (nvim-dap) or
   `plugins/ui.lua` (nvim-dap-ui).
2. `:Lazy update` that plugin.
3. Run one Go session and do the checks in README.md, "Upstream internals".
4. All good: put `pin = true` back and commit `lazy-lock.json`.
   Something broke: `:Lazy restore` that plugin (back to the lock file), put
   the pin back. Fix later or use the rollback in section 8.

## 8. Roll back one feature

Each custom piece can be switched off by deleting one line; the rest keeps
working. The README "Upstream internals" table lists the line for: collapsible
Call Stack, control bar, goroutine refresh, right-click menu, debugger hover.
Others:
- Gutter click: remove `require("debugging.mouse").setup()` in `plugins/core.lua`.
- Breakpoint persistence: remove `require("debugging.breakpoints").setup()` there.
- Watches auto-open / duplicate skip: remove the `watches.add` wrapper in `layout.lua`.
- `]r` / `[r` (next / previous breakpoint): delete their two lines in `plugins/core.lua` keys.
- `zM` (Collapse All) in Variables / Call Stack: delete its `if` in `tree_keys.lua` `M.setup`.
- `Y` (Copy as Expression) in Variables / Watches: delete its keymap line in `copy.lua` `M.setup`.
- `p` (All Items viewer) in Variables / Watches: delete its keymap line in `copy.lua` `M.setup`.
- `b` (Break on Value Change) in Variables / Watches: delete its keymap line in `copy.lua` `M.setup`
  and the "Break on Value Change" item in `menu.lua`.
- `f` / `F` (goroutine filter) in Call Stack: delete their two keymap lines in `stacks.lua` `M.setup`.
- Goroutine groups in Call Stack: set `GROUP_AUTO` to `math.huge` in `stacks.lua` (never automatic)
  and delete the `s` keymap line in `M.setup`.
- Stop detaches from attached Go processes: empty `DETACH_ON_STOP` in `controls.lua`
  (Stop then kills them again).
- Remote attach (`mode = "remote"` configs, `Attach to remote dlv` entry): set `M.remote_attach = false`
  in `delve.lua` (remote configs then go to nvim-dap-go's adapter again, which cannot reach them).
- Stop on a remote dlv clears breakpoints and resumes first: empty `RELEASE_REMOTE` in `controls.lua`
  (Stop then only detaches; the program stays halted with its breakpoints, as Delve leaves it).
- Restart clears nvim-dap's stop state before an in-place restart: delete the `forget_stop` call in
  `controls.lua` `M.restart` (a breakpoint on another goroutine after Restart is then skipped again).
- Full values for cut ones in `K` / hover: return `false` from `M.is_cut` in `hover.lua`.
- Short generic names (`Store[…]`) in Call Stack rows: make `short_fn` in `stacks.lua` return `name`.
- `envFile` in launch.json: remove the `if config.envFile ~= nil` block in `delve.lua` `M.on_config`
  (Delve then ignores the key and the program starts without the file's variables).

## 9. Turn the whole thing off

Comment out `{ import = "debugging.plugins" }` in `lua/config/lazy.lua`.
You get LazyVim's stock `dap.core` debugger back; nothing else changes.

## 10. Adding another language

Planned as Phase 4 (plan: `/mnt/project-files/go-debugger/go-debugger-gui-plan.md`).
Layout, bar, menu, hover, breakpoints and Evaluate are language-neutral; a new
language needs only its adapter (LazyVim `lang.*` extra) and, if wanted, a
`delve.lua`-style options file. The name check (`hover.is_name`) works for any
language with a tree-sitter parser.
