# Shape snacks explorer into the telescope-browser experience

Direction chosen 2026-08-21 (~03:00), built the same day. Implemented in
`lua/plugins/snacks-file-browser.lua`.

**Outcome 2026-08-28: KEPT and merged to `main`.** A week of daily use with no
bugs in the main flows (navigate, filter, open, CRUD). Not exhaustively tested,
so treat a future oddity as a bug to report rather than proof the approach is
wrong.

**REVERSED 2026-09-04: RETIRED, `<leader>e` is oil.nvim again.** Nothing below
turned out to be wrong — the browser did everything it says it does. It simply
did not feel as smooth as oil in day-to-day use, which is the one thing a week of
bug-hunting could not settle. `ENABLED = false` in
`lua/plugins/snacks-file-browser.lua` unbinds it and stops the startup hook; the
code is untouched and the flag is the only thing to flip to bring it back (with a
key other than `<leader>e`).

**PARTLY SUPERSEDED 2026-09-19: the startup case is the snacks explorer again,
by a different route.** `nvim <dir>` now opens the `<leader>r` TREE explorer
fullscreen (`jump = { close = true }`, so a file closes it and a directory does
not), called from oil's existing `VimEnter` hook in `lua/plugins/oil.lua`. This
file's flat, telescope-shaped browser stays retired at `ENABLED = false` — the
request was for the tree, not for this UI, so nothing here was revived and the
`init`-collision trap below was never touched. **Decision 1 no longer holds:**
oil keeps `:e <dir>` but no longer keeps startup. See
`todos/freeze/freeze-override-2026-09-19.md`.

Note for whoever flips it: `enabled = ENABLED` was REMOVED from the spec at the
same time, and must not come back. lazy.nvim chains every fragment of the same
plugin through `__index`, and `plugins.snacks-file-browser` sorts after
`plugins.snacks`, so `enabled = false` there switches off snacks.nvim itself —
pickers, explorer, notifier, dashboard and all. The keymap and the `init` hook are
gated on `ENABLED` instead.

## Status

Built and verified in a real terminal:

- `<leader>e` opens a 90x25 dropdown, `nvim <dir>` opens it edge-to-edge.
- Flat, one-directory listing (`tree = false`), directories first, cwd row filtered.
- Path in the prompt (`./lua/config/`), static `File Browser` title, `x/y` counter.
- Path editor in the prompt, copied from file_browser: `<BS>` on an empty query
  goes to the parent, `/` enters the typed directory, so `lua/plugins/keym` walks
  two levels and leaves `keym` filtering.
- Permissions/size/date columns with `gs` to toggle — cheaper than telescope's,
  which stat'd every entry; this stats only visible rows and caches per item.
- `l` / `=` / `<CR>` enter, `h` / `-` up, `s` (and double-click) expand in
  place, `q` close, `H` hidden, `N`/`a` create, `/` focuses the prompt from the
  list. `<Esc>` in the list clears search highlight; `<Esc>` in the prompt returns
  the cursor to the LIST (snacks splits input and list, so leaving insert used to
  park you in the prompt where bulk select and the file operations do not exist).
- Insert mode: `<C-l>` select, `<C-h>` parent, `<C-j>`/`<C-k>` move the highlight,
  `<BS>` parent on an empty query, `/` enter the typed directory.
- CRUD from snacks' explorer defaults: `a` add, `r` rename, `d` delete, `c` copy,
  `m` move, `y` yank, `p` paste, `o` system open, `u` refresh. `<Tab>`/`<S-Tab>`
  mark rows for the bulk operations (visual mode + `<Tab>` marks a whole range),
  `<C-a>` selects all, `<C-s>` clears every mark — `<C-a>` alone only clears when
  everything is already selected.
- Creation and move/copy/paste target the PATH IN THE PROMPT, not the folder under
  the cursor: `picker:dir()` is shadowed to return the cwd, matching telescope's
  `finder.path`.
- Search audited 2026-08-21: matches the NAME (`item.text` is reset to the
  basename, or every row matched through its absolute path — `config` in
  `~/.config/nvim` returned everything), ranks best-match-first
  (`sort = { score desc, idx }`; the explorer's own sort orders by a field that
  only exists in its recursive-search branch), and stays non-recursive.
- Measured: enter a directory 42ms, filter 24ms, 2000-file directory 136ms to
  list and ~100ms to filter. Stat columns stat only visible rows and cache per
  item, so a 2000-file directory costs ~120 stats, not 2000.
- Survives another picker opening on top; no veil, no dim.
- UI matched to telescope: `File Browser` title, path in the prompt in
  `Identifier` blue, white folder glyph with blue name and trailing `/`, mode
  coloured per character, size teal / date blue, white `> ` caret via the list
  `statuscolumn`, indentation without guide glyphs.

`<C-h>/<C-j>/<C-k>/<C-l>` are explicitly `false` in this mode: snacks.lua binds
them to window focus for the whole `explorer` source, which is right for the
sidebar and orphaned the dropdown here.

