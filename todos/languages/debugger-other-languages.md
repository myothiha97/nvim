# Debugger for other languages (deferred until needed)

**Status: open, deferred (Myo, 2026-11-29).** Go is the bar for now: it must be fully
functional, performant and reliable. Other languages get set up **only when a real task
needs the debugger in them**. Reference: JetBrains first (WebStorm, PyCharm, RustRover,
Rider, CLion), VS Code second.

Priority when the need comes: **Node/JS/TS, Python > Rust or C# > C, C++ > others.**

## Why each one is cheap now

The display and the panels are language-agnostic (`lua/debugging/README.md`, "How values
and goroutines read"): one-line rows, Watches, Evaluate float, hover, control bar, Run
Again, breakpoint types, persistence, list, Run to Cursor, right-click menu, Copy
Value/Stack, end-of-line inline values. A language is one file in `lua/debugging/`
(launch entries via an nvim-dap config provider), one entry in the menu's Debug Test
table, and one e2e fixture. Go-only polish (goroutine rows, channel fields, Delve value
cleanup, panic jump) is switched on for Delve only.

## Per language (state on 2026-11-29, branch `feat/debugger-ui-polish`)

| Language | Today | To reach Go's level | Effort |
|---|---|---|---|
| Node / JS / TS | Set up; e2e 6/6 pass (launch, child sessions, npm script, TS via tsx, Vitest, Jest) | F8: `skipFiles` for LazyVim's Launch file / Attach and neotest configs (node-internal frames). Chrome / browser attach for the React portals | ~1.5 h |
| Python | Set up; e2e 2/2 pass (launch/step/console, pytest) | debugpy `variablePresentation` to hide "special / function variables" groups (or put them under `<leader>dH`). Document remote attach (debugpy in a container) | 30–60 min |
| Rust | `lang.rust` extra on: rustaceanvim + codelldb installed; `:RustLsp debuggables`, `<leader>td` | `debugging/rust.lua`: right-click Debug Test, Run Again; panic stop jumps to the user frame (codelldb stops in std on "Rust: on panic", same problem as Go's F3); e2e fixture | 2–3 h |
| C# | Set up via easy-dotnet + netcoredbg; checked by hand in phase 4, no e2e (.NET not in the sandbox) | Verify on the Mac; netcoredbg stays weaker than Rider (no hot reload, weaker LINQ/lambda eval) | 30–60 min |
| C / C++ | Not set up | Enable `lang.clangd` (clangd + codelldb + Launch file + attach). A build-before-debug flow per project (nvim-dap runs no build tasks; CLion builds via CMake) | 2–3 h |

## Ceilings in every language (same as Go)

No expandable tree inside the hover tooltip, no drag-and-drop panes or single-click
expand, no hot reload / edit-and-continue, none of PyCharm's DataFrame viewer, CLion's
memory view or Rider's evaluation engine. Heavy C++ / C# debugging stays in JetBrains
(rules.md, rule 9).

## Audit 2026-12-16 (after PR #135 / #138)

Rough coverage of VS Code / JetBrains, weighted by daily use (feature-list count in
brackets): Go ~85–90% (~50%), JS / TS / Node ~75% (~50%), Python ~80% (~55%),
Rust ~55% (~35%), C# ~60% of Rider (~40%), C / C++ not set up. Go work:
`todos/languages/go-debugger-gaps-2026-12.md`.

- **Node / TS:** "Launch file" on `.ts` is broken on the Mac (no `tsx`,
  `ts-launch-needs-tsx.md`). Biggest gap: browser debugging (js-debug `pwa-chrome`) for
  the React portals and a server + client compound for Next.js (M). Deno works through
  js-debug (S). VS Code's terminal auto-attach is missing (M).
- **Bun:** hard. Bun's debugger speaks the WebKit inspector protocol, which js-debug
  can't attach to; VS Code uses Bun's own extension adapter. Possible in Neovim but L
  and fragile.
- **Rust:** works through rustaceanvim + codelldb (`lang.rust` extra). neotest's Rust
  adapter is off in `plugins/testing.lua` until rust-analyzer is installed. codelldb
  supports memory, disassembly and watchpoints; we have no UI for them.
- **Python:** unchanged from the table above.
- **C#:** unchanged; still never E2E-tested on the Mac.
- **C / C++:** `lang.clangd` not enabled; codelldb is already installed (via Rust).
