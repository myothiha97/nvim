## Guideline

- **Before doing anything with this config, read `rules.md` at the repo root FIRST.**
  It holds the discipline rules, the active config-freeze window, and links the
  change-gate (`neovim-config-change-gate.md`) that decides whether a requested
  change should happen at all. Apply that gate to every change request.
- Then read all the infos and instructions inside `docs/` and follow them closely.
  `docs/CLAUDE.md` is the canonical one; `docs/AGENTS.md` just points at it.

> This file is the canonical entry point for **every** AI agent, not only Claude.
> `AGENTS.md` at the repo root is a pointer here so that Codex and anything else
> looking for that filename lands in the same place. Keep it a pointer — two
> copies of these rules will drift, and an agent will then follow the stale one.

## State snapshot (verified 2026-12-04 against `main` bdbd198)

Read this first. Sections further down were written at their own dates and some
describe setups that have since changed; each one now says so where it matters.

- **Freeze SUSPENDED since 2026-11-11** (`rules.md`), and the palette closure with
  it. The performance and no-behaviour-change rules still apply to every change.
- **This file is gitignored** (`5ccaec4`). Edit it in place; no branch or PR.
- **Theme:** solarized-osaka, `TRANSPARENT = not vim.g.neovide` (transparent in
  the terminal since 2026-11-13, Neovide opaque). Background `#171716`
  (`reference.black_matte_color.medium_dark`, since 2026-11-09).
- **`<leader>cs`** is aerial.nvim (`lua/plugins/aerial.lua`, since 2026-10-27).
  The Trouble outline config in `trouble.lua` no longer owns that key.
- **`<leader>ss`** is plain `Snacks.picker.lsp_symbols` with a kind filter. The
  custom `lua/config/symbol-picker/` was never merged: WIP on branch
  `feat/symbols-picker`.
- **AI:** copilot.lua + NES (back on since 2026-09-30), CodeCompanion inline and
  chat both on `claude_code`, cursortab.nvim off until `<leader>an`. Avante and
  sidekick are disabled.
- **Added in November:** debugger in `lua/debugging/` for Go, Node, Python and C#
  (easy-dotnet); neotest + nvim-coverage (`testing.lua`); vim-dadbod for SQL
  buffers (`database.lua`).
- **E2E harness:** `scripts/e2e/` (README there). Latest run and report:
  `docs/advance-features/testing/e2e-report-2026-12-03.md`; known issues left on
  purpose: `todos/languages/known-issues-e2e-2026-12-03.md`. Debugger-only run after
  the Go gap work: `e2e-report-2026-12-18.md` (PR #149; its fixes merged as #148,
  edge cases in `scripts/e2e/suite_edge.py`).
- **Go debugger COMPLETE (2026-12-20, main 85248c2):** gaps #140-#147, E2E fixes
  #148, report #149, goroutine groups #150, user manual #151
  (`docs/advance-features/debugging/go-debugger-manual.md`). Nothing queued; left
  on purpose: U-INLINE-EDGE and U-FILTER-TITLE (cosmetic, in the 12-18 report),
  the `edge/data-bp-while-running` flake to watch, core dumps deferred.
- **Debugger scope (decided 2026-12-18 and 2026-12-20):** only Go gets new debugger
  work now; React is debugged in Chrome DevTools; Node/Python polish waits for a
  real project in them.
- **Per-language split DEFERRED (2026-12-20):** Go-only logic still sits in ~15
  shared `lua/debugging/` files behind "is this Go?" checks. Do NOT split it now:
  no visible gain while Go is the only language being enhanced. When Node or
  Python debugger work starts, do the behaviour-neutral split FIRST (Go files +
  per-language hooks, full E2E gate) and fix the README's "no language-specific
  branches" claim (F-README in `e2e-report-2026-12-18.md`).
- **Procedure for a new language's debugger (Node, Python, Rust...), follow it
  without asking the user for steps.** Each step is its own branch + PR:
  1. Read `lua/debugging/README.md`, `MAINTENANCE.md` (its §10 is outdated: the
     shared files are not language-neutral yet), `e2e-report-2026-12-18.md` and
     `docs/advance-features/debugging/vscode-go-gap-analysis-2026-12-15.md`.
  2. The behaviour-neutral per-language split above, gated by all E2E suites
     (REPEAT=3) against `main`.
  3. A gap analysis vs VS Code / JetBrains for that language; the user picks gaps.
  4. One PR per gap: language logic in its own files, shared features through
     hooks; E2E scenarios + negative controls + /perf-review + startup vs main.
  5. A deep real-user E2E run, findings reported before fixing, then a fixes PR.
  6. A user manual modelled on `docs/advance-features/debugging/go-debugger-manual.md`.

