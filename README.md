<div align="center">

# Neovim PDE - Personal Development Environment

**An IDE layer built in Lua on top of [LazyVim](https://github.com/LazyVim/LazyVim).**

_Debugger, test runner, database client, structure view and AI next edits in one terminal editor._

`~50ms cold start` · `Go · TypeScript/Node · Python · C#` · `Neovim 0.12+` · `pinned plugins`

</div>

---

## Why a PDE, not a dotfile

LazyVim is the base and plugin manager. On top of it sit ~25,000 lines of Lua:
a custom debugger GUI, test tooling, and design notes for every non-obvious
decision.

The goal is the full **edit → navigate → test → debug → inspect** loop of a GUI
IDE, inside the terminal, at Neovim's speed. Go first, TypeScript/Node second,
Python and C# supported.

### Why not just use an IDE?

Because every feature here is still **keyboard-driven**. The debugger, test
results, structure view, database and AI edits all have keys, and work with the
same motions, registers and macros as your code. The mouse works too, but it is
optional.

- **One editing model everywhere.** Panels and file trees are buffers, so your
  motions work in them too. No Vim-emulation gaps.
- **Speed.** ~50 ms to start. Heavy tools load only when used.
- **Full ownership.** Every behaviour is readable Lua in this repo, not a
  settings screen.
- **Terminal-native.** Runs beside tmux, shells and CLI agents, locally or over
  SSH.

---

## What's inside

### 🐞 Debugger: `lua/debugging/`

**Go** (Delve), **Node/JS/TS** (js-debug), **Python** (debugpy) and **C#**
(easy-dotnet, native arm64 netcoredbg) on nvim-dap, with a custom GUI:

- VS Code-style control bar, with Run Again and the exit code when the program ends.
- A stable layout: the console opens on start, Variables and Call Stack on the
  first stop, then nothing moves.
- Click the gutter for breakpoints. Conditions, hit counts, log points and
  function breakpoints persist per project.
- State-aware right-click menu, value on hover, copy value, and REPL completion.
- Launch helpers: npm scripts, attach to `9229`, `python -m`, Django, .NET
  launch profiles, and Debug Test from the test runner.

Reference: [`lua/debugging/README.md`](lua/debugging/README.md) ·
upkeep: [`lua/debugging/MAINTENANCE.md`](lua/debugging/MAINTENANCE.md)

### 🧪 Test runner and coverage: `lua/testing/`

neotest for **Go**, **Vitest**, **Jest**, **pytest** and **.NET**, plus:

- Pass/fail marks at the end of the test line.
- A JetBrains-style **Test Results panel** with failure output and durations.
- Rerun failed, per-project **test history**, and jump test ⇄ implementation.
- **Coverage** in the gutter, from your runner's own report.
- **Project settings** picked up automatically: `.env.test` / `.envrc`, the
  Jest/Vitest command from `package.json`, and `go test` flags from a Makefile,
  Taskfile or justfile.

Guide: [`docs/advance-features/testing/neotest-guide.md`](docs/advance-features/testing/neotest-guide.md)

### 🧠 Code intelligence

- LSP per language, tuned for big repos: 200 ms edit debounce, capped tsserver
  heap, and `$HOME/.git` never used as a workspace root.
- **blink.cmp** completion: LSP, snippets, path and buffer.
- Hover docs, inlay hints for parameter names only, error-only inline
  diagnostics, and `<leader>cL` to restart LSP without losing edits.
- Format on save with **conform.nvim**.

### 🧭 Navigation, structure and search

- **Structure view** (`<leader>cs`): aerial with JetBrains-style icons, Go
  methods nested under types, React-aware rows. Runs only while open.
- **Snacks picker** for files, grep and symbols, **Snacks explorer** as a tree
  sidebar, and **oil.nvim** to manage files by editing a buffer.
- **grug-far** search-and-replace, **Trouble** quickfix views, quickfix marks
  that survive restarts, and treesitter textobjects.

### 🗄️ Database

vim-dadbod UI on `<leader>D`, with SQL completion. Loads only when opened.

### 🤖 AI in the editor

- **copilot.lua** ghost text and **copilot-lsp** next edit suggestions (`<Tab>`
  applies multi-line edits).
- **cursortab**: Cursor-Tab-style next edits on hosted Mercury or local Zeta-2.1.
- **CodeCompanion** inline ask and chat, backed by Claude Code.
- A **prompt-copy system** (`<leader>ac…`) for external CLI agents.

Everything AI loads on first use.

### 🔀 Git and editing

- gitsigns hunks, diffview, blame floats, and `gn` / `gN` between changed files.
- In-buffer Markdown rendering, async folding, multi-cursor, surround and
  VSCode-format snippets.

---

## Engineering principles

One rule: **nothing expensive runs on the hot path.** A feature must cost
effectively `0ms` per keystroke, cursor move and redraw. Heavy tools load on
first use, so an unused feature costs nothing.

The rules are enforced: plugin versions are pinned, `:Lazy update/sync/restore`
is blocked in Lua, and every change gets a performance review before commit.

> Rules: [`rules.md`](rules.md) · performance:
> [`notes/safe-config-editing-guide.md`](notes/safe-config-editing-guide.md) ·
> upkeep: [`docs/maintenance/config-maintenance-guide.md`](docs/maintenance/config-maintenance-guide.md)

> **For Claude Code / AI agents:** read [`rules.md`](rules.md) first, then
> [`docs/CLAUDE.md`](docs/CLAUDE.md), before changing anything.

---

## Under the hood

| Category         | Plugin                                                                                                     |
| ---------------- | ---------------------------------------------------------------------------------------------------------- |
| **Completion**   | blink.cmp: LSP · snippets · path · buffer (+ dadbod in SQL, debug REPL)                                    |
| **AI**           | copilot.lua + copilot-lsp (NES) · cursortab.nvim · CodeCompanion on Claude Code · prompt-copy system       |
| **Debugging**    | nvim-dap + nvim-dap-ui, custom GUI in `lua/debugging/` · Delve · js-debug · debugpy · easy-dotnet          |
| **Testing**      | neotest (golang · vitest · jest · python · easy-dotnet) + custom panel and history · nvim-coverage         |
| **Database**     | vim-dadbod · vim-dadbod-ui · vim-dadbod-completion                                                         |
| **File nav**     | oil.nvim (`<leader>e`) · Snacks picker · explorer (`<leader>r`) · dashboard · terminal                     |
| **Code nav**     | aerial · Snacks LSP symbols · Trouble · treesitter textobjects                                             |
| **Git**          | gitsigns · diffview.nvim · custom blame floats                                                             |
| **Search**       | grug-far                                                                                                   |
| **Multi-cursor** | vim-visual-multi                                                                                           |
| **Folding**      | nvim-ufo (treesitter + indent, async)                                                                      |
| **Formatting**   | conform.nvim: prettierd · goimports/gofumpt · shfmt · mbake                                                |
| **Markdown**     | render-markdown.nvim · Obsidian (`<leader>ui`) · markdown-preview.nvim                                     |
| **UI**           | lualine · bufferline · noice (cmdline only) · fidget · which-key                                           |
| **Theme**        | solarized-osaka, customized (see [Theme](#theme))                                                          |

---

## Language Support

| Language           | Status       | Notes                                                                    |
| ------------------ | ------------ | ------------------------------------------------------------------------ |
| TypeScript / React | Daily driver | `vtsls`, tsserver heap `3072`; js-debug; Vitest and Jest                 |
| Go                 | Daily driver | `gopls`, `goimports`, `gofumpt`; Delve; neotest-golang                   |
| Python             | Enabled      | `basedpyright` + `ruff`; debugpy; pytest; `venv-selector.nvim`           |
| C# / .NET          | Enabled      | easy-dotnet.nvim: Roslyn LSP, launch profiles, xUnit / NUnit / MSTest    |
| SQL                | Enabled      | dadbod completion                                                        |
| JSON               | Enabled      | LazyVim JSON extra + `prettierd`                                         |
| YAML               | Enabled      | `yamlls`                                                                 |
| Docker             | Enabled      | `dockerls`                                                               |
| Terraform          | Enabled      | `terraform-ls`                                                           |
| Helm               | Enabled      | `helm-ls`                                                                |
| Shell              | Enabled      | `shfmt`                                                                  |
| Rust               | Deferred     | Installed, but loads only on Rust/Cargo files                            |

Go and Python never treat `$HOME/.git` as a workspace, so loose files do not
trigger a home-directory scan. Go stdlib and module-cache files reuse the running
gopls.

---

## Key Bindings

> Leader is `<Space>`. `<M-…>` keys come from Ghostty's macOS Cmd/Option layer.

<details open>
<summary><b>Navigation &amp; search</b></summary>

| Key                         | Action                                                                    |
| --------------------------- | ------------------------------------------------------------------------- |
| `<leader><leader>`          | Smart finder (recent + buffers + files)                                   |
| `<leader>ff` · `<leader>fi` | Find files: root · current dir                                            |
| `<leader>fp`                | Switch project                                                            |
| `<leader>r`                 | Toggle Snacks explorer (tree sidebar)                                     |
| `<leader>e`                 | Oil file manager (centred popup; edit the buffer to rename/create/delete) |
| `<leader>E`                 | Same as `<leader>e`, kept for muscle memory                               |
| `<leader>sl`                | Grep within current file                                                  |
| `<leader>sf` · `<leader>sF` | Search & replace: project · current file                                  |
| `<leader>sr` · `<leader>sR` | Rename word under cursor: file · project                                  |
| `gd`                        | Goto definition (skips node_modules & re-imports)                         |
| `[f` · `]f`                 | Prev · next function                                                      |
| `<M-f>`                     | Highlight word under cursor                                               |

</details>

<details>
<summary><b>Code navigation: aerial, Trouble &amp; quickfix</b></summary>

| Key                         | Action                                                       |
| --------------------------- | ------------------------------------------------------------ |
| `<leader>cs`                | Symbols outline (aerial), opens collapsed                    |
| `l` · `s` (in the outline)  | Expand a row or jump to it · scroll the code to the symbol   |
| `<leader>ss`                | LSP symbol picker                                            |
| `<leader>uB`                | Toggle the aerial breadcrumb in the statusline (off)         |
| `<leader>cc` · `<leader>ce` | Quickfix · location list (Trouble)                           |
| `<leader>m`                 | Mark line/selection into quickfix (persists across restarts) |
| `<leader>cx`                | Clear quickfix list                                          |
| `<leader>bu`                | List unsaved buffers (jump / save)                           |
| `<leader>cd`                | Line diagnostics (focusable)                                 |
| `<leader>cL`                | Restart the buffer's LSP servers, keeps unsaved edits        |

</details>

> Guide: [`notes/reading-codebases-with-neovim.md`](notes/reading-codebases-with-neovim.md)
> (reading an unfamiliar codebase with these tools).

<details>
<summary><b>Editing</b></summary>

| Key                         | Action                                                      |
| --------------------------- | ----------------------------------------------------------- |
| `<Tab>`                     | Accept next edit → focus float → jumplist forward           |
| `<M-d>`                     | Add next occurrence (multi-cursor)                          |
| `<M-/>`                     | Toggle comment (line / selection)                           |
| `ys` · `ds` · `cs` · `s` (visual) | Surround                                              |
| `zm` · `zn`                 | Toggle all folds: keep current open · fold all              |
| `zR` · `zM` · `zv`          | Open all · close all · toggle function folds                |
| `<leader>uh`                | Markdown: raw ⇄ rendered · elsewhere: inlay hints on / off  |
| `<leader>ui`                | Open Markdown in Obsidian                                   |
| `K` · `<M-i>`               | Hover docs · signature help                                 |

</details>

<details>
<summary><b>Testing &amp; coverage</b></summary>

| Key                           | Action                                                      |
| ----------------------------- | ----------------------------------------------------------- |
| `<leader>tr` · `<leader>tt`   | Run nearest test · run file                                 |
| `<leader>tT` · `<leader>tF`   | Run all · rerun failed                                      |
| `<leader>td`                  | Debug nearest test                                          |
| `<leader>ts` · `<leader>tO`   | Summary tree · Test Results panel                           |
| `<leader>to`                  | Show output                                                 |
| `<leader>tD`                  | Discover all project tests                                  |
| `<leader>th` · `<leader>tH`   | Test history: all runs · test at cursor                     |
| `<leader>tX`                  | Clear this project's test history                           |
| `<leader>tx`                  | Toggle test UI (marks and panels)                           |
| `<leader>tj`                  | Jump test ⇄ implementation                                  |
| `<leader>tcf` · `<leader>tca` | Coverage: run file · run all                                |
| `<leader>tcc` · `<leader>tcx` | Coverage: load and show report · clear                      |
| Right-click (test file)       | Run Test · Debug Test · Run File Tests · Show Test Output   |

</details>

<details>
<summary><b>Debugging</b></summary>

| Key                                       | Action                                                        |
| ----------------------------------------- | ------------------------------------------------------------- |
| `<leader>dc`                              | Start / continue                                              |
| `<leader>dd` · click the gutter           | Toggle breakpoint (saved per project)                         |
| `<leader>dn` · `<leader>dh` · `<leader>dL` | Breakpoint condition · hit count · log point                 |
| `<leader>db` · `<leader>dD`               | Disable this breakpoint · mute all                            |
| `<leader>dm` · `<leader>dM`               | Breakpoint list: file · project                               |
| `<leader>dB` · `<leader>dX`               | Clear breakpoints: file · project                             |
| `<leader>do` · `<leader>dO` · `<leader>dI` | Step over · step out · smart step into                       |
| `<leader>dC`                              | Run to cursor                                                 |
| `<leader>dR` · `<leader>dt` · `<leader>dl` | Restart · terminate · run last                               |
| `<leader>de`                              | Evaluate name or selection                                    |
| `<leader>du`                              | Toggle debug panels                                           |
| `<leader>dv` · `dG` · `dW` · `dp`         | Focus Variables · Call Stack · Watches · Breakpoints          |
| Right-click                               | Debug menu for the clicked line                               |

Full reference: [`lua/debugging/README.md`](lua/debugging/README.md).

</details>

<details>
<summary><b>AI &amp; Copilot</b></summary>

| Key                            | Action                                                                   |
| ------------------------------ | ------------------------------------------------------------------------ |
| `<M-k>` · `<leader>ad`         | Toggle Copilot suggestions                                               |
| `<C-j>`                        | Trigger / cycle suggestion                                               |
| `<C-;>`                        | Accept suggestion + trigger next                                         |
| `<M-w>` · `<M-l>`              | Accept word · line                                                       |
| `<M-]>` · `<M-[>`              | Cycle suggestions                                                        |
| `<leader>aS` · `<leader>aR`    | Copilot status · restart                                                 |
| `<leader>an`                   | cursortab next-edit on/off (`<Tab>` accepts / jumps)                     |
| `<leader>aN`                   | cursortab provider: Mercury (hosted) ⇄ Zeta-2.1 (local llama-server)     |
| `<C-l>`                        | Accept blink completion item                                             |
| `<leader>ab` · `<C-b>`         | Toggle blink completion menu                                             |
| `<leader>as` · `<leader>al`    | Copy file path · path:line (visual: line range) for CLI agents           |
| `<leader>acc` · `aca` · `ace`  | Prompt: commit · codebase analysis · explain file                        |
| `<leader>acs` · `acd` (visual) | Prompt: explain symbol · explain selection                               |
| `<leader>acf` · `acr`          | Prompt: refactor · pre-commit review                                     |
| `<leader>aci`                  | Prompt: interactive picker (template or freeform + one-off instruction)  |
| `<leader>ai`                   | CodeCompanion inline ask (line / selection)                              |
| `<leader>aa` · `<leader>af`    | CodeCompanion chat: agentic · plain                                      |
| `<leader>ae`                   | Add line / selection to chat                                             |

</details>

<details>
<summary><b>Git</b></summary>

| Key                           | Action                                           |
| ----------------------------- | ------------------------------------------------ |
| `gn` · `gN`                   | Next · previous changed file                     |
| `]c` · `[c`                   | Next · previous hunk                             |
| `ghs` · `ghr`                 | Stage · reset hunk (visual: selected lines)      |
| `ghp`                         | Preview hunk                                     |
| `<leader>ghS` · `<leader>ghR` | Stage · reset buffer                             |
| `<leader>ghu`                 | Undo stage hunk                                  |
| `<leader>ghb`                 | Toggle inline blame                              |
| `<leader>gd`                  | Toggle diff view                                 |
| `<leader>gl` · `<leader>gL`   | File history: current file · repo                |
| `<leader>gf`                  | File history (open commit diff on enter)         |
| `<leader>gw` · `<leader>gb`   | Git who (compact blame) · blame line (full diff) |

</details>

<details>
<summary><b>General</b></summary>

| Key                       | Action                                                          |
| ------------------------- | --------------------------------------------------------------- |
| `<C-s>`                   | Save                                                            |
| `<C-->`                   | Terminal (bottom split)                                         |
| `<C-d>` · `<C-u>`         | Half-page scroll + recenter                                     |
| `<C-e>` · `<C-y>`         | Scroll popup / picker list, else viewport                       |
| `<Up>` · `<Down>`         | Scroll editor viewport down · up one line (off by default)      |
| `<Right>` · `<Left>`      | Scroll editor viewport right · left one column (off by default) |
| `<leader>uv`              | Toggle arrow-key scrolling                                      |
| `<leader>uH`              | Toggle mouse-hover docs                                         |
| `<leader>uj` · `<leader>uk` | Inspect position · inspect treesitter tree                    |
| `<leader>D`               | Database UI (toggle)                                            |
| `<leader>M`               | Mason (toggle)                                                  |
| `<leader>L` · `<leader>R` | Restart Neovim · Lazy log                                       |

</details>

---

## Performance

Every setting below exists to keep keystrokes and redraws cheap.

**Killed on the hot path**

- `matchparen` off
- Snacks `words` · `scope` · `indent` · `scroll` · `animate` off
- treesitter-context off; treesitter stays on up to 1.5MB (see `notes/large-file-performance.md`)
- LSP semantic tokens and `document_color` off; no diagnostics in insert mode;
  inline text for errors only
- lualine refresh throttled to 400ms (tabline/winbar 1000ms), no git-diff component
- LSP `debounce_text_changes = 200ms` for every server
- noice limited to the cmdline; python/ruby/perl/node providers off
- aerial runs only while visible
- Copilot, cursortab, CodeCompanion, neotest, nvim-dap, dadbod and easy-dotnet
  load on first use

**Disabled by decision** (do not re-add without a reason):

> flash · harpoon · spectre · avante · sidekick · telescope ·
> treesitter-context · nvim-lint · persistence · mini.\* · friendly-snippets

**Accepted on purpose**: bufferline, at ~1.4 ms per keystroke with 5 buffers.
Toggle it with `ENABLED` in `lua/plugins/bufferline.lua`.

**Version freeze**: `:Lazy update/sync/restore` is blocked
(`lua/config/lazy-freeze.lua`). Unlock one session with `NVIM_LAZY_UNLOCK=1 nvim`.
Details: [`notes/config-freeze-policy.md`](notes/config-freeze-policy.md).

---

## Theme

`solarized-osaka` with one file of overrides: transparent in the terminal,
opaque in Neovide. `:colorscheme solarized-osaka-original` shows upstream for
comparison.

The live build is `custom-latest` in
`lua/colorschemes/solarized-osaka/variants.lua`; `-custom-v1` to `-custom-v4` are
frozen snapshots. No hex values here, because they drift. Read one live:

```vim
:lua =vim.api.nvim_get_hl(0, { name = "@boolean", link = false })
```

The background is set once in `lua/config/ui.lua` and shared by every panel.

History: [`notes/palette-reference.md`](notes/palette-reference.md),
[`notes/syntax-palette-decisions.md`](notes/syntax-palette-decisions.md),
[`notes/string-and-member-colours.md`](notes/string-and-member-colours.md)
(reasoning still holds, hex values may not).

---

## Snippets

VSCode JSON format in `snippets/`, served by blink.cmp (no LuaSnip).
`package.json` maps each file to a filetype.

- `js-ts/es6-javascript.json`: ES6, console, functions, loops, classes
- `js-ts/typescriptreact.json`: React hooks and JSX
- `go/go.json`: package, errors, tests, http, json
- `python/python.json`: functions, classes, dataclasses, TypedDict, pytest

---

## Layout

```
init.lua            bootstrap
lua/config/         options · keymaps · autocmds · lazy · lazy-freeze · mouse-hover · ai-prompts · quickfix persistence
lua/plugins/        one file per plugin (disabled specs kept for reference)
lua/debugging/      debugger GUI and per-language setup (see its README)
lua/testing/        test panel, history, marks, coverage, test ⇄ implementation jump
lua/colorschemes/   theme (palette.lua = roles, init.lua = groups, variants.lua = builds)
colors/             `:colorscheme` entry points for the builds
after/queries/      treesitter query extensions
scripts/            palette measuring tools · E2E test harness
snippets/           VSCode-format snippets
rules.md            discipline rules for changing the config
notes/              guides and design history
todos/              backlog by subject
docs/               agent instructions · feature guides · maintenance guide
```

---

## Documentation

- [`docs/advance-features/INDEX.md`](docs/advance-features/INDEX.md): guides per feature area
- [`docs/maintenance/config-maintenance-guide.md`](docs/maintenance/config-maintenance-guide.md): keeping the config healthy
- [`lua/debugging/README.md`](lua/debugging/README.md) · [`MAINTENANCE.md`](lua/debugging/MAINTENANCE.md): the debugger and how to fix it after updates
- [`notes/`](notes/): workflow guides and theme history
- [`todos/`](todos/README.md): the backlog

---

## Requirements

Neovim **0.12+**, a Nerd Font, `ripgrep`, `fd`, and language tools via Mason.
Optional:

- **Copilot:** a GitHub Copilot subscription.
- **cursortab:** `$MERCURY_AI_TOKEN`, or a local `llama-server` with Zeta-2.1.
- **CodeCompanion:** Claude Code.
- **C# / .NET:** the .NET SDK.
- **Markdown:** Obsidian for `<leader>ui`.

Tuned for [Ghostty](https://ghostty.org) on macOS. It works elsewhere, but some
`<M-…>`/`<D-…>` keys assume Ghostty's key encoding.
