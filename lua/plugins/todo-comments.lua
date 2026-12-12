-- Tag colours are chosen to stay clear of the function blue. Measured 2026-11-27 against
-- the LIVE groups (nvim_get_hl), not a written palette table: function #61afef, string
-- #9ece6a, keyword #a17bcc, parameter #e06c75. Contrast is on the emitted background
-- #141514 (the theme is transparent, so the terminal's background is what sits behind).
--
-- `hint` (TODO, todo) is royal blue #5a7fe0: dE 15.9 from the function blue, 17.0 from
-- keywords, 4.84:1. Personal `todo` used `info` (DiagnosticInfo #268bd3,
-- dE 11.5) and read as a function call. Sage #8bcb8a was tried the same day and dropped:
-- dE 7.9 from the green strings, so it blended into JSX class names.
--
-- `default` (PERF, REFACTOR) and `test` (TEST) ship as `Identifier`, which this theme paints
-- the function blue. Rose: 7.98:1, nearest code colour dE 11.7 (parameters).
-- The plugin's own lists are merged by index, so the hex in slot 1 replaces `Identifier`.
-- Every value tried, with numbers: notes/todo-comment-colours.md
local palette = require("colorschemes.solarized-osaka.palette").variants
local colors = {
  hint = { palette.todo_tag.royal },
  default = { palette.member.rose_soft },
  test = { palette.member.rose_soft },
  -- NOTE stays on the theme's hint teal (#29a298) by choice, read live from the group.
  note = { "DiagnosticHint" },
}

local keywords = {
  -- Two distinct keywords on purpose. Matching is case-sensitive (highlight.lua uses `\C`),
  -- so `TODO:` and `todo:` resolve to separate tags and can be filtered independently:
  --   TODO -> teammates' shouty uppercase comments, listed by <leader>sT
  --   todo -> your own personal marker, this is what <leader>st lists
  --
  -- WARN: SILENT FAILURE: the personal key must NOT be `todo`. The plugin names highlight
  -- groups `TodoBg<key>`, and Neovim group names ignore case, so `TodoBgTODO` and
  -- `TodoBgtodo` are ONE group. It is defined with `hi def`, so whichever key `pairs()`
  -- visits first paints both tags and the other colour is dropped. The key below is only
  -- an internal name; `todo` still matches through `alt`, and the pickers still filter
  -- on `todo` / `TODO`.
  TODO = { icon = " ", color = "hint" },
  todo_mine = { icon = " ", color = "hint", alt = { "todo", "Todo" } },
  -- Your own review notes on code you are reading: AI-generated, a teammate's, or your own.
  -- The key `comment` already matches `comment:`, so `alt` only adds the titlecase form.
  comment = { icon = " ", color = "hint", alt = { "Comment" } },
  PERF = { icon = " ", alt = { "OPTIM", "PERFORMANCE", "OPTIMIZE", "Perf", "perf", "Opt" } },
  REFACTOR = { icon = " ", color = "default", alt = { "Refactor", "REF", "ref", "REFACTOR" } },
  HACK = { icon = " ", color = "warning" },
  WARN = { icon = " ", color = "warning", alt = { "WARNING", "XXX" } },
  NOTE = { icon = " ", color = "note", alt = { "INFO", "Note", "note" } },
  TEST = { icon = "⏲ ", color = "test", alt = { "TESTING", "PASSED", "FAILED" } },
  -- Same split rationale as TODO/todo above: uppercase = teammates (kept out of <leader>se),
  -- lowercase/titlecase = your own, which is what <leader>se lists.
  --   ISSUE / BUG -> teammates' shouty comments
  --   issue / bug -> your own personal markers, listed by <leader>se
  ISSUE = { icon = " ", color = "error", alt = { "BUG" } },
  issue = { icon = " ", color = "error", alt = { "Issue", "bug", "Bug" } },
}