## File browser: oil.nvim (reverted to oil 2026-09-04)

`<leader>e` is **oil.nvim**, in `lua/plugins/oil.lua`. `<leader>E` is the same
command, kept so the muscle memory from the months oil spent on that key still
works. Oil still owns netrw, so it handles `:e <dir>`.

Oil opens as a **centred popup** on `<leader>e`. `USE_FLOAT` at the top of the
file is the one-word switch back to fullscreen-in-the-window.

**`nvim <dir>` opens the same box as `<leader>e`, in the same position
(2026-09-19).** It is `open_float` with the config's own `max_width` /
`max_height`, so geometry, path label, indent and the blank winbar row all come
from one place and the two modes cannot drift. Verified identical: both land on
the same screen rows and columns in a 100x26 pane.

The `VimEnter` hook lives in oil's `config` — oil owns netrw, so it is oil that
swaps its own directory buffer for a blank `[No Name]` one first. It is in
`oil.lua` deliberately: snacks.nvim already has exactly one `init`
(`lua/plugins/snacks.lua`), and a second snacks fragment defining one would
silently kill it. The hook is no longer gated on `USE_FLOAT`.

Three things differ from `<leader>e`, all because this is the screen you land on
rather than a panel over your work:

- **No backdrop.** Only a blank buffer sits behind it, so a dim would darken
  nothing.
- **A visible ring** (`OilStartupBorder`), a LINK to `SnacksPickerBorder` so
  every framed panel wears the same border and it tracks the picker rather than
  freezing a hex. `<leader>e` keeps its invisible border, because there the
  backdrop does the separating.

  Linked as a whole group rather than copying the fg. It makes no visual
  difference — `SnacksPickerBorder`'s background is `#001014`, the same as
  `NormalFloat`, so only the fg line is painted either way — but a link tracks
  the picker for free.

  A fg-only version was briefly blamed for the ring not appearing on
  2026-09-19. That was wrong: the ring was missing because the `winhighlight`
  never applied (see below), not because of any colour. `Normal`,
  `NormalFloat` and `config.ui.bg` all measure `#001014`.

  (2026-12-04: those `#001014` values are from the opaque teal build. Today
  `NormalFloat` and `SnacksPickerBorder`'s bg measure `#171716`, `Normal` has no
  bg because the theme is transparent, and the ring fg is `#333332`.)

  **WARN: SILENT FAILURE — the ring must be re-painted, not set once.** Oil
  applies its own `win_options` (including the invisible border) from a
  `BufEnter` autocmd *and* from `nvim_buf_call(bufnr, set_win_options)` during
  its render, so a set right after `open_float` is overwritten with nothing
  logged. It is painted from `FileType oil`, scheduled onto the next tick so it
  lands after oil's render, and re-fires on every directory change. `BufEnter`
  was tried first and never even captured the window: oil sets `filetype`
  *during* render, so at the first `BufEnter` the buffer is still untyped.
  Verified by reading `winhighlight` back out of the live window.
- **The window behind is blanked** (`number`, `relativenumber`, `signcolumn`)
  while the box is up. Without it the empty buffer's gutter prints a `1` beside
  the box, and that one digit is what made the screen read as "a popup over an
  empty page". Restored on `WinClosed` — these are WINDOW options and outlive
  the blank buffer, so leaving them off would give the first file opened there
  no line numbers.

**WARN: SILENT FAILURE — blank the window AFTER the float exists, never before.**
A new window inherits window-local options from the current one, so blanking
first hands `number = false` / `signcolumn = "no"` to the box as well. Measured
2026-09-19: the box rendered as `╭probedir` with the icons flush to the border,
losing the entry numbers *and* the left indent the path label aligns against.
Nothing errors.

### Four shapes tried and dropped the same day

Each looks like an obvious improvement and none survived contact:

1. **Snacks explorer fullscreen.** Needed `jump = { close = true }` *and*
   `auto_close = true` to get out of its own way — the first for confirming a
   file in the explorer, the second for a file opened from a picker stacked on
   top, which performs the jump itself so the explorer never sees a confirm.
