-- ── No treesitter size guard (removed 2026-11-14) ─────────────────────────
-- A 100 KB guard used to stop treesitter highlighting here. Measured, it made
-- big files SLOWER: the fallback is Vim's regex `syntax`, and JS syntax parses
-- from the top of the file, so `G` in a 26k-line file took 250 ms against 22 ms
-- with treesitter. It also raced LazyVim's own start, so it was on or off at
-- random. The one size cutoff is now snacks' bigfile (1.5 MB, or very long
-- lines), which turns treesitter, LSP and folds off. Do not re-add a guard
-- without measuring: notes/large-file-performance.md.

-- ── Trouble outline: scroll the code, don't highlight the symbol ───────────
-- When you move (or navigate the symbols panel), Trouble previews the symbol in
-- the code window: it scrolls there (wanted) AND paints it (unwanted cue).
-- `preview.type` defaults to "main", so the preview buffer IS your real file.
--
-- It paints TWO extmarks (trouble/view/preview.lua), and this only kills one:
--   * the symbol RANGE, `TroublePreview`, priority 160 -- cleared here.
--   * the whole LINE, hl_group hardcoded to `CursorLine`, hl_eol, priority 150.
--
-- The line one is NOT cleared, and is NOT a bug to fix if you ever see it. It
-- paints nothing while `CursorLine` is `bg = NONE`, which is how the theme ships
-- (colorschemes/solarized-osaka/init.lua) -- so today it is invisible. It became
-- visible for a few hours on 2026-09-23 while the cursor line band was on, was
-- reviewed, and was KEPT: it marks which line the outline points at when you move
-- inside the panel. So if the band is ever switched back on, expect this back too.
--
-- It cannot be recoloured or scoped: the group is hardcoded in the plugin, so any
-- change to it also changes the editor's own cursor row. Removing just the band
-- would mean clearing trouble's extmarks after every preview, or patching the
-- plugin. Do neither.
--
-- Re-applied on every ColorScheme so it survives theme switches; Trouble links
-- its own groups with `default = true`, so this user-set (non-default)
-- definition always wins.
local function clear_trouble_preview_hl()
  pcall(vim.api.nvim_set_hl, 0, "TroublePreview", {})
end
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("trouble_no_code_highlight", { clear = true }),
  callback = clear_trouble_preview_hl,
})
clear_trouble_preview_hl()

-- ── Transparent winbar gap ────────────────────────────────────────────────
-- options.lua sets `winbar = " "` for a 1-row gap at the top of each window.
-- The theme paints WinBar with its own background, which shows as a colored
-- band. Linking WinBar to Normal makes the gap match the editor exactly — so it
-- reads as empty space (transparent today, solid bg if `transparent` is off).
-- Re-applied on every ColorScheme because the theme re-sets WinBar on load,
-- which is why setting this in options.lua alone never stuck.
local function blend_winbar()
  pcall(vim.api.nvim_set_hl, 0, "WinBar", { link = "Normal" })
  pcall(vim.api.nvim_set_hl, 0, "WinBarNC", { link = "Normal" })
end
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("transparent_winbar", { clear = true }),
  callback = blend_winbar,
})
blend_winbar()

-- ── Manual quickfix persistence ───────────────────────────────────────────
-- Persist only entries created by <leader>m. This stays off interactive hot
-- paths: one bounded read at startup and one bounded write on exit.
vim.api.nvim_create_autocmd("VimEnter", {
  group = vim.api.nvim_create_augroup("manual_quickfix_persistence", { clear = true }),
  callback = function()
    require("config.quickfix-persistence").restore()
  end,
})

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = "manual_quickfix_persistence",
  callback = function()
    require("config.quickfix-persistence").save()
  end,
})

