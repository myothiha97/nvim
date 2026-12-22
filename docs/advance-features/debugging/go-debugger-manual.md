# Go debugger manual

How to use the Go debugger in this Neovim config, from the first breakpoint to
goroutine-heavy servers, plus best practices, profiling and a section on live
servers.

This is the user guide. For how the code works, see
[`lua/debugging/README.md`](../../../lua/debugging/README.md). When something
breaks or needs a config change, see
[`lua/debugging/MAINTENANCE.md`](../../../lua/debugging/MAINTENANCE.md).

All keys start with `<leader>` (Space). `<leader>dC` means Space, then `d`, then
capital `C`. Press `<leader>d` and wait to see every debug key in which-key.

## Contents

1. [Quick start (5 minutes)](#1-quick-start-5-minutes)
2. [The screen](#2-the-screen)
3. [Starting a session](#3-starting-a-session)
4. [Moving through the code](#4-moving-through-the-code)
5. [Breakpoints](#5-breakpoints)
6. [Reading values](#6-reading-values)
7. [Goroutines and the Call Stack](#7-goroutines-and-the-call-stack)
8. [Recipes for common problems](#8-recipes-for-common-problems)
9. [Best practices](#9-best-practices)
10. [Slow code: profiling with pprof](#10-slow-code-profiling-with-pprof)
11. [Debugging a live or production server](#11-debugging-a-live-or-production-server)
12. [Limits and troubleshooting](#12-limits-and-troubleshooting)
13. [Key cheat sheet](#13-key-cheat-sheet)

## 1. Quick start (5 minutes)

1. Open `main.go` (or any file in the package you want to run).
2. Put the cursor on a line inside a function and press `<leader>dd`. A red dot
   appears in the gutter. A mouse click on the gutter does the same.
3. Press `<leader>dc` and pick **Debug** (this file's package) or **Debug
   Package**. Delve builds and starts the program.
4. The program stops on your line. A yellow arrow marks it, and the
   Variables and Call Stack panels open on the left.
5. Press `<leader>do` to run one line (Step Over). Watch the values change in
   Variables. A value that changed is highlighted.
6. Press `<leader>dC` to run until the next breakpoint, or `<leader>dt` to stop.
7. `<leader>dT` stops and closes all panels in one go.

That is the whole loop: **set a breakpoint, start, step, read, continue or
stop.** Everything below adds detail to one of those steps.

## 2. The screen

```
 VARIABLES               │ your code
 Locals:                 │   42  func handle(o Order) error {
 ▸ o = main.Order {ID: … │ ● 43      total := o.Price * o.Qty        (breakpoint)
   total = 120           │ ➜ 44      if total > limit {   total: 120  (stopped here)
 CALL STACK              │
 ● Goroutine 1  main.ha… │
   Goroutine 7  main.wo… │
─────────────────────────┴──────────────────────────────────────────
 Continue · Step Over · Step Into · Step Out · Restart · Stop
 REPL / program output
```

- **Bottom tray:** the control bar (clickable) and the REPL, where your
  program's output appears. It opens when the session starts.
- **Left sidebar:** Variables and Call Stack. It opens at the first stop and
  then stays put for the whole session.
- **Watches** join the sidebar once you add a watch.
- **Inline values:** `name: value` after the end of a code line, in grey, so
  the code never moves while you step.
- **When the program ends:** the bar shows `Run Again · Close  exited (code N)`.
  The panels stay open so you can read the output.

Panel keys: `<leader>dv` Variables, `<leader>dG` Call Stack, `<leader>dW`
Watches, `<leader>dp` Breakpoints, `<leader>dr` REPL (press again to jump
back), `<leader>du` show or hide all panels.

Each panel's title shows its main keys, for example `h/l fold/open · t runtime`.

## 3. Starting a session

### The usual ways

| What you want | How |
|---|---|
| Run the program | `<leader>dC` → **Debug** or **Debug Package** |
| Run with arguments | `<leader>dC` → **Debug (Arguments)**, or `<leader>da` |
| Debug one test | Cursor in the test, `<leader>td`, or right-click → **Debug Test** |
| Same thing again | `<leader>dl` (Run Last), or **Run Again** on the bar |
| Restart a running session | `<leader>dR` |
| A program already running on this machine | `<leader>dC` → **Attach**, pick the process |
| A program under `dlv --headless` (local, Docker, server) | `<leader>dC` → **Attach to remote dlv (host:port)** |

### Per-project settings: `.vscode/launch.json`

For args, env vars, a `.env` file, build tags or another `main` package, put a
`.vscode/launch.json` in the project root. The same file works in VS Code, so a
team can share it. Its entries appear in `<leader>dC`.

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
      "envFile": "${workspaceFolder}/.env",
      "buildFlags": "-tags=integration"
    }
  ]
}
```

- `env` wins over `envFile`. A missing `.env` stops the launch with a clear
  message instead of running with empty settings.
- For a test package: `"mode": "test"` and `"program": "${workspaceFolder}/pkg/x"`.
- Docker and remote attach: see [MAINTENANCE.md §2](../../../lua/debugging/MAINTENANCE.md#2-a-project-needs-its-own-launch-settings)
  and [section 11](#11-debugging-a-live-or-production-server).

### Stop does different things

- **A program the debugger started:** Stop ends the program.
- **A program you attached to:** Stop detaches and the program keeps running
  ("Detached: process N keeps running"). Run Again attaches again.
- **A remote dlv server:** Stop removes your breakpoints on the server, lets the
  program run on, then disconnects. The dlv server stays up for the next
  attach (it needs `--accept-multiclient`).

## 4. Moving through the code

| Key | Action | When to use it |
|---|---|---|
| `<leader>dC` | Continue | Run to the next breakpoint |
| `<leader>do` | Step Over | Run this line, stay in this function |
| `<leader>di` | Step Into | Go inside the function called on this line |
| `<leader>dO` | Step Out | Finish this function, stop in the caller |
| `<leader>dc` | Run to Cursor | Run until the cursor's line, no breakpoint needed |
| `<leader>dP` | Pause | Stop a running program where it is now (good for a hang) |
| `<leader>dj` / `dk` | Down / Up a frame | Look at the caller's variables without stepping |
| `<leader>dR` | Restart | Build and start again, breakpoints kept |
| `<leader>dt` | Stop | End the session, panels stay |
| `<leader>dT` | Stop and close | End the session and close the panels |

Tips:

- Step Into on a line that calls `fmt.Println(foo())` goes into `foo` first. Use
  Step Out to come back.
- Run to Cursor is the fastest way to skip a loop: put the cursor after the
  loop and press `<leader>dc`.
- In Call Stack, double-click a frame (or `<CR>` / `o`) to jump to it and see
  its variables.

## 5. Breakpoints

### Kinds

| Kind | Key | Sign | Use it for |
|---|---|---|---|
| Line breakpoint | `<leader>dd` or gutter click | red dot | Stop every time this line runs |
| Condition | `<leader>dn` | red ◉ | Stop only when an expression is true, e.g. `o.ID == 42` |
| Hit count | `<leader>dh` | red dot | Stop only on the Nth time, e.g. `500` |
| Log Point | `<leader>dL` | yellow dot | Print a message and keep running, e.g. `id={o.ID} total={total}` |
| Function breakpoint | `<leader>dF` | none (listed) | Stop when a function starts, by name, e.g. `main.handle` |
| Break on Value Change | `b` on a row in Variables | listed in `<leader>dM` | Stop when a variable or field is written |
| Exceptions (panics) | `<leader>dx` | none | Choose whether panics stop the program |

`<leader>dn`, `<leader>dh` and `<leader>dL` work on the line's breakpoint (they
create one if there is none). An empty answer removes that setting. The
right-click menu has the same entries.

### Managing them

| Key | Action |
|---|---|
| `<leader>db` | Disable or enable the line's breakpoint (hollow grey, settings kept) |
| `<leader>dD` | Mute or unmute all breakpoints, for "let it run for now" |
| `<leader>dm` / `<leader>dM` | List breakpoints in this file / the whole project, `<CR>` jumps |
| `]r` / `[r` | Jump to the next / previous breakpoint in the project |
| `<leader>dB` | Clear this file's breakpoints |
| `<leader>dX` | Clear the whole project's breakpoints |

Breakpoints are **saved per project** (the folder you started nvim in) and come
back when you reopen the file. Break on Value Change is the exception: it lasts
only for the session and ends on Restart.

A hollow red dot means Delve rejected the breakpoint, usually because the line
has no code (a comment, a blank line or a lone `}`).

## 6. Reading values

### Variables panel

One row per variable, VS Code style:

```
 ▸ o = main.Order {ID: 42, Status: "new", Items: []main.Item len:2…
 ▸ jobs = chan main.Order len:3, cap:8
 ▸ err = error(*errors.errorString) "order rejected: bad status"
   total = 120
```

| Key (in Variables or Watches) | Action |
|---|---|
| `l` / `h` | Open / close a row (`h` on a child jumps to its parent) |
| double-click or `<CR>` | Open a row, or show a cut value in full |
| `K` or `<leader>k` | Show the row's full value in a float (twice to enter it) |
| `y` | Copy the full value |
| `Y` | Copy the row as an expression, e.g. `o.Items[0].Price` |
| `p` | All items of a big slice or map, 100 per page (`>` / `<`) |
| `e` | Edit the value (`<CR>` applies, `<Esc>` cancels) |
| `w` | Add to Watches |
| `b` | Break on Value Change (again to remove) |
| `zM` | Fold everything back to the top level |

The panels show the first 64 items of a slice or map. Use `p` for the rest.

### Other ways to see a value

- **Mouse hover** on a name in the code shows its value while stopped.
- **`<leader>k` on a code line** shows all that line's inline values in full. On a
  line without values, or with no session, it is the normal LSP hover. `K` in
  code is always the LSP hover.
- **`<leader>de`** evaluates the name under the cursor or a visual selection,
  in a float you can expand like Variables.
- **Watches** (`w`, or `<leader>dW` then `i`): expressions re-read at every
  stop, such as `len(queue)` or `o.Items[0]`.
- **REPL** (`<leader>dr`): type an expression to print it. Delve commands work
  with a `dlv` prefix: `dlv config hideSystemGoroutines true`.
- **`<leader>dH`** shows the details hidden by default: unreadable `~r0` rows,
  empty scopes and a channel's runtime fields.

### Things Delve cannot do in a panel

- Calling your own function in Evaluate or Watches fails. Use the REPL:
  `call total(o)`.
- A value longer than 256 bytes is cut in panel rows. `K`, `y` and hover fetch it
  in full.

## 7. Goroutines and the Call Stack

Call Stack lists every goroutine:

```
● Goroutine 1   main.handle             PAUSED ON BREAKPOINT
    main.handle      main.go     44
    main.main        main.go     20
  Goroutine 7   main.worker  job=export  PAUSED
```

- `●` marks the goroutine that stopped. It is listed first and open.
- pprof labels (like `job=export`) show after the function name.
- Runtime frames are dimmed. `t` on a goroutine hides or shows them.
- `K`, `<leader>k`, or resting the mouse on a row, shows the full function and `file:line`.
- `y` (or right-click → **Copy Stack**) copies the stopped goroutine's frames as
  text, ready to paste into an issue.

### Many goroutines (servers)

| Key (in Call Stack) | Action |
|---|---|
| `s` | Group goroutines by function: `▸ net/http.(*conn).serve ×912` |
| `f` | Filter: type a function name, e.g. `worker`, to keep goroutines started by it |
| `F` | Clear the filter |
| `zM` | Close every group or goroutine except the stopped one |

- Grouping turns on by itself above 50 goroutines. `s` switches it for the rest
  of the session. A stop inside a group opens that group.
- The filter also takes Delve syntax: `-with userloc handler`,
  `-with label job=export`, `-without user`. The title shows the active filter.
- **Delve lists at most 1024 goroutines per stop** (VS Code has the same limit).
  When it cuts, a dim row on top says `Delve: first 1024 goroutines only`. Use
  a filter to see the ones you care about, or the pprof goroutine dump in
  [section 10](#10-slow-code-profiling-with-pprof), which has no limit.

### Panics

When the program panics, you get the message (for example `panic: assignment
to entry in nil map`) and the editor stops on **your** line that panicked, not
inside Go's runtime. Read the variables there to see why.

## 8. Recipes for common problems

**A function returns the wrong result.** Breakpoint at its first line, start,
then Step Over line by line and watch Variables. The highlighted value is the
one that just changed. Step Into a call when its result looks wrong.

**It goes wrong only for one item in a loop.** Don't press Continue 500 times.
Put a condition on a line in the loop body (`<leader>dn`, `item.ID == 4711`),
or a hit count (`<leader>dh`, `500`). Put it on the first line of the body, not
on the `for` line (Delve stops early on a `for` header with a condition).

**Something changes a field and you don't know what.** Stop anywhere the
variable exists, put the cursor on its row in Variables, press `b`. Continue:
the program stops on the line that writes it. Call Stack shows who called it.

**You want to see a value many times without stopping.** Log Point
(`<leader>dL`): `got order {o.ID} status={o.Status}`. Messages appear in the
REPL and the program keeps running.

**A test fails.** Cursor in the test, `<leader>td`. Put a breakpoint in the
code under test first. Table tests: put a condition such as
`tt.name == "empty input"` to stop only in that case.

**The server hangs or deadlocks.** Start it under the debugger (or attach),
reproduce the hang, press `<leader>dP` (Pause). In Call Stack, group with `s`
and look for many goroutines in the same place, usually `sync.(*Mutex).Lock`,
`chan send` or `chan receive`. Open one and follow its frames into your code.

**A goroutine leak (memory or goroutine count keeps growing).** Pause, then group
with `s`. The group with the huge count that keeps growing between pauses is the
leak. Open one: the top frames show where it waits, and the bottom frame is
the function that `go` started.

**A service in Docker.** Run dlv headless in the container, publish the port,
and attach with a launch.json that maps paths (`substitutePath`). See
[MAINTENANCE.md §2](../../../lua/debugging/MAINTENANCE.md#2-a-project-needs-its-own-launch-settings).

## 9. Best practices

1. **Reproduce first, then debug.** A bug you can trigger on demand (a test, a
   curl command) takes minutes. A bug you wait for takes hours. Write a
   failing test when you can, then `<leader>td` it.
2. **Start from a guess, not from `main`.** Put the first breakpoint where you
   think the wrong value first appears, then move earlier or later. This is
   binary search on the code path.
3. **Prefer Log Points over print statements while debugging.** No rebuild, no
   leftover `fmt.Println` in a commit, and you can remove them all with
   `<leader>dX`.
4. **Use conditions and hit counts on busy code.** A plain breakpoint in a
   handler or loop stops far too often. Narrow it to the one case you need.
5. **Keep breakpoints few.** A long list from last week stops you in places
   that no longer matter. Check `<leader>dM` now and then, and use `<leader>dD`
   to mute them while you let the program run.
6. **Read Call Stack before stepping.** "How did I get here" is often the answer,
   and frames show it without one step.
7. **Use Watches for the two or three values you care about**, not for
   everything. Variables already shows the locals.
8. **Concurrency bugs: also run `go test -race`.** A data race can hide when a
   breakpoint changes timing. The race detector finds it without stopping
   anything. Also try `-count=100` to make a flaky test fail more often.
9. **Debug builds are slower.** Delve builds without optimisations. Timing and
   performance under the debugger are not real numbers. Use pprof for speed
   questions ([section 10](#10-slow-code-profiling-with-pprof)).
10. **When the fix is found, write the test that would have caught it.** The
    debugger finds the bug once and the test keeps it fixed.
11. **Logs stay the main tool for things you cannot reproduce.** The debugger is
    best for local work. On servers, logs, metrics and pprof come first
    ([section 11](#11-debugging-a-live-or-production-server)).

## 10. Slow code: profiling with pprof

The debugger answers "why is this value wrong". For "why is this slow" or
"why does memory grow", use Go's profiler, pprof. It is built into Go, not this
config. GoLand has a built-in profiler view, but in Neovim you use the browser
view that Go ships.

### Profile a test or benchmark

```sh
go test -run TestImport -cpuprofile cpu.out -memprofile mem.out ./pkg/importer
go tool pprof -http=:8080 cpu.out
```

`-http` opens a web page with a flame graph (View → Flame Graph). Wide boxes are
where the time goes. Start with the widest box in your own code.

For a benchmark: `go test -bench=Import -cpuprofile cpu.out ./pkg/importer`.

### Profile a running server

Add pprof once to the server:

```go
import _ "net/http/pprof"

// Only on localhost: never expose this port to the internet.
go http.ListenAndServe("localhost:6060", nil)
```

Then:

```sh
# Where is CPU time going? (30 s sample)
go tool pprof -http=:8080 "http://localhost:6060/debug/pprof/profile?seconds=30"

# Who holds memory?
go tool pprof -http=:8080 http://localhost:6060/debug/pprof/heap

# What is every goroutine doing right now? (no 1024 limit, no pause you notice)
curl "http://localhost:6060/debug/pprof/goroutine?debug=2" > goroutines.txt
```

The goroutine dump is a text version of Call Stack for every goroutine. It is
the safe way to look at a hang on a server that you must not pause.

Useful pprof views: **Flame Graph** (where time goes), **Top** (the slowest
functions as a list), **Source** (time per line). In the heap profile,
`inuse_space` shows memory held now and `alloc_space` shows memory allocated
over time.

## 11. Debugging a live or production server

Read this before you ever point the debugger at a server other people use.
You do not need it for local debugging, which is what this setup is mostly for.

### Words used here

| Word | Meaning |
|---|---|
| **Production** | The real service your users use. If it breaks, real people are affected |
| **Staging** | A copy of production for testing. Same code, fake or copied data, no real users |
| **Local** | Your own machine. Nobody else is affected |
| **Pod / instance** | One running copy of your service. A production service often runs several copies at once |
| **Load balancer** | Spreads user requests over the copies. If a copy stops answering, it sends requests elsewhere, or keeps sending and they fail |
| **Health check** | A small request (like `GET /healthz`) the platform sends every few seconds. No answer for a while means "this copy is broken", and the platform restarts it |
| **Canary** | One copy that gets a small share of real traffic, used to try a change before all copies get it |
| **Port-forward / SSH tunnel** | A private connection from your machine to one port on a server, so nothing has to be open to the internet |

### Why a breakpoint is dangerous on a live server

When Go stops at a breakpoint, Delve freezes the **whole program**: every
goroutine, not only the request that hit the breakpoint. This is how every Go
debugger works, VS Code and GoLand included.

Say you stop for 2 minutes to read variables. During those 2 minutes:

- Every other user's request on that copy hangs, then times out.
- Health checks get no answer. Kubernetes (or your platform) decides the copy is
  dead and restarts it. Your debug session dies with it, and you lose the state
  you were looking at.
- Database connections, timers and queue consumers stall and may time out too.

On your own machine none of this matters, which is why local debugging is safe.

### What to use first (no debugger)

Most production problems are found without a debugger. Try these in order:

1. **Logs.** What happened, and when. Add a log line, deploy, read it.
2. **Metrics.** Numbers over time: error rate, latency, memory, goroutine count.
   A goroutine count that only goes up usually means a goroutine leak.
3. **Traces.** The path of one request through your services, with time per step.
4. **pprof** ([section 10](#10-slow-code-profiling-with-pprof)). The goroutine
   dump is the closest thing to Call Stack, and it is safe on a live server.
5. **Reproduce it locally or on staging**, then use the debugger there with no
   limits. This is the normal way to use breakpoints on a production bug.

### If you really must use the debugger on a live server

Only when the steps above did not work, and ideally with someone experienced
next to you the first time.

**Use a Log Point, not a breakpoint.** `<leader>dL` on a line asks for a
message such as `user={u.ID} total={total}`. Each time the line runs, the
message appears in the REPL and the program keeps going. It works like adding
a log line without rebuilding. Delve still pauses for a moment to read the
values, so on a very busy line it can slow the server down a little.

**If you need a real breakpoint, make it fire once:**

- `<leader>dn` adds a condition, for example `id == "42"`, so only your own test
  request stops, not every user's.
- `<leader>dh` adds a hit count, for example `1`, so it stops only the first time.
- Read what you need in seconds, then continue (`<leader>dC`).

**Protect the users:**

- Take one copy out of the load balancer first (or use a canary or staging copy
  that has the problem), so no real request lands on it while it is paused.
- Tell your team before you attach.

**Protect the server:**

- Never open the Delve port to the internet. Anyone who can reach it can run any
  code inside your process. Connect through `kubectl port-forward` or an SSH
  tunnel instead.

### How to attach (step by step)

1. **Build a debug binary.** Normal release builds are optimised, so some
   variables show as unavailable and stepping jumps around. For a debug build:

   ```sh
   go build -gcflags=all="-N -l" -o app .
   ```

   It runs slower, so use it on a debug or staging copy, not as your normal release.

2. **Start Delve next to the program on the server:**

   ```sh
   # start the program under Delve
   dlv exec ./app --headless --listen=127.0.0.1:40000 --accept-multiclient --api-version=2

   # or attach to a program that is already running (needs its process id)
   dlv attach <pid> --headless --listen=127.0.0.1:40000 --accept-multiclient --api-version=2
   ```

   `--accept-multiclient` keeps Delve running after you disconnect, so Stop in
   Neovim does not kill the server. In a container, attaching to a running
   process also needs the `SYS_PTRACE` capability.

3. **Open a private connection from your machine:**

   ```sh
   kubectl port-forward pod/<pod-name> 40000:40000   # Kubernetes
   ssh -L 40000:127.0.0.1:40000 user@server          # plain server
   ```

4. **Attach from Neovim:** `<leader>dC`, pick **Attach to remote dlv (host:port)**,
   type `127.0.0.1:40000`. If the code on the server lives in another folder than
   on your machine (common in Docker), add a launch.json config with
   `"mode": "remote"` and `substitutePath` (see
   [MAINTENANCE.md §2](../../../lua/debugging/MAINTENANCE.md#2-a-project-needs-its-own-launch-settings)).

5. **When you are done, press Stop** (`<leader>dt`). On a remote session this
   setup removes your breakpoints on the server, resumes the program and then
   disconnects, so the server keeps running as before.

### Practise safely first

Try it once on your own machine, so the first time is not on a real server:

1. Run any small Go HTTP service locally (or in Docker).
2. Send it steady traffic in another terminal:
   `while true; do curl -s -o /dev/null -w "%{http_code} %{time_total}\n" localhost:8080/; sleep 0.2; done`
3. Set a normal breakpoint in the handler and wait 10 seconds before continuing.
   Watch the curl loop: every request hangs until you continue. That is what
   real users would see.
4. Replace it with a Log Point (`<leader>dL`). The curl loop keeps flowing and the
   messages appear in the REPL.
5. Try the pprof commands from [section 10](#10-slow-code-profiling-with-pprof)
   against it.

### Not supported yet

**Core dumps** (a snapshot of a crashed program you can open later) are not
supported in this Neovim setup yet. For a crash, use the stack trace Go prints,
or `dlv core ./app core` in a terminal.

## 12. Limits and troubleshooting

### What Delve cannot do (in any editor)

- Set next statement (jump to another line without running the code between)
  and restart a frame.
- Smart Step Into (pick which call to step into). `<leader>dI` falls back to a
  plain Step Into in Go.
- Call your functions from Evaluate or Watches. Use `call f(x)` in the REPL.
- List more than 1024 goroutines per stop.
- Keep Break on Value Change across Restart.

### Common messages

| You see | It means | Do this |
|---|---|---|
| Hollow red dot, or "could not find statement" | The line has no code | Move the breakpoint to a line with code |
| A condition on a `for` line stops too early | Delve checks it before the loop body | Put it on the first line of the body |
| `<optimized out>` or a variable is missing | The binary was built with optimisations | Build with `-gcflags=all="-N -l"` (the normal Debug entry does this) |
| A Go version error at start | Delve is older than your Go | `:MasonUpdate`, or update `delve` in `:Mason` |
| Breakpoints missing after a restart of nvim | They are saved per start folder | Start nvim in the project root |
| `Delve: first 1024 goroutines only` | Delve's limit | Filter with `f`, or use the pprof goroutine dump |

### When something looks broken

1. `:DapSetLogLevel TRACE`, reproduce, read `~/.local/state/nvim/dap.log`.
   Then `:DapSetLogLevel INFO` (TRACE grows fast).
2. `:checkhealth dap`.
3. Then see [MAINTENANCE.md §4](../../../lua/debugging/MAINTENANCE.md#4-something-misbehaves).

## 13. Key cheat sheet

**Session**

| Key | Action |
|---|---|
| `<leader>dc` | Start (no session yet) |
| `<leader>dC` | Start / Continue |
| `<leader>da` | Start with arguments |
| `<leader>dl` | Run Last |
| `<leader>dR` | Restart |
| `<leader>dt` / `dT` | Stop / Stop and close panels |
| `<leader>dP` | Pause |
| `<leader>td` | Debug the nearest test |

**Stepping**

| Key | Action |
|---|---|
| `<leader>do` | Step Over |
| `<leader>di` | Step Into |
| `<leader>dO` | Step Out |
| `<leader>dc` | Run to Cursor |
| `<leader>dj` / `dk` | Frame down / up |

**Breakpoints**

| Key | Action |
|---|---|
| `<leader>dd` | Toggle breakpoint |
| `<leader>dn` / `dh` / `dL` | Condition / hit count / Log Point |
| `<leader>dF` | Function breakpoint |
| `<leader>db` | Disable / enable |
| `<leader>dD` | Mute all |
| `<leader>dm` / `dM` | List (file / project) |
| `]r` / `[r` | Next / previous breakpoint |
| `<leader>dB` / `dX` | Clear file / project |
| `<leader>dx` | Panic (exception) settings |

**Panels and values**

| Key | Action |
|---|---|
| `<leader>du` | Show / hide panels |
| `<leader>dv` `dG` `dW` `dp` `dr` | Focus Variables / Call Stack / Watches / Breakpoints / REPL |
| `<leader>de` | Evaluate the word or selection |
| `<leader>dH` | Show / hide hidden details |
| `<leader>k` | Full value (code line, panel row) |

**Inside panels**

| Key | Where | Action |
|---|---|---|
| `l` / `h` | all trees | Open / close |
| `zM` | Variables, Call Stack | Fold all |
| `K` / `<leader>k` `y` `Y` | Variables, Watches | Full value / copy value / copy expression |
| `p` | Variables, Watches | All items of a slice or map |
| `e` `w` `b` | Variables, Watches | Edit / watch / break on change |
| `t` | Call Stack | Show / hide runtime frames |
| `s` | Call Stack | Group goroutines |
| `f` / `F` | Call Stack | Filter / clear filter |
| `y` | Call Stack | Copy the stack |