2. **Snacks explorer as a left sidebar.** It takes a fixed 25% with a
   `min_width = 40` floor, and in a split tmux pane that floor stops scaling and
   squeezes the editor to nothing. Fullscreen has no split to divide.
3. **Restoring the last file edited in the directory** (VS Code / WebStorm
   style), via a per-root JSON record under `stdpath("state")`. Built, measured
   (`read()` 0.13 ms, `save()` 4.7 ms on exit) and removed by preference, not
   cost.
4. **Drawing the box by hand into a fullscreen Oil buffer.** Rejected on
   analysis: oil maps buffer LINES to directory entries and diffs them on `:w`
   to perform renames and deletes, so border characters cannot be real text. The
   extmark substitute also hits a documented wall — Nvim does not draw
   `virt_lines_above` on line 1 — and the side edges are per-line, so they
   cannot reach below the last entry. A float already is a box.

The snacks browser that held `<leader>e` from 2026-08-21 is **retired, not
deleted**: `lua/plugins/snacks-file-browser.lua` with `ENABLED = false`. It was
kept for a week of real use and worked, but never felt as smooth as oil. Flip
`ENABLED` back to `true` to revive it, and then give it a key other than
`<leader>e`. The telescope attempt at the same thing is parked the same way in
`lua/plugins/telescope-file-browser.lua` (`ENABLED = false`, which also keeps
telescope uninstalled). Do not revive either to "compare" without a reason.

Things a new session must know before touching `oil.lua`, `snacks.lua`, or the
two retired browsers:

- **TRANSPARENT AGAIN since 2026-11-13, by choice** (`TRANSPARENT = not
  vim.g.neovide` in `lua/colorschemes/solarized-osaka/init.lua`). The background
  value is `#171716` (`reference.black_matte_color.medium_dark` in
  `lua/config/ui.lua`) since 2026-11-09, not `#001014`. The two bullets below describe
  the opaque setup and are the reference for switching back. The oil backdrop
  effect they predict under transparency was not re-checked.
  **Neovide is always opaque** (`TRANSPARENT = not vim.g.neovide`, 2026-11-19):
  with no terminal behind it, every colourless background renders black. Its
  see-through look comes from `neovide_normal_opacity` in `lua/config/neovide.lua`.