-- ── Native quickfix window delete actions ────────────────────────────────
-- Keep the stock quickfix buffer nomodifiable, but make delete-style motions
-- remove real entries from the list instead of erroring on rendered text.
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("native_quickfix_window", { clear = true }),
  pattern = "qf",
  callback = function(args)
    require("config.quickfix-window").setup_buffer(args.buf)
  end,
})

require("config.mouse-hover").setup()

-- ── CodeCompanion chat: Mermaid diagrams ─────────────────────────────────
-- Inline image under each ```mermaid block once a reply finishes, and
-- <leader>am for a zoomable view. The module loads when a chat opens;
-- see the header of lua/config/mermaid-chat.lua for why it never renders while
-- a reply is streaming.
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("mermaid_chat", { clear = true }),
  pattern = "codecompanion",
  callback = function(args)
    require("config.mermaid-chat").attach(args.buf)
  end,
})

-- ── Markdown: no spell check ─────────────────────────────────────────────
-- LazyVim's `wrap_spell` autocmd turns `wrap` AND `spell` on for text, plaintex,
-- typst, gitcommit and markdown. In a .md file spell squiggles every file name,
-- flag and code term (`nvim`, `tmux`, `fzf`) -- noise, not typos.
--
-- Only the markdown half of `spell` is switched back off here. LazyVim keeps
-- owning `wrap` and the other four filetypes, so any upstream change to that
-- list is still inherited. This runs last because user config loads after
-- LazyVim's defaults; an `after/ftplugin/markdown.lua` cannot do it, since
-- ftplugins are sourced BEFORE user FileType autocmds and LazyVim would just
-- switch spell straight back on (measured, not assumed).
--
-- FileType fires once per buffer, never per keystroke, and the pattern is
-- matched in C, so opening any other file costs nothing.
-- `:setlocal spell` still turns it on for a single buffer.
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("markdown_nospell", { clear = true }),
  pattern = "markdown",
  callback = function()
    vim.opt_local.spell = false
  end,
})

-- ── Stop snippet session on leaving insert/select mode ─────────────────────
-- Native vim.snippet keeps its session (and the blue SnippetTabstop highlight)
-- alive after you leave insert mode: its CursorMoved check only runs in insert
-- and select mode, so in normal mode nothing ever ends it. Ending the session
-- on the mode change covers every exit path (<Esc>, <C-c>, <C-s>...).
--
-- WARN: SILENT FAILURE: the check MUST be deferred. Typing over a selected
-- placeholder passes through normal mode for an instant (s:n, then n:i), so
-- stopping right away kills the session mid-edit and <Tab> stops jumping to the
-- next field. On the next tick a real exit is still in "n"; a placeholder
-- replace is back in "i".
--
-- Cost: the pattern is matched in C, so the callback only runs on these two
-- transitions, about once per insert exit. Never per keystroke.
vim.api.nvim_create_autocmd("ModeChanged", {
  group = vim.api.nvim_create_augroup("snippet_stop_on_normal", { clear = true }),
  pattern = { "i:n", "s:n" },
  callback = function()
    vim.schedule(function()
      if vim.api.nvim_get_mode().mode == "n" and vim.snippet.active() then
        vim.snippet.stop()
      end
    end)
  end,
})

-- ── Matching-bracket highlight, independent of indent-blankline ────────────
-- config/bracket-match.lua used to be started from plugins/indent-blank-line.lua
-- (its `config`, plus `MatchParen` in its `init`). Disabling that plugin
-- (2026-12-12) silently removed the bracket highlight too, and the built-in
-- matchparen is off (init.lua). It no longer rides on ibl.
-- OFF by default since 2026-12-12: <leader>ub turns it on when needed
-- (config/keymaps.lua). Not saved, so every session starts off. Only the
-- MatchParen colour is set here; nothing runs on cursor moves until it is on.

local function set_matchparen()
  vim.api.nvim_set_hl(0, "MatchParen", { bg = require("config.ui").surface.guide, bold = true })
end
set_matchparen()
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("matchparen_color", { clear = true }),
  callback = set_matchparen,
})