`lua/plugins/telescope-file-browser.lua` is parked with `ENABLED = false` (its
only change) so `<leader>e` is free. Flip it back and change `TRIAL_KEY` to A/B.

### Still open

- Not bound: telescope's `<C-t>` change_cwd, `<C-e>` home, `<C-w>` goto_cwd.
- Decision 1 below (netrw ownership) is still unresolved: `:e <dir>` remains
  oil's, and the startup path uses its own `VimEnter` hook rather than
  `replace_netrw`.

## Why

The telescope browser works, but every problem of the 2026-08-20 night traced to
one property: a telescope picker is a **modal float that remaps `Normal` and
destroys itself on focus loss**. That cost two hacks to keep it open under another
picker, made a dim impossible, and poisoned snacks' transparency detection so
every popup blacked out the editor. See
`notes/popup-backdrop-darkening-investigation.md`.

The snacks explorer has neither property. Measured 2026-08-21:

| property | telescope browser | snacks explorer |
| --- | --- | --- |
| stays open under another picker | needs 2 hacks (cleared `BufLeave` + `WinEnter` watcher) | `auto_close = false` by default, free |
| remaps `Normal` via `winhighlight` | yes → poisons `Snacks.util.is_transparent()` | no (`NormalFloat:…`), cannot poison |
| startup (`nvim <dir>`) path | ~60 lines of custom `VimEnter` + oil-buffer swap | `replace_netrw = true`, first-class (`explorer/init.lua`, `replace_netrw`) |
| dim behind it | impossible on a transparent theme | not needed |

If this lands, telescope can be removed entirely and the two `backdrop = false`
lines in `snacks.lua` can go with it.

## Verified achievable by config alone

Measured with `Snacks.explorer.open({...})` in a real terminal:

- **Flat, per-directory listing** — `tree = false` (honoured at
  `picker/source/explorer.lua`); entries came back flat, no tree indent.
- **Fullscreen borderless** — `layout = { layout = { width = 0, height = 0, border = "none" } }`
  gave a `188x46` list in a 190x50 terminal.
- **Parent navigation** — the `explorer_up` action is `set_cwd(dirname(cwd))` +
  refind, i.e. exactly the browser's `h` / `-`.
- **Stays open** — a smart picker opened over it and cancelled left it untouched.
- Keys, normal-mode start (`focus = "list"`), dropdown geometry: all config.

## Needs custom work

- **Permissions / size / date columns.** Not built in. The hook exists — the
  explorer `format` is already wrapped in `snacks.lua` for the active-file band —
  so a formatter can append them from `vim.uv.fs_stat`. Same per-entry cost that
  was measured during the telescope trial, so treat it as a perf decision, not a
  freebie. **Suggest shipping v1 without them** and adding only if they are
  actually missed.
- **`gs` toggle** for those columns: a small custom action.

## Decisions taken

1. **netrw ownership: oil keeps it.** `replace_netrw` is NOT used — it hooks every
   directory buffer and would take `:e <dir>` as well. Only the startup case is
   claimed, through a one-shot `VimEnter` hook that swaps oil's directory buffer
   for a blank one and opens the browser fullscreen. So `nvim <dir>` gives the
   browser, `:e <dir>` mid-session still gives oil.
2. **Keys: both modes kept.** `<leader>r` stays the 25% sidebar (configured in
   `snacks.lua`), `<leader>e` is this flat dropdown, `<leader>E` is oil.
3. **Geometry: fullscreen at startup, 90x25 dropdown on demand.** Same rounded
   frame and title in both, so they read as one thing.

## Fixed during the trial (2026-08-21, evening)

- **`auto_close = true`.** The popup used to survive a stacked picker opening a
  file, leaving it floating over the buffer with the cursor already editing
  underneath. `auto_close` never closed a picker for another FLOAT taking focus
  (snacks skips floats), only for a normal window, so `false` was suppressing
  exactly the case that mattered.
- **`<C-e>` / `<C-y>`.** The list is virtually scrolled (its buffer holds only the
  visible rows), so the native keys had nothing to move. Bound to `list:scroll()`,
  the same call snacks' own mouse wheel makes in that window.

## What is left

1. Use it for the week. Decide keep or drop by ~2026-08-28.
2. **If it wins:** merge to `dev` and `main`, delete
   `lua/plugins/telescope-file-browser.lua`, then `NVIM_LAZY_UNLOCK=1 nvim` +
   `:Lazy clean` to drop telescope from disk. **Do not** revert the two
   `backdrop = false` lines in `snacks.lua` — telescope was only one trigger for
   the transparency mis-detection; the lazy.nvim UI is the other one and it ships
   with the config.
3. **If it loses:** drop this branch and keep oil on `<leader>E` plus the snacks
   sidebar on `<leader>r`. The telescope trial stays parked either way.
