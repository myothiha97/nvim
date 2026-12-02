-- Visual toggle for the blink.cmp menu, scoped to the current buffer.
--
-- Mechanism: blink's OWN native per-buffer gate. blink/cmp/config/init.lua
-- M.enabled() checks `if vim.b.completion == false then return false end`
-- early on every trigger, independent of (and before) the user `enabled`
-- function. So flipping vim.b.completion off just stops the menu from drawing
-- -- it does NOT touch blink's enabled logic, sources, scoring, LSP, or
-- treesitter. Toggle ON = identical to default behavior in every way.
local function toggle_blink()
  if vim.b.completion == false then
    vim.b.completion = true
  else
    vim.b.completion = false
    -- enabled() gates *future* triggers; hide any menu that's open right now.
    local ok, blink = pcall(require, "blink.cmp")
    if ok then
      blink.hide()
    end
  end
  local on = vim.b.completion ~= false
  vim.notify(
    "Blink Completion: " .. (on and "Enabled" or "Disabled"),
    on and vim.log.levels.INFO or vim.log.levels.WARN,
    { title = "blink.cmp" }
  )
end

-- True when the text before the cursor is inside a comment or a string (treesitter).
-- There the servers return nothing, so buffer words and snippets were the only
-- items, preselected: Enter at the end of `// TODO: use` gave `// TODO: userService`
-- (Go) or a whole setter snippet (TS). VS Code shows no suggestions in comments or
-- strings by default either. Command-line mode is skipped: `/` search completes
-- buffer words wherever the cursor sits.
-- Cost: one get_node and a short parent walk per completion request (not per
-- redraw), on the already-parsed tree.
local function in_comment_or_string()
  if vim.api.nvim_get_mode().mode:sub(1, 1) == "c" then
    return false
  end
  local parser = vim.treesitter.get_parser(0, nil, { error = false })
  if not parser then
    return false
  end
  -- blink asks on the keystroke itself, before the highlighter re-parses: without
  -- this the tree is one edit old and `"use` in TS still read as code. After a
  -- one-character edit this is an incremental parse (measured in the e2e report).
  parser:parse()
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local ok, node = pcall(vim.treesitter.get_node, { pos = { row - 1, math.max(col - 1, 0) } })
  while ok and node do
    local kind = node:type()
    if kind:find("comment", 1, true) or kind:find("string", 1, true) then
      return true
    end
    node = node:parent()
  end
  return false
end