-- Comment openers a tag is allowed to sit behind. Longest first so `<!--` wins over `--`
-- and `--` wins over `-`. `*` covers continuation lines inside a `/* */` block.
local comment_leaders = { "<!--", "//", "/*", "--", "*", "#", ";" }

-- True when everything before `col` is a comment opener, i.e. the tag really starts the
-- comment rather than merely appearing somewhere inside the line. Prose that only mentions
-- a tag (in backticks, quotes, or mid-sentence) fails this and is excluded.
local function opens_comment(line, col)
  local prefix = line:sub(1, col - 1):gsub("%s+$", "")
  for _, leader in ipairs(comment_leaders) do
    if prefix:sub(-#leader) == leader then
      return true
    end
  end
  return false
end

-- The search is a ripgrep regex built from the keywords, so any line *containing* a tag
-- is listed, including prose that only mentions one, e.g. a doc line such as
--   - Comment tags: `todo:` (not TODO), ...; `NOTE:` for temporary toggles.
-- ripgrep reports the column of the tag it matched, so the transform below keeps a result
-- only when a comment opener sits in front of it. Keypress only, so this costs nothing on
-- a hot path.
-- Popup size shared with the diagnostics pickers in lua/plugins/snacks.lua.
local picker_size = require("config.picker-size")

local function picker(keyword)
  return function()
    Snacks.picker.todo_comments({
      keywords = { keyword },
      -- The grep finder runs rg with --smart-case, which turns an all-lowercase pattern
      -- like `todo` case-insensitive and would list TODO too. The later flag wins.
      args = { "--case-sensitive" },
      ---@param item snacks.picker.Item
      transform = function(item)
        -- item.text is "file:line:col:text"; strip the prefix to get the source line.
        local line = item.text:sub(#item.file + 2):match("^%d+:%d+:(.*)$")
        return line ~= nil and opens_comment(line, item.pos[2] + 1)
      end,
      layout = {
        preview = true,
        layout = { width = picker_size.preview.width, height = picker_size.preview.height },
      },
    })
  end
end

-- todo-comments' own jump_next/jump_prev stop at the buffer edge (no wrap option), so this
-- scans circularly with the same matching rules, like Vim's `wrapscan`.
-- NOTE: relies on the plugin's internal `todo-comments.highlight` module. If tt/tp error
-- after a plugin update, check whether `highlight.match` / `highlight.is_comment` moved.
local function jump(up)
  local config = require("todo-comments.config")
  local highlight = require("todo-comments.highlight")
  local buf = vim.api.nvim_get_current_buf()
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local count = vim.api.nvim_buf_line_count(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)

  for i = 1, count do
    local l = (cur - 1 + (up and -i or i)) % count + 1
    local ok, start, _, kw = pcall(highlight.match, lines[l])
    if
      ok
      and kw
      and not (config.options.highlight.comments_only and highlight.is_comment(buf, l - 1, start) == false)
    then
      vim.api.nvim_win_set_cursor(0, { l, start - 1 })
      require("config.center").if_edge() -- scrolloff is 0, see config/center.lua
      return
    end
  end
  vim.notify("No todo comments in buffer", vim.log.levels.WARN)
end

return {
  {
    "folke/todo-comments.nvim",
    opts = {
      keywords = keywords,
      colors = colors,
    },
    keys = {
      {
        "tt",
        function()
          jump(false)
        end,
        desc = "Next Todo",
      },
      {
        "tp",
        function()
          jump(true)
        end,
        desc = "Prev Todo",
      },
      -- Snacks picker popup with preview. Keyword filters are case-sensitive. See `picker`
      -- above for why these add a transform instead of calling the picker plainly.
      -- Disable LazyVim's picker defaults first.
      { "<leader>st", false },
      { "<leader>sT", false },
      {
        "<leader>st",
        picker("todo"),
        desc = "Personal todos",
      },
      {
        "<leader>se",
        picker("issue"),
        desc = "Personal issues",
      },
      {
        "<leader>sT",
        picker("TODO"),
        desc = "Team todos",
      },
    },
  },
}