- **The theme was OPAQUE from 2026-09-04, which is the precondition for
  everything below.** `transparent = false` lives in
  `lua/colorschemes/solarized-osaka/init.lua`; the background itself is
  `bg = candidates.teal_light` (**#001014**) at `lua/config/ui.lua:76`, which
  `on_colors` reads. **That is the background, confirmed 2026-09-19.** Read it
  at runtime from `Normal`'s bg, never by quoting a hex here.

  `reference.ghostty_background` (#031219) is Ghostty's own `background`
  setting. It *was* live for a while, and both this file and `ui.lua`'s own
  header went on claiming so after `bg` moved to the `candidates` ladder — so
  **treat any note quoting #031219 as the background as stale**, including the
  measurement annotations in `palette.lua`, which were taken against it.

  The editor no longer depends on the terminal, and Ghostty's opacity and blur
  reach only the window padding. **`transparent` must be an explicit `false` —
  the plugin's own default is `true`, so commenting the line out re-enables it.**
- **The oil popup backdrop is ON, and with an opaque background it is a real
  dim.** `USE_BACKDROP = true` in `oil.lua`, strength in `BACKDROP_BLEND`. The old
  "a backdrop renders as solid black" finding was true *because* of
  transparency — nothing to blend against — and that precondition is gone. The
  two settings are coupled: turning transparency back on turns this into a black
  sheet again. **Do not flip it off on the strength of the old note — ask first.**
- **Still never re-enable snacks' picker backdrop.** That one is not a
  preference, it is the mis-detection below.
- The whole-editor darkening behind popups is a **snacks transparency
  mis-detection triggered by another plugin's `winhighlight`**, not a browser bug.
  It is fixed by `backdrop = false` in two places in `snacks.lua`. Those two lines
  **stay**: telescope was one trigger and is gone, but the lazy.nvim UI
  (`Normal:LazyNormal`) is the other and ships with the config.
- **`snacks.explorer` is still enabled**, for the `<leader>r` tree sidebar only,
  with `replace_netrw = false`. That is deliberate: oil must keep netrw.
- **A picker list is VIRTUALLY scrolled, so native `<C-e>`/`<C-y>` are inert in
  it.** The buffer only holds the rows on screen and `list.top` maps a row to an
  item, so there is no text below the last line to scroll to — the keys are not
  being swallowed, they have nothing to move. `config/keymaps.lua` also skips any
  `^snacks_picker` float on purpose, so each picker window must answer for
  itself: bind them to `list:scroll()`, which is what the mouse wheel already
  calls there. Bound **picker-wide** in `snacks.lua` (`picker_scroll` +
  `list_scroll_down`/`list_scroll_up`), so every picker gets it, not just the
  explorer. Binding it on the picker window also matters for a second reason:
  the global handler scrolls the first focusable NON-picker float it finds, so
  with a picker open over the oil popup it scrolled OIL. A buffer-local mapping
  in the picker window takes precedence and fixes that too.
- **A picker has TWO windows, and keys bound on the list are unreachable from the
  input.** After typing a filter, focus sits in the input — where snacks binds
  `j`/`k` to list movement but leaves `h`/`l` as native text motion, so the tree
  walked but would not collapse/expand. Tree keys are now bound on both windows,
  **normal mode only**, so the prompt still types those letters while filtering.
  When adding a picker key, ask which window will have focus when it is pressed.
- **The oil path label is built once and rendered two ways** — as a border-title
  chunk list for the popup (`float.get_win_title`) and as a winbar string for a
  real oil window. Change `path_segments` / `SEPARATOR` and both follow. Its
  colours are `OilPathSegment` (copper, read from the syntax palette by role) and
  `OilPathSeparator`.
- **The popup's top three rows are load-bearing:** the border's top edge carries
  the path label (as the window title), the winbar under it is one space (the
  spacing), then the first entry. Swapping which of those two rows holds the text
  moves the spacing above the label — tried 2026-09-04 and reverted, so it is a
  small edit if it comes up again. The blank row cannot be an extmark: Neovim does
  not DRAW `virt_lines_above` on the first buffer line (measured, though
  `win_text_height` counts it), while a real blank line would be read as a rename
  to `""` when oil diffs the buffer on save.
- **Nothing per-directory can live in oil's `float.win_options`.** Oil re-applies
  that whole table on every navigation, so the constant blank `winbar` is fine
  there but a label would be overwritten. The label goes through
  `float.get_win_title`, which oil re-reads on every navigation.
- **Oil's border is invisible on purpose** (`OilFloatBorder`, fg = bg, remapped
  through `OIL_WINHIGHLIGHT` for oil's windows only). What separates the popup
  from the buffer under it is the backdrop dim, not a ring.

Full reasoning, measurements and the rejected alternatives:
[`notes/popup-backdrop-darkening-investigation.md`](notes/popup-backdrop-darkening-investigation.md)
and [`todos/snacks-explorer-as-file-browser.md`](todos/snacks-explorer-as-file-browser.md).

## Dashboard (2026-09-19)

Bare `nvim` shows the snacks dashboard; only `nvim <dir>` opens the explorer.
`preset.header` is plain text (`Welcome, Myo Thiha!`), overriding LazyVim's
six-line LAZYVIM ASCII block — this config is only *based* on LazyVim, so the
generic banner was wrong, and the art was the widest thing on screen while
saying nothing.

The block stays **centred**: `col` is deliberately unset, because nil is what
tells snacks to centre the panes in the window. Anchoring the whole pane left
with `col = 6` was tried on 2026-09-19 and reverted — only the greeting and the
cwd line were meant to move, not the pane. Do not reintroduce `col` to align
those two lines.

What aligns them is `align = "left"` plus `indent = 2`. The `indent` is the
non-obvious half: the keys section reserves a 2-cell icon column on every row,
and neither of these lines has an icon, so left-aligning alone leaves them two
cells left of every label beneath them.

Both lines are **function sections**, not the built-in `{ section = "header" }`,
for two reasons:

- `sections.header` hardcodes `padding = 2`, and a `padding` on the section spec
  does **not** override it — `D:resolve` only passes `indent`, `align` and
  `pane` down to generated items. Owning the item is the only way to control the
  gap.
- The cwd must re-read per render so it follows a `:cd` on a later
  `:lua Snacks.dashboard()`. A `%s`-formatted `preset` string is frozen at
  whatever the spec file held at load time.

`preset.header` is still the single place to edit the wording; the greeting
section reads it off `self.opts`.

**The spacing ratio is the point**: 1 blank line inside the greeting/path pair,
2 before the keys. They are one unit (who you are, where you are), so the gap
separating them must be smaller than the gap to the action list. The built-in
`sections.header` ships the inverse (`padding = 2` above a 1-blank gap), which
made the path read as a heading for the menu. Running them flush (`0` / `1`) was
tried on 2026-09-19 and was too tight.

## Syntax palette (retuned 2026-09-09, One Dark Pro roles since 2026-10-21, re-measured 2026-12-04)

**Settled, but no longer the frozen 2026-09-08 combination.** That freeze put
salmon on the warm side; it was replaced the next day. Apply the change gate
before reopening any colour. Open items are in
`todos/theme/syntax-palette-followups.md`.

**Live values are decided by `custom-latest` in
`lua/colorschemes/solarized-osaka/variants.lua`, not by this table and not by
comments in `palette.lua`.** That build is the authority; anything written down
elsewhere is a snapshot and drifts. To read the truth from a running editor:
`:lua =vim.api.nvim_get_hl(0,{name='@boolean',link=false})`

**Re-measured 2026-12-04** (headless `nvim_get_hl` on `main`). Since October the
live build moved to One Dark Pro style values for function, type, string, member
and parameter, and to warm greys for comments and the gutter. Rows marked
**(12-04)** were corrected that day; the September history stays in the notes.

| role | value | note |
| --- | --- | --- |
| body / `@variable` | `#b1bebf` | `body.brighter` again since 2026-09-24; was `body.tinted` `#a0b6b8` (09-21), `body.midpoint` `#a7b4b5`, and `#b1bebf` until 2026-09-09 |
| operators (`Operator`: `:=` `!=` `==` `<` `=>`) | `#b98f79` | `delimiter.warm_taupe` since 2026-11-24, 6.21:1 |
| separators (`@punctuation.delimiter`: `.` `,` `;` `:` `?.`) | `#8f9a9b` | `delimiter.separator_neutral` via the `separator` role since 2026-11-25, every language |
| brackets (`@punctuation.bracket`) | `#a9a88b` | `bracket.pale_yellow_dim` since 2026-11-25, 7.40:1, just under body. History: `#7f9195` 2026-09-09, `#96abd3` 2026-11-20 |
| HTML/JSX/TSX/Vue tag wrappers | `#b1bebf` | TRACKS body since 2026-09-09; was pinned to `base0` `#9eabac` |
| function / `@function.call` / `@property` / `@function.builtin` | `#61afef` | **(12-04)** `func.onedark_pro_func_blue` since 2026-10-21; declarations and calls share it (closed 2026-11-27). Was `#359ee9`. `@property` is unstyled and duplicates this |
| type | `#e5c07b` | **(12-04)** `type.high_contrast_warn_gold` since 2026-10-21; interfaces use it too (2026-11-26). Was `#2ac3de` |
| parameter (`@variable.parameter`) | `#e06c75` | **(12-04)** coral red; uses painted through vtsls/gopls semantic tokens (2026-11-26). Was the accent yellow |
| `@string.escape` / `@punctuation.special` / `@attribute` | `#baac0d` | `keyword.brighter`, the accent yellow |
| `@variable.member` | `#77c5b9` | **(12-04)** every language; `@variable.member.go` measures the same, so the old Go-only teal `#73daca` is gone. Was `#29a298` |
| boolean / `@constant` / `@number` | `#ed8e55` | `tokyonight_dim`; was amber `#d19c59` |
| keyword / `@keyword.import` | `#a17bcc` | violet; `import`/`export`/`from`/`package`/`use` live on it since the evening of 2026-09-24 |
| comment | `#7d7b77` | **(12-04)** warm `neutral` grey since 2026-11-08. Was `#5f767d` |
| gutter `LineNr` | `#5b5a56` | **(12-04)** same warm family as comments; stop rule is the gap to `comment` |
| `@string` / `Character` | `#9ece6a` | **(12-04)** green, `string.tokyonight_string_S51`. Was cyan `#29a298` |

### Panel and doc greys sit BELOW body text (2026-09-22)

Body text is the EDITOR's value and nothing else should reach it. The two
surfaces you read *around* the code each take their own rung of the same grey
axis, so a panel never reads as loud as the code:

| surface | value | rung | where |
| --- | --- | --- | --- |
| editor body | `#b1bebf` | `body.brighter` | `Normal` |
| file/folder names | `#adb7b7` | **(12-04 measured)** `base1`; was `body.tinted` `#a0b6b8`, and `body.base0` `#9eabac` before 2026-09-24 | `SnacksPickerDirectory`/`File`, `OilDir`/`OilFile` |
| LSP doc prose | `#9eabac` | **(12-04 measured)** `body.base0`; was `body.faded` `#919e9f` | `LspDocFloat` |

The order still holds on 2026-12-04: body > file names > doc prose.

All three read the rung by ROLE from `palette.variants.body`, never as a copied
hex, so one edit moves a surface. **The tree no longer tracks `body`** — retuning
`variants.lua` moves the editor only.

FILE AND FOLDER NAMES ARE ONE GREY, files and folders alike: the ICON carries the
type distinction in colour, the way the VS Code Material Icon theme does it.
Folder names took `Directory` blue (`#268bd3`) until 2026-09-22, the same blue
family as the folder icon beside them, so the two ran together.

**WARN: two traps here, both silent.** `fg` ONLY, never `link = "Normal"` — a
link drags Normal's BACKGROUND with it and paints over the cursor row and the
active-file band. And oil links `OilDirIcon` -> `OilDir`, so greying the name
greys the ICON with it; the icon is pinned to the blue FIRST, as its own
definition.

`body.faded` was tried for the file lists too and read as too faded for a name
you scan; the rung keeps that verdict and its numbers in `palette.lua`.

The LSP doc surface was RAISED the same day, from the theme's upstream `c.fg`
(`#839395`). That value had drifted **dE00 1.3** from the operator grey `#7f9195`
appearing in the same popup, which is below the just-noticeable threshold — hover
prose and operators were not similar, they were the same colour. Scored against a
measured glyph census of a real hover, the surface goes from 6.06:1 to 7.01:1 and
its worst-neighbour separation from dE00 1.3 to 5.0. **Do not go dimmer than
`faded`**: the next rung down is sub-AA and sits 5 L* off the comment colour.

(2026-12-04: the rule below was written for the September build. The live palette
now has yellow types, a yellow accent, orange booleans and red parameters on the
warm side, so re-measure before quoting it as satisfied or broken.)

**ONE ACCENT HUE ON THE WARM SIDE.** This is the rule that keeps being broken.
The warm side is now one dominant hue (the yellow) plus one low-dose accent
(`boolean`). Splitting the warm field across three hues is what gets rejected on
sight, not the amount of warm ink: the 2026-09-08 census measured total warm ink
as *identical* (31.86% of `api.ts`) either way.

Salmon vs yellow, measured honestly: yellow is the better single value (7.20:1
vs 5.62:1, wider worst-neighbour), salmon carries 30% less chroma at the same
dose. Salmon ran for one day and was dropped, because a dedicated member colour
floods object-literal files in TS/JS. Yellow won on both counts in daily use.

Roles fixed on 2026-09-08/09, all previously falling through to an alarm red or a
duplicate: `@variable.member` (its paint line had been commented out, so the role
was a silent no-op), `@constant` + `@constant.macro`, `@attribute` (decorators
rendered in `#db302d`, **byte-identical to `DiagnosticError`**), `@string.escape`
(2.87:1, the lowest contrast in the palette), `@function.builtin` (builtin calls
were accent-coloured while user calls beside them were blue), and Terraform/HCL
attribute names (keys and values were one colour).

Still unstyled and duplicating another role: `@property` (= `Function`, which is
why YAML keys are function-blue).

Full role tables, candidate verdicts and measurements:
[`notes/palette-reference.md`](notes/palette-reference.md); deep archive in
[`notes/syntax-palette-decisions.md`](notes/syntax-palette-decisions.md);
follow-up history in
[`todos/theme/syntax-palette-followups.md`](todos/theme/syntax-palette-followups.md).

**All three are HISTORICAL.** They stop at the salmon build and each now carries
a banner saying so. Their reasoning and measurements still hold and are worth
reading; their "which value is live" claims do not. The table above is the only
reconciled snapshot, and a running editor is the only authority.

**The 2026-09-24 string, key, escape and import work** was parked as `custom-v4`
plus the A/B builds `custom-swap` .. `custom-swap-6`. Green strings came back
LIVE on 2026-10-06 (`string.tokyonight_string_S51`, measured `#9ece6a`), so the
"back on cyan strings" note that stood here is history. Record and every
measurement: [`notes/string-and-member-colours.md`](notes/string-and-member-colours.md).

## Copilot NES (2026-10-04)

`lua/plugins/copilot.lua` is tuned toward VS Code-style Next Edit Suggestions.
Full record, verified plugin facts and the restart checklist:
[`notes/copilot-nes.md`](notes/copilot-nes.md). Read it before touching the file.

- **Order in `config` is load-bearing.** `require("copilot-lsp").setup()` and the
  `nes.request_nes` wrap must both run BEFORE `require("copilot").setup()`.
  Moved after it, both fail silently: `nes/ui.lua` keeps the old thresholds and
  the debounced caller keeps the unwrapped `request_nes`.
- **copilot.lua's `opts.nes` only reads `enabled` and `keymap`.** Thresholds or
  `auto_trigger` there are silently ignored. NES debounce is
  `vim.g.copilot_nes_debounce`, read once at LSP start.
- **The toggle (`<leader>ad` / `<M-k>`) gates every NES request and cancels
  pending ghost-text requests, but the server keeps running on purpose** (better
  context on re-enable; sync traffic does not use the Free plan quota). Do not
  "fix" that by stopping the server without asking.
- **No insert-mode `<Esc>` map, on purpose.** `InsertLeave` already dismisses
  ghost text; a `feedkeys("<Esc>")` map broke macro replay. NES surviving `<Esc>`
  into normal mode is intended (`<Tab>` accepts there).
- **The `CursorHold` NES trigger is deduped per `changedtick` + cursor line**,
  not column: `<Esc>` moves the cursor one column and would bring a dismissed NES
  back. Matching VS Code's stricter "only after a recent edit" rule was offered
  and declined.
- After every `:Lazy update`, re-check the toggle: the request wrap and render
  gate patch internal copilot-lsp functions.

## Silent-failure surfaces — read before debugging "my change did nothing"

Twenty-one places in this config accept a wrong value and **do nothing** rather than
erroring: unresolved picker action names get typed as keystrokes, an action name
matching a snacks built-in replaces it everywhere, spelling out a layout `box`
drops the preset's overrides, `virt_lines_above` on line 1 renders nothing while
still being counted, `transparent` re-enables itself when the line is deleted, a
duplicate key in a Lua table silently keeps the last one, and so on. Each is
marked in code with `-- WARN: SILENT FAILURE`.

- List them: `:TodoLocList keywords=WARN` or `rg "WARN: SILENT" lua/`
- Full explanations, with what each one actually broke:
  [`notes/silent-failure-surfaces.md`](notes/silent-failure-surfaces.md)

**The rule that comes out of it:** in these areas a clean test result proves
nothing unless the test can also detect the broken state. Run the check once
against a deliberately broken version first; if it cannot tell the two apart, it
is worthless. Several checks reported "working" for both the fixed and broken
config during the session that produced this list.

## Two structural traps in this config (read before editing plugin specs)

**One `init`/`config`/`opts`-function per plugin, across ALL spec files.**
lazy.nvim chains the fragments of a plugin through `__index`, so for a
single-valued key only the LAST fragment wins, and fragments are ordered by module
name. This silently broke things for weeks: `lua/plugins/snacks-file-browser.lua`
defined an `init` for `folke/snacks.nvim`, sorts after `lua/plugins/snacks.lua`,
and therefore killed snacks.lua's `init` entirely — no `SnacksPickerMatch`, indent
guides stuck on the theme's near-invisible colour, and `SnacksExplorerActiveFile`
undefined, so the explorer's active-file band did nothing at all. Nothing errored.

The same applies to `enabled`: an `enabled = false` in one fragment disables the
whole plugin, which is why `snacks-file-browser.lua` gates its `keys` and `init`
on a local flag and sets **no** `enabled` key. When a second spec file for a
plugin needs disabling, make the key ABSENT (`init = FLAG and function() … end or
nil`) — an `init` that merely returns early still wins the lookup.

**One background colour, in `lua/config/ui.lua`.** The colorscheme's `on_colors`
reads it and assigns `bg`, `bg_float`, `bg_sidebar` and `bg_popup` from it, so
every panel matches the editor. Two traps there, both measured: `bg_statusline`
is *not* the statusline/winbar key (the theme writes `StatusLine = { bg =
c.base03 }` directly and links `WinBar` to it, so `WinBar` is handled in
`on_highlights` instead), and anything needing the background at runtime should
read `Normal`'s `bg` rather than requiring the module.

## Deep config review (queued 2026-09-09, phases 1-4 DEFERRED)

**Status 2026-12-04:** phase 0 (baseline, startup 47 to 49 ms) was done on
2026-10-26, the Sept/Oct audit findings were recorded in
`todos/deep-config-review-findings.md` and fixed in `5d3662f`, and phases 1 to 4
were deferred the same day (`1ca4e7d`). This is no longer "the next session"
unless the user picks it up. If it resumes: **read
[`todos/deep-config-review.md`](todos/deep-config-review.md) and continue at
phase 1. Do not improvise a different approach; the plan exists because the last
attempt was too shallow.** The 2026-12-03 E2E run tested behaviour; it is not a
line-by-line read and does not replace these phases.

Context, so nothing needs re-explaining:

- On 2026-09-09 a **pattern sweep** was run over the config — grep for a fixed
  list of failure classes plus a startup measurement. It found nothing critical
  **within that scope**, but it covered only ~800 of 12,613 lines (~5%), never
  opened the four biggest live files, and did no correctness review at all. Its
  findings are in [`todos/config-audit-2026-09-09.md`](todos/config-audit-2026-09-09.md),
  which leads with its own scope caveat.
- The real review is **4 sessions, ~10,400 lines** after skipping what sits
  behind disable-gates. Per-file targets, the phase-0 baseline step, and the repo
  traps that produce confident wrong findings are all in the plan.
- Findings go to `todos/deep-config-review-findings.md`. **Findings, not fixes** —
  fixing is a separate agreed pass.
- Baselines already measured, do not re-derive: startup **~50 ms** headless
  (slowest entry `require('config.lazy')` at 23.7 ms); exactly one `<MouseMove>`
  handler, one `CursorMoved`/`CursorMovedI` pair, two `CursorHold`, and no
  `WinScrolled`/`TextChanged`/`InsertCharPre` outside disabled plugins.

Also outstanding, smaller: **`README.md` is stale** in six specific ways, listed
at the end of the sweep todo (four dead theme hexes, palette described as closed,
LSP debounce `300` vs the real `200`, `<C-k>` vs `<M-k>`, Copilot presented as
active and its subscription listed as a requirement). The last two became true
again when Copilot was re-enabled on 2026-09-30; re-check the rest before fixing.

## One loose end from the freeze session (review by ~2026-12-31)

LOW priority, non-blocking. The pre-freeze build-out is committed + pushed; this is the
only thing not yet eyeballed. Do it casually next time you open one of these files — it is
NOT a reason to reopen the frozen config. (Still open on 2026-12-04; the freeze itself is
suspended since 2026-11-11, so the "review by" date is only a reminder.)

### Actually left to verify — only the NEW DevOps filetypes

- [ ] `.tf` (Terraform) — open one, `:LspInfo` shows `terraform-ls` attached, hover/complete works.
- [ ] `Dockerfile` — `:LspInfo` shows `dockerls`, hover works.
- [ ] helm chart (`templates/*.yaml` or `values.yaml`) — `helm-ls` attaches.
- [x] `.yaml` — already confirmed working.

If a server doesn't attach: `:Mason` → find it → press `i` to reinstall. It's isolated to
that filetype and can't affect anything else.

### NOT a concern (no action needed)

- **TS/JS/Python/Go LSP** (hover / go-to-def / completion): the freeze session never touched
  `lsp.lua` or `blink-cmp.lua`, so their behavior is unchanged from the already-
  production-validated state. "Only tested on a small lua/tsx file" just means *not re-tested* —
  the config they run on didn't change, so there is nothing that could have regressed.
- **TS/JS/etc. format-on-save** (prettierd): this *was* changed, but it was verified to produce
  byte-identical output for files with a project `.prettierrc` (your production repos) — confirmed
  safe, no team git-diff churn.

**Bottom line:** the only genuinely-unverified thing is whether `terraform-ls` / `dockerls` /
`helm-ls` attach on real files. High-impact areas (daily languages) are untouched or proven-safe.

## Local Rules (from the old .claude/CLAUDE.md)

### Branch and PR flow (2026-11-11)

- Never make changes directly on `main` or `dev`.
- Every feature, fix or config update, by an agent or by the user, gets its own
  new branch cut from `main`. Commit there, push, and open a PR to `main`.
- Cut the branch from `origin/main` in a git worktree, so the live config and the
  running nvim are not touched.
- This rule decides WHERE changes go, not WHEN to commit: config code still waits
  for the user's go-ahead before committing.

Also recorded in `rules.md` rule 4 and `docs/CLAUDE.md`.