return {
  {
    "saghen/blink.cmp",
    keys = {
      { "<leader>ab", toggle_blink, desc = "Blink: Toggle Completion Menu" },
      { "<C-b>", toggle_blink, mode = "i", desc = "Blink: Toggle Completion Menu" },
    },
    opts = {
      keymap = {
        preset = "none",
        ["<C-n>"] = { "select_next", "fallback" },
        ["<C-p>"] = { "select_prev", "fallback" },
        ["<C-l>"] = { "select_and_accept", "fallback" },
        ["<CR>"] = { "select_and_accept", "fallback" },
        ["<Tab>"] = { "fallback" },
        ["<S-Tab>"] = { "fallback" },
        ["<C-i>"] = { "show", "hide" },
        -- <Esc>: cancel menu first (second Esc exits insert via copilot's handler)
        ["<ESC>"] = { "cancel", "fallback" },
        -- <C-f> toggles the docs window (auto_show is off). Insert-mode key, no
        -- Ghostty binding needed; snacks only uses <C-f> inside pickers.
        ["<C-f>"] = { "show_documentation", "hide_documentation", "fallback" },
      },
      -- cd cd
      snippets = {
        score_offset = 0,
      },
      fuzzy = {
        sorts = { "exact", "score", "sort_text" },
      },
      completion = {
        accept = {
          auto_brackets = { enabled = false },
        },
        ghost_text = { enabled = false },
        list = {
          max_items = 25,
          selection = {
            preselect = true,
            auto_insert = false,
          },
        },
        trigger = {
          show_on_accept_on_trigger_character = false,
        },
        documentation = {
          auto_show = false, -- if u want the docs to show up automatically, set this to true
          auto_show_delay_ms = 150,
          window = {
            border = "rounded",
            max_width = 80,
            max_height = 30,
          },
        },
        menu = {
          border = "rounded",
        },
      },
      sources = {
        default = { "lsp", "path", "snippets", "buffer" },
        -- SQL only: postgres_lsp returns items solely from a live database schema,
        -- so without a reachable DB it answers with an empty list and SQL buffers
        -- get zero suggestions. `sql_keywords` adds the static keyword/type/function
        -- layer that other editors' SQL extensions ship built in. `inherit_defaults`
        -- keeps lsp/path/snippets/buffer, so schema completion still appears on top
        -- once a `postgres-language-server.jsonc` points at a database.
        --
        -- `dadbod` (lua/plugins/database.lua) gives table/column names from the
        -- connection of a DB UI query buffer. Registered per filetype on purpose,
        -- never in `default`: other filetypes never load or ask it. It answers
        -- `is_incomplete`, so blink re-asks it (a cached Vimscript lookup) on each
        -- keystroke -- only in SQL buffers that have a DB attached.
        per_filetype = {
          sql = { inherit_defaults = true, "sql_keywords", "dadbod" },
          mysql = { inherit_defaults = true, "dadbod" },
          plsql = { inherit_defaults = true, "dadbod" },
          -- CodeCompanion prompts are free-form text for the AI, so word/snippet
          -- suggestions are noise. No `inherit_defaults` drops the default sources;
          -- CodeCompanion's own source adds itself to all three prompt filetypes
          -- (config.constants.PROMPT_FILETYPES), so `/`, `@` and `#` still
          -- complete. Covers the chat panel (`codecompanion`), its split input
          -- (`codecompanion_chat_input`) and the `<leader>ai` inline float
          -- (`codecompanion_input`); nothing else is touched.
          -- Drawback: `<C-i>` there shows only CodeCompanion's items too, and file
          -- paths no longer complete as typed (use the `#`/`/` file commands).
          codecompanion = {},
          codecompanion_chat_input = {},
          codecompanion_input = {},
        },
        transform_items = function(_, items)
          return items
        end,
        providers = {
          lsp = {
            score_offset = 100,
            min_keyword_length = 0,
            -- Filter bracket-only completions from emmet
            transform_items = function(_, items)
              return vim.tbl_filter(function(item)
                return not (item.label or ""):match("^[%{%}%(%)%[%]<>]+$")
              end, items)
            end,
          },
          snippets = {
            -- 5 below lsp: a real symbol with the same name (`ctx`, `err`, `fmt`)
            -- ranks first, the snippet sits right under it. A prefix typed in
            -- full still finds every snippet: the `exact` sort lifts exact labels
            -- over fuzzy LSP matches (measured: 94/94 shown, worst rank 3).
            score_offset = 95,
            async = true,
            min_keyword_length = 1,
            enabled = function()
              return not in_comment_or_string()
            end,
            -- Not after a `.`: member access lists the object's own members only.
            -- The snippets write the whole expression (`${1:array}.filter(...)`,
            -- `fmt.Printf(...)`), so `items.fil` + <CR> gave `items..filter(`.
            -- One character read per request; `thenc` is typed after `)`, not `.`.
            should_show_items = function(ctx)
              return ctx.line:sub(ctx.bounds.start_col - 1, ctx.bounds.start_col - 1) ~= "."
            end,
            -- Insert tabstops empty: `${1:object}` becomes `${1}`, so accepting
            -- `clg` gives `console.log(|);`, not `object` left selected. The stops
            -- stay, but insert <Tab> is cursortab/NES/indent (keymaps.lua), not a
            -- snippet jump; leaving insert ends the snippet. Nested stops
            -- (`${1:${TM_FILENAME}}`) and choices are left alone. Runs once per completion request on the
            -- filetype's snippet list (~60 items), not on every keystroke.
            transform_items = function(_, items)
              for _, item in ipairs(items) do
                local text = item.insertText and item.insertText:gsub("%${(%d+):[^{}$]*}", "${%1}")
                if text then
                  item.insertText = text
                  if item.textEdit then
                    item.textEdit.newText = text
                  end
                end
              end
              return items
            end,
          },
          buffer = {
            min_keyword_length = 3,
            max_items = 10,
            -- Off in comments/strings (see in_comment_or_string). It is also lsp's
            -- fallback, so with both off a comment gets no menu and Enter is Enter.
            enabled = function()
              return not in_comment_or_string()
            end,
          },
          sql_keywords = {
            name = "SQL",
            module = "config.sql-keyword-source",
            -- No score_offset: keywords stay below lsp/snippets (100) so real
            -- schema names outrank them. Needs 1 typed character -- the source
            -- buckets its word list by first letter and returns only that bucket.
            min_keyword_length = 1,
          },
          dadbod = {
            name = "DB",
            module = "vim_dadbod_completion.blink",
            -- In `sql` buffers sql_keywords already lists the keywords; drop
            -- dadbod's copy (kind Keyword) so SELECT etc. don't show twice.
            transform_items = function(_, items)
              if vim.bo.filetype ~= "sql" then
                return items
              end
              local keyword = vim.lsp.protocol.CompletionItemKind.Keyword
              return vim.tbl_filter(function(item)
                return item.kind ~= keyword
              end, items)
            end,
          },
        },
      },

      -- Cmdline completion: keep blink's defaults, but go silent while typing a
      -- `:CodeCompanion ...` prompt. That text is free-form input for the AI, not
      -- a command/argument, so the adapter=/slash-command suggestions are just
      -- noise. Command-name completion still works while typing `:CodeC...` --
      -- suppression only kicks in once the full command name is on the line.
      cmdline = {
        sources = function()
          if vim.fn.getcmdline():find("CodeCompanion") then
            return {}
          end
          local type = vim.fn.getcmdtype()
          if type == "/" or type == "?" then
            return { "buffer" }
          end
          if type == ":" or type == "@" then
            return { "cmdline" }
          end
          return {}
        end,
      },

      enabled = function()
        local ft = vim.bo.filetype
        return not (ft:match("^Avante") or ft == "AvanteInput" or vim.bo.buftype == "prompt")
      end,
    },
  },
}
