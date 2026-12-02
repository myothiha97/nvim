-- base configs
local base_width = 0.35

return {
  {
    "olimorris/codecompanion.nvim",
    -- Lazy-load only on its commands/keymaps so there is zero startup cost.
    -- The `keys` trigger loads the plugin before feeding the mapping; `cmd`
    -- covers typing `:CodeCompanion ...` directly at the cmdline.
    cmd = { "CodeCompanion", "CodeCompanionChat" },
    dependencies = {
      "nvim-lua/plenary.nvim",
    },
    -- Claude account switch (personal ~/.claude <-> work ~/.claude-work), same
    -- rule as tmux `prefix + Y` in ~/.dotfiles/tmux/.tmux.conf: work sets
    -- CLAUDE_CONFIG_DIR, personal UNSETS it (so Claude reads ~/.claude.json like
    -- `cl`). Neovim starts with whatever tmux gave the pane.
    -- Defined in `init` so switching never loads CodeCompanion; it only edits
    -- Neovim's own environment, which every later child process inherits.
    -- CAVEAT: applies to NEW chats only (each chat keeps the claude-agent-acp
    -- process it started with), and to anything else Neovim spawns afterwards,
    -- e.g. `claude` in a :terminal. An exported CLAUDE_CODE_OAUTH_TOKEN
    -- overrides both accounts, so the switch warns when it is set.
    init = function()
      local work_dir = vim.fn.expand("~/.claude-work")

      local function is_work()
        local dir = vim.env.CLAUDE_CONFIG_DIR
        return dir ~= nil and dir ~= ""
      end

      local function notify()
        local msg = is_work() and ("Claude account: work (" .. vim.env.CLAUDE_CONFIG_DIR .. ")")
          or "Claude account: personal (~/.claude)"
        local level = vim.log.levels.INFO
        if vim.env.CLAUDE_CODE_OAUTH_TOKEN then
          msg = msg .. "\nCLAUDE_CODE_OAUTH_TOKEN is set and overrides this choice."
          level = vim.log.levels.WARN
        end
        vim.notify(msg .. "\nApplies to new chats.", level, { title = "CodeCompanion" })
      end

      vim.api.nvim_create_user_command("ClaudeAccount", function(cmd)
        local want = cmd.args
        if want == "" then
          want = is_work() and "personal" or "work"
        end
        if want == "work" then
          vim.env.CLAUDE_CONFIG_DIR = work_dir
        elseif want == "personal" then
          vim.env.CLAUDE_CONFIG_DIR = nil
        elseif want ~= "status" then
          vim.notify("Usage: :ClaudeAccount [work|personal|status]", vim.log.levels.ERROR)
          return
        end
        notify()
      end, {
        nargs = "?",
        desc = "Claude account for new CodeCompanion chats (no arg = toggle)",
        complete = function()
          return { "work", "personal", "status" }
        end,
      })

      vim.keymap.set("n", "<leader>aA", "<cmd>ClaudeAccount<cr>", { desc = "Claude: Toggle account (work/personal)" })
    end,
    ---@module 'codecompanion'
    ---@type CodeCompanion.Config
    opts = {
      -- Inline (<leader>ai) runs on CodeCompanion's defaults (Myo, 2026-11-21),
      -- except the adapter, see `interactions.inline`. Since v20 inline edits via
      -- the `edit_file` tool and shows a diff to accept (ga/gr/g1-g3, `?`).
      -- Plain chats stay tool-free (conversational). The agentic chat gets its
      -- edit tools injected per-keymap instead (see <leader>aa below), so we don't
      -- make every chat agentic globally.
      -- ── Switching the CHAT provider: Copilot <-> Claude Code ──────────────────
      -- Both are key-free (no paid API key). Pick one on `interactions.chat.adapter`
      -- below:
      --   "copilot"      Copilot subscription. Nothing to install.
      --   "claude_code"  Claude *subscription* via the ACP bridge. One-time setup:
      --                    npm install -g @agentclientprotocol/claude-agent-acp
      --                  It signs in with the same login as the `claude` CLI (no
      --                  `claude setup-token` needed). Which account: see
      --                  :ClaudeAccount / <leader>aA in `init` below.
      -- To switch: set `interactions.chat.adapter` below to "copilot" (string) or
      -- claude_code (string for its default model, or a table to pin one -- see the
      -- model note there). Restart Neovim after. Inline always stays on Copilot.
      --
      -- The claude_code adapter's default command is already `claude-agent-acp`
      -- (the binary the package above installs), so no command override is needed --
      -- the built-in adapter works as-is once the binary is installed.
      --
      -- ── Thinking / reasoning "effort" (REFERENCE) ─────────────────────────────
      -- CodeCompanion does NOT manage or auto-tune reasoning effort. It's a pass-
      -- through: it sends your prompt and renders the reply. How hard the model
      -- "thinks" is decided model-side, and you steer it -- not CodeCompanion.
      --
      --   Claude Code (claude_code, ACP):
      --     * The agent exposes an effort session option (ACP category
      --       `thought_level`): default | low | medium | high | xhigh | max.
      --       Our default is set in `adapters.acp.claude_code` below. Per chat:
      --       type `/acp_session_options` in the chat (`ga` only switches model).
      --
      --   Copilot (copilot, HTTP):
      --     * No reasoning-effort knob exposed either. "Effort" is just whichever
      --       MODEL you pick (via `ga` -> Select Model, or by pinning a model in the
      --       adapter). A stronger model = more capability; there is no separate
      --       effort dial. Reasoning-capable models reason on their own.
      --
      adapters = {
        acp = {
          -- Claude Code signs in with the `claude` CLI login (subscription).
          claude_code = function()
            return require("codecompanion.adapters").extend("claude_code", {
              -- Default model + effort for NEW chats (Myo, 2026-11-21). Keys are
              -- ACP categories; CodeCompanion sets `model` first, then the rest.
              -- An unknown value only logs a warning and keeps the agent default.
              defaults = {
                session_config_options = {
                  model = "sonnet",
                  thought_level = "medium",
                },
              },
            })
          end,
          -- Optional Codex ACP adapter. Chat still defaults to Claude Code below;
          -- this only affects choosing "codex" from `ga`.
          --
          -- Use the same ChatGPT/Codex login as the Codex CLI. The adapter default is
          -- `openai-api-key`, which can hit API billing/quota even when the CLI itself
          -- works through `codex login`.
          --
          -- Pin only CodeCompanion's Codex model default. Chat and inline still use
          -- the adapters configured below.
          codex = function()
            return require("codecompanion.adapters").extend("codex", {
              -- defaults = {
              --   auth_method = "chatgpt",
              --   session_config_options = {
              --     -- model = "gpt-5.5", -- for serious coding tasks
              --     model = "gpt-5.4", -- for every day tasks and token efficiency
              --   },
              -- },
              defaults = {
                -- "chat-gpt" since codex-acp 1.x (was "chatgpt"); see
                -- todos/ai/codecompanion-codex-acp-fix.md.
                auth_method = "chat-gpt",
                session_config_options = {
                  model = "gpt-5.5",
                },
              },
            })
          end,
        },
      },

      interactions = {
        -- CodeCompanion's code review (`:CodeCompanionReview`), OFF (Myo, 2026-12-02).
        -- Not used here: edits are reviewed through the approval prompt and `cp`.
        -- When on, EVERY chat send snapshots the repo first: a synchronous
        -- `git add --all .` of the whole worktree into a private index
        -- (code_review/baseline.lua), with no timeout. On a repo with a lot of
        -- untracked data that froze Neovim after <CR> until Ctrl-C killed git
        -- (measured: 17.7 s with 600 MB untracked, 0 s with this off). A killed
        -- run also leaves `.git/codecompanion-index.lock`, and every snapshot
        -- copies untracked files into `.git` under refs/worktree/codecompanion.
        -- Turning it back on brings all of that back.
        code_review = { enabled = false },
        -- Inline on Claude Code (Myo, 2026-11-21): same subscription, account
        -- toggle and Sonnet/medium defaults as chat.
        -- WARNING if switching inline back to Copilot: this account rejects the
        -- default model `auto`, and v20 inline needs tool calls, which the copilot
        -- adapter turns off for models missing from its list (all of them here,
        -- model_picker_enabled = false). A model pin alone is not enough; the
        -- copilot adapter also needs gpt-4.1 declared with can_use_tools = true.
        inline = {
          adapter = "claude_code",
        },
        chat = {
          -- Chat provider: "claude_code" (active), "codex" or "copilot".
          -- Claude model/effort defaults live in `adapters.acp.claude_code` above.
          -- Model ids the ACP bridge accepts: "default" | "opus" | "sonnet" |
          -- "haiku" | "fable" (plus full ids; `ga` in a chat lists them).
          adapter = "claude_code",
          -- adapter = { name = "codex" },
          -- adapter = {
          -- name = "copilot", -- currently having error when open the chat panel with leader aa
          -- },
          -- Chat-buffer keymaps. By default `q` (normal) = stop request and
          -- `<C-c>` = close, which is backwards from every other panel (quickfix,
          -- help, oil) where `q` closes. So we SWAP them: `q` closes the chat,
          -- `<C-c>` stops the in-flight request. setup() deep-merges (force) over
          -- the defaults, so overriding `modes` keeps each keymap's callback,
          -- index, and description intact. Insert-mode `<C-c>` close is preserved.
          -- keymaps = {
          --   close = { modes = { n = "q", i = "<C-c>" } },
          --   stop = { modes = { n = "<C-c>" } },
          -- },
          keymaps = {
            -- `gC` in a Claude Code chat: pick the reasoning effort for THIS chat
            -- (low | medium | high | xhigh | max). Same as `/acp_session_options`
            -- -> effort, minus the first picker. Runs only on the keypress.
            -- WARNING: uses CodeCompanion internals (v20.2, 14b4993): the
            -- `acp_session_options` slash command module and its `show_values`
            -- method, plus `chat.acp_connection:get_config_options()`. Re-check
            -- on every plugin bump; if renamed, `gC` errors on press only (no
            -- startup effect). Fallback: type `/acp_session_options`.
            acp_effort = {
              modes = { n = "gC" },
              description = "Change reasoning effort (Claude Code)",
              callback = function(chat)
                local conn = chat.acp_connection
                if not conn then
                  return vim.notify("Effort: chat is not connected to Claude Code yet", vim.log.levels.WARN)
                end
                local cmd =
                  require("codecompanion.interactions.chat.slash_commands.builtin.acp_session_options").new({
                    Chat = chat,
                  })
                for _, opt in ipairs(conn:get_config_options()) do
                  if opt.category == "thought_level" then
                    return cmd:show_values(opt)
                  end
                end
                cmd:execute() -- agent sent no effort option: show the full list
              end,
            },
          },
          tools = {
            -- `require_approval_before` decides whether the agent PAUSES and waits
            -- for your go-ahead BEFORE this tool runs -- the "Approval Required:
            -- Read <file>? (g1/g2/g3/g4)" prompt you see in the chat.
            --   true  = every time the agent wants to read a file it stops and
            --           asks. Safe, but noisy: it interrupts with a "Read demo.go?"
            --           step whenever it re-reads a file mid-task. (No `gv` is shown
            --           here -- a read has nothing to preview, only g1-g4.)
            --   false = the tool runs immediately, no prompt.
            -- We set it false for read_file specifically because it is READ-ONLY --
            -- it cannot change your code, so there's nothing to guard against. The
            -- edit tool (edit_file) keeps its own separate confirmation,
            -- so your buffers are still never written without review.
            ["read_file"] = {
              opts = {
                require_approval_before = false,
              },
            },
          },
        },
      },

      display = {
        chat = {
          fold_context = true,
          -- Write streamed text every 100 ms instead of the default 25 ms. Each
          -- write redraws the chat, and with render-markdown on (#72) that redraw
          -- blocks the editor ~9 ms. Measured on a 272-line reply (cloud, Neovim
          -- 0.12): 25 ms = 10.9-11.5 s CPU, 100 ms = 4.6-4.9 s, less than 25 ms
          -- with rendering OFF (8.7-9.1 s). Text still appears 10 times a second.
          -- Rejected: pausing render-markdown while streaming (the whole chat,
          -- older replies included, flips to raw markdown on every request).
          stream_interval = 100,
          window = {
            -- Keep the base config numeric. We clamp the real split width in a
            -- ChatOpened autocmd below because CodeCompanion still assumes this
            -- field is a raw number in some code paths.
            width = base_width,
            -- Window-local options, applied to the chat window ONLY
            -- (shared/ui.lua hands this table to `set_win_options(winnr, ...)`),
            -- so nothing here leaks into code buffers. Line numbers are noise in a
            -- conversation and cost columns of a narrow panel. setup() deep-merges,
            -- so the plugin's own breakindent/linebreak/wrap defaults are kept.
            opts = {
              number = false,
              relativenumber = false,
              -- A one-line fold (a single tool call, "  1 tool call") only shows
              -- closed with foldminlines = 0; the default 1 keeps a fold open
              -- unless it covers two or more screen lines. Chat window only.
              foldminlines = 0,
            },
          },
        },
        -- Floating "CodeCompanion Prompt" input (<leader>ai), Myo 2026-11-22:
        -- rounded border in the hover-doc border colour (LspDocBorder), title in
        -- the chat heading orange (CodeCompanionPromptTitle, defined in config()
        -- below), float bg like hover docs. Replaces the default square border and
        -- cream title. Window-local (winhighlight), so other floats are untouched.
        input = {
          window = {
            border = "rounded",
            opts = {
              winhighlight = "FloatBorder:LspDocBorder,FloatTitle:CodeCompanionPromptTitle",
            },
          },
        },
      },

      -- Diff rendering REFERENCE (not used at runtime -- the present_diff override
      -- in config() below is what we actually use). `threshold_for_chat` is the max
      -- changed-line count that renders the diff as an inline `````diff````` preview
      -- in the chat (approval_prompt.lua gates on: changed_lines <= threshold):
      --   0    -> diff opens in the SOURCE buffer (Cursor-style inline hunks); most
      --           intrusive, mutates the buffer you may be editing.
      --   6    -> plugin default: tiny diffs preview in chat, bigger edits show
      --           nothing inline and need `cp`.
      --   1000 -> ALWAYS render the full diff inline in the chat. Non-intrusive, but
      --           a large edit becomes a huge, hard-to-scan wall of diff -- which is
      --           why we override present_diff to show a short "review with cp" line
      --           instead. To switch back to inline previews, delete that override
      --           and uncomment the block below.
      -- display = { diff = { threshold_for_chat = 1000 } },
    },
    config = function(_, opts)
      require("codecompanion").setup(opts)

      -- Ratio/max keep the clamp in the same ballpark as `display.chat.window.width`
      -- above, so it widens the panel instead of silently capping it. `max_width` is
      -- the knob that actually bites on a normal-size terminal; `min_width` only
      -- matters on narrow ones.
      local function clamp_chat_width()
        local min_width = 48
        local max_width = 110
        local target_width = math.floor(vim.o.columns * base_width)
        return math.max(min_width, math.min(max_width, target_width))
      end

      -- Chat-window-only colors.
      --
      -- Highlight groups are GLOBAL, so recoloring the theme's groups would also
      -- repaint code buffers, real .md files and LSP hover popups. To keep this to
      -- the chat we define our OWN groups and remap them per window through
      -- 'winhighlight' -- Neovim implements that option as a window-local highlight
      -- namespace, so it covers treesitter (extmark) groups too, not just UI groups.
      --
      --   CodeCompanionInlineCode  <- @markup.raw.markdown_inline, the inline `code`
      --     spans. The theme paints them gold on a dark olive block
      --     (solarized-osaka/groups/treesitter.lua: fg c.yellow500, bg c.green900),
      --     which is loud in a chat where most prose contains inline code. `bg =
      --     "NONE"` drops the block -- the color alone is enough to mark code.
      --
      --     A LIFTED, LOW-CHROMA blue, and both halves of that matter. Answers are
      --     dense with inline code (often every noun in a sentence), so a saturated
      --     accent stripes the paragraph instead of emphasising anything. Measured
      --     against the prose color, on this background:
      --       #268bd2  Solarized blue, tried first. L* 55.6, chroma 172, and only
      --                5.2:1 contrast on the bg -- the LOWEST-contrast text in the
      --                chat, i.e. simultaneously the loudest and the hardest to read.
      --       #1d98cd  `palette.blue` (variants.blue.azure), tried too. Same problem,
      --                L* 59.1, chroma 176, and it leans cyan.
      --       #8ab4d8  this. L* 71.6, so 13 apart from the prose instead of 29, with
      --                chroma cut to 78 and contrast up to 8.7:1.
      --     Keep the separation from prose in the 9-15 L* band. Do NOT "fix" a dull
      --     look by raising chroma -- chroma is what stripes the text. #9cc0dc is the
      --     calmer step if this still reads busy.
      --
      --   CodeCompanionChatText  <- Normal + NormalNC, the chat's prose. The theme's
      --     base0 grey-cyan (about #9facad) reads dull over long answers, but the
      --     brighter end glares on this near-black background. Walked down in steps,
      --     all rejected as too hot: #ffffff (Ghostty's default foreground, i.e. what
      --     the Claude Code CLI prints at), then #eaeaea (Ghostty's palette 15).
      --     #d4d4d4 was the third step and shipped until 2026-08-05. All untinted
      --     greys -- Tokyo Night's #c0caf5 was the first attempt and read FADED
      --     rather than soft, because it is tinted lavender. Stay on the neutral
      --     axis if this is revisited.
      --
      --     2026-08-05: #d4d4d4 -> #b0b0b0, and this step was measured rather than
      --     eyeballed. #d4d4d4 rendered 27.6 L* BRIGHTER than the code text beside
      --     it (effective L* 65.4 vs 37.8), which is what read as glare. The
      --     workaround first attempted was global: `font-thicken-strength` in
      --     ghostty/config lowered 255 -> 140. That did dim the chat by 10.1 L*, but
      --     it also cost 5.6 L* on all code text and every other terminal pane, to
      --     fix one panel worth ~25% of the screen. Reverted there, fixed here
      --     instead, because this group is already chat-scoped and costs nothing
      --     elsewhere.
      --
      --     Two competing criteria were used, in this order, and they disagree:
      --
      --     1. PANE GAP. The panes sit side by side, so the eye judges the chat
      --        against the code beside it, not in isolation. Absolute lightness is
      --        therefore the wrong thing to hold fixed: an intermediate #b0b0b0 was
      --        picked to reproduce the absolute effective L* 55.4 that thicken 140
      --        had produced, hit it exactly, and still read FADED, because restoring
      --        thicken to 255 had lifted code text 32.2 -> 37.8 and so squeezed the
      --        pane gap 23.2 -> 17.6. By this criterion #c4c4c4 (gap 23.2) is correct.
      --     2. LONG-SESSION READING COMFORT. The gap target above is only a snapshot
      --        of a terminal setting that was live for a few minutes, so it is a
      --        reference point, not a requirement. For hours of reading on a
      --        near-black background the dimmer of two AA-passing options is the
      --        better pick, because glare from high-luminance text on near-black is
      --        the fatigue mechanism. By this criterion #b0b0b0 wins.
      --
      --     Neither criterion won outright. #c4c4c4 (gap-correct) read BRIGHT and
      --     #b0b0b0 (comfort-correct) read FADED, so those two reactions bracket the
      --     answer and the shipped value is the midpoint: #bbbbbb, effective L* 58.5,
      --     3.1 L* above the faded end and 2.5 L* below the bright end. Both distances
      --     sit under the ~5 L* perceptual floor, which is the point: from here
      --     neither end is reachable by eye.
      --
      --     Effective (coverage-weighted) L* of each candidate, so these are what
      --     the eye actually integrates, not the nominal hex lightness. Gap is
      --     against code base text at effective L* 37.8 (thicken 255). Contrast is
      --     also on the effective value, which is the conservative reading:
      --       #d4d4d4  65.4  gap 27.7  7.07:1  first value, too hot
      --       #cccccc  63.3  gap 25.5  6.58:1
      --       #c4c4c4  61.0  gap 23.2  6.12:1  bracket TOP, read bright
      --       #bbbbbb  58.5  gap 20.7  5.62:1  CURRENT -- midpoint of the bracket
      --       #b0b0b0  55.4  gap 17.6  5.06:1  bracket BOTTOM, read faded
      --       #aaaaaa  53.7  gap 15.9  4.77:1  last value still clearing WCAG AA
      --       #a4a4a4  52.0  gap 14.2  4.49:1  FAILS AA -- hard floor, do not go here
      --
      --     STOP HERE. The whole live band is #b0b0b0..#c4c4c4, only 5.6 L* wide,
      --     and #bbbbbb sits in the middle of it. Every remaining move is under the
      --     ~5 L* perceptual floor for text glyphs, so there is nothing left that can
      --     be seen -- a 1-hex-point step is 0.28 L*, about 18x below the floor.
      --     Further nudging cannot improve this, it can only re-enter the loop that
      --     produced four values in one evening. Never go below #aaaaaa: AA fails at
      --     #a4a4a4.
      --     If the code pane's brightness ever changes (font-thicken, font-size, a
      --     new font), the gap numbers above are void and must be re-derived.
      --
      --     Do NOT reach for a terminal-wide font or gamma knob for this again. If
      --     the chat is the only thing too bright, the chat is the only thing to
      --     change. See `todos/theme/syntax-palette-followups.md` item 4 for the same
      --     lesson from the opposite direction (text that looked too DIM was also a
      --     rasterization question, not a colour one).
      --     `bold = false` is explicit: only the COLOR changes, the weight stays
      --     regular. NormalNC maps to the same group on purpose so the chat doesn't
      --     dim while you work in the code window, and `bg = "NONE"` keeps the
      --     transparent background.
      local chat_highlights = {
        {
          name = "CodeCompanionInlineCode",
          from = { "@markup.raw.markdown_inline" },
          opts = { fg = "#8ab4d8", bg = "NONE" },
        },
        {
          name = "CodeCompanionChatText",
          from = { "Normal", "NormalNC" },
          -- opts = { fg = "#d4d4d4", bg = "NONE", bold = false },  -- until 2026-08-05, too hot
          -- opts = { fg = "#c4c4c4", bg = "NONE", bold = false },  -- bracket top, read bright
          -- opts = { fg = "#b0b0b0", bg = "NONE", bold = false },  -- bracket bottom, read faded
          opts = { fg = "#bbbbbb", bg = "NONE", bold = false },
        },
      }

      -- Copilot Chat style markdown (2026-11-22). render-markdown draws the chat
      -- (overrides.filetype.codecompanion in plugins/render-markdown.lua); these
      -- groups give it VS Code Copilot Chat's look, chat window only:
      --   * headings + **bold**: a terminal has no font sizes, so colour gives the
      --     two levels Copilot gets from size (Myo picked option D, 2026-11-22;
      --     A neutral #c4c4c4 and B brighter #dcdcdc read as "same white").
      --       headings  #c48956  palette.variants.boolean.orange_mid (muted orange)
      --       **bold**  #cfcea7  palette.variants.delimiter.pale_yellow (soft sand)
      --     Both low-chroma theme candidates, clear of the blue inline code.
      --   * inline `code`: colour only, NO background. A Copilot-style chip
      --     (surface.raised) shipped in #72 and Myo rejected it the same day
      --     (2026-11-22): dense answers turn into a row of boxes. Keep bg unset;
      --     the group must still exist, or RenderMarkdownCodeInline falls back to
      --     RenderMarkdownCode, which is remapped to the code-BLOCK panel below.
      --   * code blocks: one `surface.panel` step above the chat bg (#1e1e1d), the
      --     same small lift VS Code gives blocks over the chat panel. Mirrors Pmenu.
      --   * bullets: prose colour, not the theme's bold orange list marker.
      --   * quote bar + horizontal rule: a quiet grey line.
      -- `surface` is derived from the editor bg in config/ui.lua, so these follow
      -- a bg change. Colours are read at define time (startup + ColorScheme only).
      local surface = require("config.ui").surface
      local md_text = chat_highlights[2].opts.fg
      local heading_from = {}
      for level = 1, 6 do
        heading_from[level] = "@markup.heading." .. level .. ".markdown"
      end
      vim.list_extend(chat_highlights, {
        { name = "CodeCompanionChatHeading", from = heading_from, opts = { fg = "#c48956", bold = true } },
        -- Floating prompt title (display.input above): the heading orange on the
        -- float bg. FloatTitle needs its own bg, or the title cells show the editor
        -- bg as a band across the border. No `from`: applied by that float only.
        {
          name = "CodeCompanionPromptTitle",
          from = {},
          opts = {
            fg = "#c48956",
            bg = vim.api.nvim_get_hl(0, { name = "NormalFloat", link = false }).bg,
            bold = true,
          },
        },
        { name = "CodeCompanionChatStrong", from = { "@markup.strong" }, opts = { fg = "#cfcea7", bold = true } },
        { name = "CodeCompanionChatCode", from = { "RenderMarkdownCode" }, opts = { bg = surface.panel } },
        {
          name = "CodeCompanionChatCodeInline",
          from = { "RenderMarkdownCodeInline" },
          opts = { fg = "#8ab4d8" },
        },
        { name = "CodeCompanionChatBullet", from = { "RenderMarkdownBullet" }, opts = { fg = md_text } },
        -- Quote bar and `---` rule: quiet grey lines like textBlockQuote.border,
        -- not the bright default bar. `guide_active` = the active indent guide.
        {
          name = "CodeCompanionChatRule",
          from = { "RenderMarkdownQuote", "RenderMarkdownDash" },
          opts = { fg = surface.guide_active },
        },
      })

      -- Built once from the table above, in order, so the value is deterministic.
      local chat_winhighlight
      do
        local parts = {}
        for _, hl in ipairs(chat_highlights) do
          for _, from in ipairs(hl.from) do
            parts[#parts + 1] = from .. ":" .. hl.name
          end
        end
        chat_winhighlight = table.concat(parts, ",")
      end

      local function define_chat_highlights()
        for _, hl in ipairs(chat_highlights) do
          vim.api.nvim_set_hl(0, hl.name, hl.opts)
        end
      end

      -- A `:colorscheme` reload clears custom groups, so re-define on ColorScheme.
      local hl_group = vim.api.nvim_create_augroup("CodeCompanionChatHighlight", { clear = true })
      define_chat_highlights()
      vim.api.nvim_create_autocmd("ColorScheme", {
        group = hl_group,
        callback = define_chat_highlights,
      })

      -- Append rather than assign: CodeCompanion appends its own WinBar entries to
      -- 'winhighlight' (utils/ui.lua set_winbar), so we must not drop what's there.
      local function apply_chat_highlights(winnr)
        local current = vim.api.nvim_get_option_value("winhighlight", { win = winnr })
        if current:find(chat_winhighlight, 1, true) then
          return
        end
        local value = current ~= "" and (current .. "," .. chat_winhighlight) or chat_winhighlight
        vim.api.nvim_set_option_value("winhighlight", value, { win = winnr })
      end

      vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("CodeCompanionChatWidth", { clear = true }),
        pattern = "CodeCompanionChatOpened",
        callback = function(args)
          local bufnr = args.data and args.data.bufnr
          if type(bufnr) ~= "number" or not vim.api.nvim_buf_is_valid(bufnr) then
            return
          end

          local winnr = vim.fn.bufwinid(bufnr)
          if winnr == -1 or not vim.api.nvim_win_is_valid(winnr) then
            return
          end

          apply_chat_highlights(winnr)

          -- Width clamping only makes sense for the vertical split layout.
          local window = require("codecompanion.config").display.chat.window
          if window.layout ~= "vertical" then
            return
          end

          vim.api.nvim_win_set_width(winnr, clamp_chat_width())
        end,
      })

      -- Agentic edit confirmation: don't dump the diff into the chat. A small diff
      -- is fine but a large edit becomes an unreadable wall of diff, and we review
      -- with `cp` anyway. Replace the chat-side diff preview with a short message so
      -- it's never a blank prompt. present_diff is an exported module function whose
      -- `prompt` field is what renders above the option list; we wrap it and fall
      -- back to the original if the internal contract ever changes (update-safe).
      local ok_ap, approval = pcall(require, "codecompanion.interactions.chat.helpers.approval_prompt")
      if ok_ap and type(approval.present_diff) == "function" then
        local orig_present_diff = approval.present_diff
        approval.present_diff = function(diff_opts)
          local ok = pcall(function()
            diff_opts.approve({
              title = diff_opts.title,
              -- Short status only -- the key list ("Please select an option") is
              -- rendered right below by CodeCompanion, so don't repeat the keys here.
              prompt = "Edit complete — review the proposed diff before accepting.",
            })
          end)
          if not ok then
            return orig_present_diff(diff_opts)
          end
        end
      end

      -- Move the "Always accept" choice to the BOTTOM of the option list. The order
      -- is hardcoded in diff.lua's build_approval_choices (view -> always_accept ->
      -- accept -> reject -> cancel) and ignores the keymap `index`, so we reorder the
      -- choices on the exported request() instead -- the one place every approval
      -- prompt funnels through. Keeps the destructive option visually last to match
      -- its c4 key. pcall-guarded; on any failure the original order passes through.
      if ok_ap and type(approval.request) == "function" then
        local labels = require("codecompanion.interactions.chat.tools.labels")
        local orig_request = approval.request
        approval.request = function(chat, request_opts)
          pcall(function()
            if request_opts and type(request_opts.choices) == "table" then
              local reordered, always = {}, nil
              for _, c in ipairs(request_opts.choices) do
                -- Scope c1/c2/c3/c4 to post-edit confirmation prompts only.
                -- Do not mutate `interactions.shared.keymaps`: other
                -- CodeCompanion UI reads that table too.
                -- "Proposed edits" = ACP agents, "Proposed changes" = HTTP tools.
                local title = request_opts.title or ""
                if title:match("^Proposed edits") or title:match("^Proposed changes") then
                  if c.label == labels.accept then
                    c.keymap = "c1"
                  elseif c.label == labels.reject then
                    c.keymap = "c2"
                  elseif c.label == labels.cancel then
                    c.keymap = "c3"
                  elseif c.label == labels.always_accept then
                    c.keymap = "c4"
                  elseif c.label == labels.view then
                    c.keymap = "cp"
                  end
                end
                if c.label == labels.always_accept then
                  always = c
                else
                  reordered[#reordered + 1] = c
                end
              end
              if always then
                reordered[#reordered + 1] = always
                request_opts.choices = reordered
              end
            end
          end)
          return orig_request(chat, request_opts)
        end
      end

      -- Same scoped mapping for post-edit diff UIs: agent preview diff popups and
      -- ACP edit confirmations (inline diffs are left untouched). We remove only
      -- the buffer-local accept/reject/always maps in those confirmation buffers, not the shared
      -- CodeCompanion keymap table or unrelated UI maps.
      local ok_dui, diff_ui = pcall(require, "codecompanion.diff.ui")
      if ok_dui and type(diff_ui.show) == "function" then
        local orig_show = diff_ui.show
        diff_ui.show = function(diff, show_opts)
          show_opts = show_opts or {}
          local is_agent_edit = show_opts.tool_name == "edit_file"
          local is_acp_confirmation = show_opts.skip_default_keymaps == true
            and show_opts.chat_bufnr
            and show_opts.keymaps
            and show_opts.keymaps.on_reject
            and type(show_opts.banner) == "string"
            and show_opts.banner:find("Accept", 1, true)
          local is_confirmation = is_agent_edit or is_acp_confirmation
          if is_confirmation then
            local sk = require("codecompanion.config").interactions.shared.keymaps
            if is_acp_confirmation then
              show_opts.banner = string.format(
                "c4 Always Accept | c1 Accept | c2 Reject | %s/%s Next/Prev | q Close",
                sk.next_hunk.modes.n,
                sk.previous_hunk.modes.n
              )
            elseif show_opts.banner == nil then
              show_opts.banner = string.format(
                "c1 Accept | c2 Reject | c4 Always Accept | %s/%s Next/Prev hunks | q Close",
                sk.next_hunk.modes.n,
                sk.previous_hunk.modes.n
              )
            end
          end
          local ui = orig_show(diff, show_opts)
          if is_acp_confirmation and ui and ui.bufnr then
            vim.schedule(function()
              if not vim.api.nvim_buf_is_valid(ui.bufnr) then
                return
              end
              local sk = require("codecompanion.config").interactions.shared.keymaps
              local remap = {
                { from = sk.always_accept.modes.n, to = "c4" },
                { from = sk.accept_change.modes.n, to = "c1" },
                { from = sk.reject_change.modes.n, to = "c2" },
              }
              for _, m in ipairs(remap) do
                local old = vim.api.nvim_buf_call(ui.bufnr, function()
                  return vim.fn.maparg(m.from, "n", false, true)
                end)
                if old and old.buffer == 1 and old.callback then
                  vim.keymap.set("n", m.to, old.callback, {
                    buffer = ui.bufnr,
                    desc = old.desc,
                    silent = true,
                    nowait = true,
                  })
                  pcall(vim.keymap.del, "n", m.from, { buffer = ui.bufnr })
                end
              end
            end)
          elseif is_confirmation and ui and ui.bufnr then
            local km = require("codecompanion.diff.keymaps")
            local sk = require("codecompanion.config").interactions.shared.keymaps
            pcall(vim.keymap.del, "n", sk.accept_change.modes.n, { buffer = ui.bufnr })
            pcall(vim.keymap.del, "n", sk.reject_change.modes.n, { buffer = ui.bufnr })
            pcall(vim.keymap.del, "n", sk.always_accept.modes.n, { buffer = ui.bufnr })
            vim.keymap.set("n", "c1", function()
              km.accept_change.callback(ui)
            end, { buffer = ui.bufnr, desc = "Accept all changes", silent = true, nowait = true })
            vim.keymap.set("n", "c2", function()
              km.reject_change.callback(ui)
            end, { buffer = ui.bufnr, desc = "Reject all changes", silent = true, nowait = true })
            vim.keymap.set(
              "n",
              "c4",
              function()
                km.always_accept.callback(ui)
              end,
              { buffer = ui.bufnr, desc = "Always accept changes from this chat buffer", silent = true, nowait = true }
            )
          end
          return ui
        end
      end

      -- "AI is working" feedback via fidget (Cursor/VSCode-style indicator).
      -- Driven off the request lifecycle with a refcount: the inline assistant
      -- fires two requests (a hidden classification call, then generation), so
      -- we keep one handle alive while any request is in flight and close it
      -- once the count returns to zero. The deferred close bridges the brief gap
      -- between the two calls so the spinner doesn't flicker; accept/reject fires
      -- no request, so the spinner is always gone before you act on the diff.
      local group = vim.api.nvim_create_augroup("CodeCompanionFidget", { clear = true })
      local handle = nil
      local count = 0

      local function open()
        if handle then
          return
        end
        local ok, progress = pcall(require, "fidget.progress")
        if not ok then
          return
        end
        handle = progress.handle.create({
          title = "CodeCompanion",
          message = "Generating…",
          lsp_client = { name = "codecompanion" },
        })
      end

      local function close()
        if handle then
          handle.message = "Done"
          handle:finish()
          handle = nil
        end
      end

      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionRequestStarted",
        callback = function()
          count = count + 1
          open()
        end,
      })
      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionRequestFinished",
        callback = function()
          count = math.max(0, count - 1)
          if count == 0 then
            -- Defer so a follow-up request (classify -> generate) reuses the
            -- same handle instead of closing and reopening it.
            vim.defer_fn(function()
              if count == 0 then
                close()
              end
            end, 200)
          end
        end,
      })

      -- Keep the chat panel fully rendered in every mode. CodeCompanion sets the
      -- chat buffer to conceallevel=2 and lets treesitter conceal markdown symbols
      -- (backticks/emphasis), but leaves concealcursor='' -- so the cursor line and
      -- any visual selection flip to raw. Concealing in normal+visual+insert+command
      -- stops that toggling. Scoped to the chat filetype; real .md files untouched.
      vim.api.nvim_create_autocmd("FileType", {
        group = group,
        pattern = "codecompanion",
        callback = function()
          vim.opt_local.concealcursor = "nvic"
        end,
      })

      -- Re-fold "Context:" blocks that lost their fold (Myo, 2026-11-29).
      -- Manual folds belong to a window. CodeCompanion folds a new Context block
      -- inside nvim_buf_call; if the reply finishes while the chat panel is hidden
      -- that runs in a throwaway window, so the fold is lost and the block shows
      -- expanded when the panel opens again. Runs when the panel opens: one pass
      -- over the chat lines, nothing per keystroke or per streamed chunk.
      -- Synchronous, not vim.schedule: see the reasoning/tool-call repair below.
      -- WARN: SILENT FAILURE. Plugin internals (CodeCompanion v20.2): `Folds:create_context_fold`
      -- and the context block layout (header line, then `> ` item lines). If either
      -- changes on a plugin bump this silently does nothing (pcall); re-check both.
      local function refold_context(bufnr)
        local winnr = vim.fn.bufwinid(bufnr)
        if winnr == -1 or not require("codecompanion.config").display.chat.fold_context then
          return
        end
        local header = require("codecompanion.interactions.chat.context").HEADER
        local folds = require("codecompanion.interactions.chat.ui.folds")
        local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
        local row = 1
        local in_fence = false
        while row <= #lines do
          if lines[row]:sub(1, 3) == "```" then
            in_fence = not in_fence
          end
          -- CodeCompanion writes the block right under a turn header and a blank
          -- line ("## Me", "", "> Context:"). Without that check a reply quoting
          -- "> Context:" (in a blockquote or a code block) got folded too.
          if
            not in_fence
            and lines[row] == header
            and lines[row - 1] == ""
            and (lines[row - 2] or ""):match("^## ")
          then
            local last = row
            while lines[last + 1] and lines[last + 1]:sub(1, 2) == "> " do
              last = last + 1
            end
            -- A single item folds too, as CodeCompanion does (prompt/buffer.lua
            -- fold_context folds the header through the last item).
            -- `foldlevel == 0` means NO fold here, so only a lost fold is
            -- re-created. Not `foldclosed == -1`: that is also true for a block
            -- you opened with `za`, which would collapse again on every reopen.
            vim.api.nvim_win_call(winnr, function()
              if last > row and vim.fn.foldlevel(row) == 0 then
                -- Folding moves the cursor; restore the view so the panel does not jump.
                local view = vim.fn.winsaveview()
                folds:create_context_fold(bufnr, row - 1, last - 1, header)
                vim.fn.winrestview(view)
              end
            end)
            row = last
          end
          row = row + 1
        end
      end

      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionChatOpened",
        callback = function(args)
          local bufnr = args.data and args.data.bufnr
          if type(bufnr) ~= "number" then
            return
          end
          if vim.api.nvim_buf_is_valid(bufnr) then
            pcall(refold_context, bufnr)
          end
        end,
      })

      -- Fold each run of consecutive tool-call lines ("Read ...", "Execute ...")
      -- into one closed line, "  7 tool calls", once a reply finishes (Myo,
      -- 2026-11-22). A single call folds too, as "  1 tool call" (2026-11-30):
      -- same height, but a short label instead of a long, wrapping command.
      -- `za` opens a run; `K` on a line still shows its details.
      -- Runs while the reply streams stay open, so progress stays visible.
      -- Cost: one extmark query + a few `:fold` per reply, nothing per keystroke.
      --
      -- WARNING: plugin internals (CodeCompanion v20.2), no public API for this:
      --   * tool-call lines are found by the "CodeCompanion-tool_calls" extmark
      --     namespace (ui/tool_calls.lua ToolCalls.mark);
      --   * the fold label goes into ui/folds.lua `Folds.fold_summaries` as type
      --     "reasoning", so the plugin's own foldtext draws it.
      -- If either is renamed on a plugin bump, this silently does nothing (pcall);
      -- re-check both after every CodeCompanion update.
      local function fold_tool_calls(bufnr)
        local ns = vim.api.nvim_get_namespaces()["CodeCompanion-tool_calls"]
        local winnr = vim.fn.bufwinid(bufnr)
        if not ns or winnr == -1 then
          return
        end
        local rows = {}
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})) do
          rows[#rows + 1] = mark[2]
        end
        table.sort(rows)

        local folds = require("codecompanion.interactions.chat.ui.folds")
        local function fold(first, last, count)
          if vim.api.nvim_win_call(winnr, function()
            return vim.fn.foldlevel(first + 1)
          end) > 0 then
            return -- already folded (on an earlier reply, or opened with `za`)
          end
          local label = count == 1 and "  1 tool call" or ("  " .. count .. " tool calls")
          folds.fold_summaries[bufnr] = folds.fold_summaries[bufnr] or {}
          folds.fold_summaries[bufnr][first] = { content = label, type = "reasoning" }
          vim.api.nvim_win_call(winnr, function()
            vim.cmd(string.format("%d,%dfold", first + 1, last + 1))
          end)
        end

        -- A run continues across blank lines only.
        local first, last, count = nil, nil, 0
        for _, row in ipairs(rows) do
          local joined = last
            and vim.trim(table.concat(vim.api.nvim_buf_get_lines(bufnr, last + 1, row, false), "")) == ""
          if joined then
            last, count = row, count + 1
          else
            if first then
              fold(first, last, count)
            end
            first, last, count = row, row, 1
          end
        end
        if first then
          fold(first, last, count)
        end
      end

      -- One full markdown render when a reply finishes. render-markdown's debounce
      -- is leading-edge only (lib/decorator.lua: it renders on the first event,
      -- then ignores events until 100 ms pass with none), and CodeCompanion writes
      -- every 25 ms while streaming. So a fast reply could end with its last lines
      -- still raw until you moved the cursor, and always did when the chat was not
      -- the focused window. One forced render per reply, ~7 ms for 350 lines.
      -- CAVEAT: mid-stream, the newest lines can still show raw until the stream
      -- pauses; this only guarantees the finished reply. pcall: no-op if
      -- render-markdown is missing or disabled for the buffer.
      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionChatDone",
        callback = function(args)
          local bufnr = args.data and args.data.bufnr
          if type(bufnr) ~= "number" then
            return
          end
          vim.schedule(function()
            if vim.api.nvim_buf_is_valid(bufnr) then
              pcall(function()
                require("render-markdown").render({ buf = bufnr, event = "CodeCompanionChatDone" })
              end)
              pcall(fold_tool_calls, bufnr)
            end
          end)
        end,
      })

      -- Re-fold "### Reasoning" sections that lost their fold (Myo, 2026-11-30).
      -- Same cause as Context above: CodeCompanion folds reasoning inside
      -- nvim_buf_call, so a reply that finishes while the panel is hidden leaves it
      -- expanded. Only a section with NO fold is folded (`foldlevel == 0`), so one
      -- opened with `za` stays open. Fenced code is skipped, so a `### Reasoning`
      -- line inside a code block is not mistaken for a section.
      -- WARN: SILENT FAILURE. Plugin internals (CodeCompanion v20.2): the
      -- `### Reasoning` / `### Response` headings, `Folds:recreate` and the `chat_fold` icon label
      -- (ui/folds.lua `create_reasoning_fold`). If any changes on a plugin bump
      -- this silently does nothing (pcall); re-check all three.
      local function refold_reasoning(bufnr)
        local chat_config = require("codecompanion.config").display.chat
        local winnr = vim.fn.bufwinid(bufnr)
        if winnr == -1 or not (chat_config.fold_reasoning and chat_config.show_reasoning) then
          return
        end
        local folds = require("codecompanion.interactions.chat.ui.folds")
        local label = "  " .. chat_config.icons.chat_fold .. " ..."
        local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
        local heading -- 1-based row of the open `### Reasoning` heading

        -- Folds the section body: the line after the heading to `last` (1-based),
        -- trailing blank lines dropped. Two lines or more, as CodeCompanion does.
        -- Only a section closed by `### Response` is real reasoning: CodeCompanion
        -- writes that heading when it leaves a reasoning block, which is also
        -- when it folds (ui/builder.lua SEPARATORS). A `### Reasoning` heading in
        -- the ANSWER is followed by some other heading, and stays unfolded.
        local function close(last, is_response)
          if not heading or not is_response then
            heading = nil
            return
          end
          while last > heading and vim.trim(lines[last]) == "" do
            last = last - 1
          end
          local first = heading + 1
          heading = nil
          if last <= first then
            return
          end
          vim.api.nvim_win_call(winnr, function()
            if vim.fn.foldlevel(first) == 0 then
              -- Folding moves the cursor; restore the view so the panel does not jump.
              local view = vim.fn.winsaveview()
              folds:recreate(bufnr, first - 1, last - 1, { type = "reasoning", content = label })
              vim.fn.winrestview(view)
            end
          end)
        end

        local in_fence = false
        for row, line in ipairs(lines) do
          if line:sub(1, 3) == "```" then
            in_fence = not in_fence
          elseif not in_fence and line:match("^#%#?%#?%s") then
            -- Any level 1-3 heading ends the open section (markdown sections).
            close(row - 1, line:match("^###%s+Response%s*$") ~= nil)
            if line:match("^###%s+Reasoning%s*$") then
              heading = row
            end
          end
        end
        -- A section still open at the end has no `### Response`: not folded.
      end

      -- When the chat panel opens, fold whatever lost its fold while the panel was
      -- hidden: reasoning sections, and tool-call runs (fold_tool_calls needs a
      -- visible window, so a reply that finished while hidden never got them).
      -- Context blocks are handled by the ChatOpened autocmd above. Skipped while a
      -- reply is still streaming, so the live reply stays readable; ChatDone and
      -- CodeCompanion fold it when it finishes. One pass per panel open, nothing
      -- per keystroke or per streamed chunk.
      -- Synchronous on purpose, like the Context repair above: ChatOpened fires
      -- after the window exists and before the next redraw, so the panel never
      -- shows a frame with the sections expanded. With vim.schedule, 1-2 frames
      -- (~7 ms) showed them open before they folded (E2E, 4/4 runs, 2026-11-30).
      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionChatOpened",
        callback = function(args)
          local bufnr = args.data and args.data.bufnr
          if type(bufnr) ~= "number" then
            return
          end
          if not vim.api.nvim_buf_is_valid(bufnr) then
            return
          end
          local ok, chat = pcall(function()
            return require("codecompanion.interactions.chat").buf_get_chat(bufnr)
          end)
          if ok and chat and chat.current_request then
            return
          end
          pcall(refold_reasoning, bufnr)
          pcall(fold_tool_calls, bufnr)
        end,
      })

      -- Panel reopened WHILE a reply streams: the repair above is skipped, and a
      -- reasoning fold lost while hidden would stay open after the reply ends
      -- (the ChatDone handler above only folds tool calls). One pass per reply.
      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionChatDone",
        callback = function(args)
          local bufnr = args.data and args.data.bufnr
          if type(bufnr) ~= "number" then
            return
          end
          vim.schedule(function()
            if vim.api.nvim_buf_is_valid(bufnr) then
              pcall(refold_reasoning, bufnr)
            end
          end)
        end,
      })

      -- Auto-attach the current file to a NEW chat (the file you opened from).
      -- CodeCompanion can't read a file from a pasted path -- it only sees what's
      -- attached as context -- so we format the origin buffer's CONTENTS and add
      -- it to the chat's context list (shown as a reference, like the CLAUDE.md
      -- rules). Fires only on chat creation, so toggling an existing chat won't
      -- re-add. All pcall-guarded: if a future API change breaks it, the chat
      -- still opens, just without the auto-attached file (no error spam).
      --
      -- Attaches as a BUFFER (`- <buf>Makefile</buf>`), deliberately, NOT as a file
      -- (`- <file>Makefile</file>`) like `/file` produces. Switching to a file
      -- context was tried and reverted: it needs extra code to keep the line
      -- numbers the buffer formatter gives for free, and it reads from DISK, so
      -- unsaved edits would not reach the model. The only thing it buys is that its
      -- id matches `/file`, so adding the same file that way later dedupes instead
      -- of sending the contents twice -- not worth the code.
      vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionChatCreated",
        callback = function(args)
          local bufnr = args.data and args.data.bufnr
          if not bufnr then
            return
          end
          vim.schedule(function()
            local cc = require("codecompanion")
            local chat = cc.buf_get_chat and cc.buf_get_chat(bufnr)
            if not chat or not chat.buffer_context then
              return
            end
            local origin = chat.buffer_context.bufnr
            if not origin or not vim.api.nvim_buf_is_valid(origin) then
              return
            end
            local path = vim.api.nvim_buf_get_name(origin)
            -- Only real, on-disk files -- skip [No Name], pickers, terminals, etc.
            if path == "" or vim.bo[origin].buftype ~= "" then
              return
            end
            local ok, helpers = pcall(require, "codecompanion.interactions.chat.helpers")
            if not ok then
              return
            end
            -- Returns ONE table { content, id, filename }. It changed silently
            -- before, so re-check this block on every plugin bump.
            local got, buffer = pcall(helpers.format_buffer_for_llm, origin, path, {
              message = "Here is the content from a file (including line numbers)",
            })
            if not got or type(buffer) ~= "table" or not buffer.id then
              return
            end
            -- Same two calls as CodeCompanion's own `#buffer`
            -- (shared/editor_context/buffer.lua). The message MUST carry
            -- `context.path`: ACP adapters (claude_code, codex) send a buffer as
            -- "Sharing the following file as context: <path>" and silently DROP a
            -- buffer message without a path (adapters/acp/helpers.lua). Do NOT go
            -- back to `chat:add_context`: it stores only the id, so the file was
            -- listed under Context but never reached Claude (found 2026-11-30).
            -- WARN: SILENT FAILURE if a plugin bump renames these fields.
            pcall(function()
              chat:add_message(
                { role = require("codecompanion.config").constants.USER_ROLE, content = buffer.content },
                {
                  _meta = { source = "editor_context", tag = "buffer" },
                  context = { id = buffer.id, path = path },
                  visible = false,
                }
              )
              chat.context:add({ source = "buffer", id = buffer.id, bufnr = origin, path = path })
            end)
            -- The first item starts the Context block, and CodeCompanion folds
            -- only items added to an existing block (prompt/buffer.lua
            -- add_context), so a plain chat's 1-item block would stay open.
            pcall(refold_context, bufnr)
          end)
        end,
      })
    end,
    keys = {
      -- Inline ask. Run with NO prompt text, :CodeCompanion opens v20's floating
      -- "CodeCompanion Prompt" input at the cursor (send: <C-s>, or <CR> in normal
      -- mode; q/<Esc> closes). Typing the prompt after the command instead skips
      -- the float and uses the cmdline. `:` in visual mode adds the `'<,'>` range.
      -- Normal mode selects the current line first (`V`) so the edit stays
      -- anchored to it, as before.
      {
        "<leader>ai",
        "V:CodeCompanion<cr>",
        mode = "n",
        desc = "CodeCompanion: Inline ask (current line)",
      },
      -- Visual mode: the existing selection is the target.
      {
        "<leader>ai",
        ":CodeCompanion<cr>",
        mode = "x",
        desc = "CodeCompanion: Inline ask (selection)",
      },
      -- Agentic chat: opens a chat preloaded with edit tools so "fix/implement
      -- this" APPLIES to the buffer as an accept/reject diff instead of just
      -- printing a code block. `read_file` also lets it pull in other files by
      -- path. Auto-attaches the current file. No shell exec / create / delete --
      -- type `@cmd_runner` / `@create_file` in the prompt per-request if needed.
      {
        "<leader>aa",
        function()
          -- Note: CodeCompanion.chat()'s `tools` arg is NOT forwarded to the
          -- constructor, so we add the tools to the returned chat directly.
          local chat = require("codecompanion").chat()
          if chat and chat.tool_registry then
            pcall(function()
              chat.tool_registry:add("edit_file")
            end)
            pcall(function()
              chat.tool_registry:add("read_file")
            end)
          end
        end,
        mode = "n",
        desc = "CodeCompanion: Agentic chat (applies edits)",
      },
      -- Plain chat buffer (toggle): conversational, no auto-edits -- it prints
      -- code blocks you copy/apply yourself. Auto-attaches the current file.
      -- Async: submit, switch back to your code, keep editing while it streams.
      {
        "<leader>af",
        "<cmd>CodeCompanionChat Toggle<cr>",
        mode = "n",
        desc = "CodeCompanion: Chat buffer (plain)",
      },
      -- Add the current line (normal) or selection (visual) CONTENT to the chat as
      -- context -- this sends the actual code, unlike <leader>al/<leader>as which
      -- copy a path string (for Claude Code) that CodeCompanion cannot read.
      {
        "<leader>ae",
        "V:CodeCompanionChat Add<cr>",
        mode = "n",
        desc = "CodeCompanion: Add line to chat",
      },
      -- Normal mode needs the `V:` above: Add reads only a visual selection or a
      -- `'<,'>` range (utils/context.lua get), so a bare `<cmd>` added an empty
      -- code block. In visual mode the live selection is read directly.
      {
        "<leader>ae",
        "<cmd>CodeCompanionChat Add<cr>",
        mode = "x",
        desc = "CodeCompanion: Add selection to chat",
      },
      -- Reset the active chat's tool approvals -- undoes an accidental `c4`
      -- (Always Accept) so the diff confirmation prompt comes back. Approvals are
      -- per-chat, in-memory state; this clears them for the last chat buffer.
      {
        "<leader>ar",
        function()
          local chat = require("codecompanion").last_chat()
          if not chat then
            vim.notify("No active CodeCompanion chat", vim.log.levels.WARN, { title = "CodeCompanion" })
            return
          end
          require("codecompanion.interactions.chat.tools.approvals"):reset(chat.bufnr)
          vim.notify(
            "Chat approvals reset — confirmation re-enabled",
            vim.log.levels.INFO,
            { title = "CodeCompanion" }
          )
        end,
        mode = "n",
        desc = "CodeCompanion: Reset chat approvals (undo c4)",
      },
    },
  },
}
