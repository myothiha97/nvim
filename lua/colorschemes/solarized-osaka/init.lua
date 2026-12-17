-- Which highlight groups get the palette's colours, plus the UI-chrome overrides
-- that are not syntax at all. Colour VALUES live in palette.lua.
--
-- WHY EACH BLOCK BELOW EXISTS -- the measurements, the grammar traps, the
-- rejected alternatives and the "do not tune this" notes -- is in
-- notes/palette-reference.md, sections "Grammar traps" and "UI highlights".
-- Read it before changing a group list or a chrome value.
local palette = require("colorschemes.solarized-osaka.palette")
local ui_color = require("config.ui")

-- Changed-word colours in the `ghp` hunk preview (see the GitSigns block in
-- on_highlights). Each has its own trade-off; neither is strictly better:
--   "dark"   = dark bands, syntax colours kept. Calmer, less noise. Chosen and
--              on trial since 2026-11-13.
--   "bright" = bright blocks, dark text. Better readability and visibility,
--              but more glare. The backup if changed words get missed.
-- Details: notes/git/hunk-preview-colours.md
local GITSIGNS_WORDS = "dark"

-- Terminal background shows through the editor when true. Read by `transparent`
-- below and by the TabLineFill pin in on_highlights.
--
-- Always false in Neovide: it has no terminal behind it, so a colourless `Normal`
-- renders BLACK, and so does every cell without a background (the blank winbar row
-- in the oil popup was one). Neovide makes the solid background see-through itself
-- (`neovide_normal_opacity` in config/neovide.lua).
--
-- OPAQUE since 2026-12-12. Transparent let Ghostty's background (and the desktop
-- behind it, at background-opacity < 1) show through the editor while panels
-- and floats painted `ui.bg`, so the two never matched and contrast varied.
-- Opaque gives one solid surface painted from config/ui.lua.
local TRANSPARENT = false

return {
  "craftzdog/solarized-osaka.nvim",
  lazy = false,
  priority = 1000,
  opts = {
    styles = {
      comments = {
        -- Upright since 2026-11-08: slanted strokes render less cleanly on the 1x
        -- external monitor, and the lightness gap to body already marks comments.
        italic = false,
      },
      -- Upright keywords (`const`, `return`, `if`) too, since 2026-11-20. This
      -- covers `Keyword` and `@keyword`; the TSX/JS groups that hardcode italic
      -- are cleared in on_highlights.
      keywords = { italic = false },
    },

    -- WARN: SILENT FAILURE. Must be set explicitly (via TRANSPARENT). The plugin
    -- defaults `transparent` to `true`, so deleting or commenting this line
    -- re-enables transparency rather than disabling it. Opaque from 2026-09-04,
    -- transparent again since 2026-11-13.
    transparent = TRANSPARENT,
    -- ONE background for the whole editor, from lua/config/ui.lua. The ONE
    -- legitimate `on_colors` -- it does not reopen the syntax-ramp ban below.
    -- All three keys, or floats and sidebars show as panels that do not match.
    --
    -- `bg_statusline` FEEDS LUALINE, NOT THE NATIVE `StatusLine`, and both are
    -- left alone so the bar keeps its base03 band (#002c38, 2.2 L* above the
    -- background). TRIED AND REVERTED 2026-09-09: flattening it needs BOTH
    -- `c.bg_statusline` here (the shipped lualine theme reads it for section `c`
    -- and all three inactive sections) AND `StatusLine`/`StatusLineNC` in
    -- `on_highlights` (groups/editor.lua hardcodes those). Reverted because the
    -- band is not new -- the 2026-09-05 winbar flattening is what made it stand
    -- out, not a regression.
    --
    -- WARN: SILENT NO-OP. `bg_popup` must stay EQUAL to base04 -- it is not the
    -- key it looks like, and the completion menu depends on it. Measured.
    --
    -- The dark ramp (base04/base03/base02) follows `bg` too since 2026-10-29: the
    -- theme's teal values were tuned for the retired teal background. The theme
    -- derives `bg_popup` and `bg_highlight` from them BEFORE this hook runs, so
    -- both are re-pointed here or they keep the old teal.
    on_colors = function(c)
      local ui = require("config.ui")
      c.bg = ui.bg
      c.bg_float = ui.bg
      c.bg_sidebar = ui.bg
      -- c.bg_statusline = bg -- current live
      c.bg_statusline = ui.status_line.medium_matte -- tuned for bg medium_dark, 2026-11-09
      c.base04 = ui.surface.panel
      c.base03 = ui.surface.raised
      c.base02 = ui.surface.selection
      c.bg_popup = c.base04
      c.bg_highlight = c.base03
    end,
    -- NO `on_colors` FOR SYNTAX. The theme's base ramp (green500, orange500,
    -- blue500, cyan500) is shared with the UI, so a syntax choice there silently
    -- repaints git signs, diagnostics, the dashboard and indent guides. That is
    -- how the keyword colour turned git-added markers yellow on 2026-08-08.
    on_highlights = function(hl, c)
      -- Merge `fg` so a group keeps its italic/bold/underline/background.
      --
      -- WARN: SILENT FAILURE. Values here are heterogeneous -- a highlight table
      -- OR a bare string, the theme's shorthand for a link. Merging into a
      -- string throws; a link needs no help, its target is in the same list.
      local function paint(groups, fg)
        for _, g in ipairs(groups) do
          if type(hl[g]) == "table" then
            hl[g] = vim.tbl_extend("force", hl[g], { fg = fg })
          elseif hl[g] == nil then
            hl[g] = { fg = fg }
          end
        end
      end

      -- Both roles read `false` as "follow the theme's own ramp", which is why a
      -- build must write `false` and never `nil`. See palette.lua.
      local delimiter = palette.delimiter or c.base0

      local bracket = palette.bracket or palette.punctuation

      -- `. , ; : ?.` on their own role since 2026-11-25; `delimiter` still paints
      -- `Operator`. `false` keeps them together on `delimiter`.
      local separator = palette.separator or delimiter

      -- Painted rather than left to the theme so a build can raise body text.
      -- `paint` merges, so `Normal` keeps its background. The other 15 groups the
      -- theme puts on base0 are chrome and stay put.
      if palette.body then
        paint({ "Normal", "NormalFloat", "@variable" }, palette.body)
      end

      -- Lift syntax comments without changing base01, which also colors UI chrome.
      if palette.comment then
        paint({ "Comment" }, palette.comment)
      end

      -- The winbar sits on the editor background, not the statusline's (the theme
      -- links WinBar -> StatusLine, bg base03, which reads as a lighter strip).
      --
      -- ONLY the winbar. The statusline KEEPS its base03 band -- see the
      -- `bg_statusline` note above for why flattening it was tried and reverted.
      hl.WinBar = { link = "Normal" }
      hl.WinBarNC = { link = "NormalNC" }

      -- `Operator` is deliberately NOT here, but `@keyword.operator` (`and`,
      -- `or`, `not`) is: those are keywords spelled as operators.
      paint({
        "Statement",
        "Keyword",
        "@keyword",
        "@keyword.function",
        "@label",
        "@keyword.tsx",
        "@keyword.return.tsx",
        "@keyword.javascript",
        "@keyword.return.javascript",
      }, palette.keyword)

      -- The theme hardcodes `italic = true` on these four, ignoring
      -- `styles.keywords`, so they are cleared by hand.
      for _, g in ipairs({ "@keyword.tsx", "@keyword.return.tsx", "@keyword.javascript", "@keyword.return.javascript" }) do
        if type(hl[g]) == "table" then
          hl[g].italic = false
        end
      end

      paint({
        "Special",
        "Debug",
        "@variable.builtin",
        "@module.builtin",
        -- JSX tags are painted in their own block below. Same colour.
      }, palette.punctuation)

      paint({ "@punctuation.bracket" }, bracket)

      -- NOTHING IS LANGUAGE-SCOPED HERE. TS/JS/JSX/TSX held their brackets on
      -- `base0` until 2026-09-09, on the argument that a TS object literal puts
      -- key and value on the same teal so the brackets are the only marker of
      -- where it starts and ends. Dropped by request: one rung everywhere reads
      -- calmer than ecma being the exception. Put it back with
      -- `hl["@punctuation.bracket." .. lang] = { fg = c.base0 }` over
      -- `{ "tsx", "typescript", "javascript" }`.

      -- `${}` is a MODE SWITCH, not structure, so it keeps the accent -- and it
      -- has to stay readable INSIDE the string colour, which the neutral grey
      -- does not (17.7 separation against this accent's 32.9). Those were against
      -- the old cyan strings; against the green since 2026-09-24 it is 16.4.
      --
      -- PARKED (evening, 2026-09-24): the moves below live in custom-v4 and the
      -- custom-swap builds through `palette.escape`; `false` keeps the accent.
      --
      -- So it moved to the literal orange with the escapes below, by choice, the
      -- same day: TS `${}` and Python f-string `{}` were the last places yellow
      -- sat inside green (103 contacts in palette.py alone). Known cost: bash
      -- `${HOME}` reads orange `${`, yellow `HOME` (`@variable.builtin`), orange `}`.
      paint({ "@punctuation.special" }, palette.escape or palette.punctuation)

      -- if you only want the palette.boolean color for  @punctuation.special` comment above line and uncomment the line below
      -- paint({ "@punctuation.special" }, palette.boolean)

      -- `\n`, `\t`, `\"` inside a string. SAME REASONING as `${}` above: an
      -- escape is not string content, it is a switch out of it. The theme leaves
      -- it on an alarm dark red at 2.87:1, the lowest contrast in the palette, on
      -- characters that matter most in `fmt.Printf`-style code and regex.
      --
      -- On the literal orange since 2026-09-24, when strings went green: the
      -- accent yellow sat only 16.4 from the green, the orange 39.6. An escape is
      -- a literal, so no hue is added. `${}` joined it (see above). Rejected
      -- candidates: notes/string-and-member-colours.md.
      hl["@string.escape"] = { fg = palette.escape or palette.punctuation }
      -- Format verbs (`%s %d %w` in Go's printf family) read as escapes, as in
      -- GoLand. The base queries capture them, but the theme leaves the group
      -- unset, so they fell back to the string green.
      hl["@character.printf"] = { link = "@string.escape" }

      -- Legacy configuration: Constructors and parameters were previously coupled.
      -- paint({
      --   "@variable.parameter",
      --   "@constructor",
      --   "@constructor.tsx",
      -- }, palette.parameter)

      -- Apply the active parameter color (Coral Red by default).
      paint({
        "@variable.parameter",
      }, palette.parameter)

      -- Decouple constructors from parameters and map them to the Gold type color.
      paint({
        "@constructor",
        "@constructor.tsx",
      }, palette.type)

      -- Lua captures `{` as BOTH @punctuation.bracket and @constructor, so this
      -- pin is what stops a `palette.parameter` change recolouring every Lua
      -- table brace. Language-scoped: @constructor.lua resolves first.
      paint({ "@constructor.lua" }, bracket)

      -- JSX tag NAMES. Both captures MUST carry the same value -- the grammar
      -- matches one tag with BOTH and query order picks the winner, so splitting
      -- them renders `<DragAndDrop.Droppable>` in two colours. @tag.builtin.* is
      -- listed explicitly so theme drift cannot bring that back.
      --
      -- Language-scoped, so nothing here reaches Go/Python/Lua/bash/plain TS.
      -- KNOWN COST: 30.2% of glyphs in markup-heavy TSX. That is a DOSE problem,
      -- not a colour problem -- retuning the hex cannot change coverage.
      paint({
        "@tag.tsx",
        "@tag.javascript",
        "@tag.builtin.tsx",
        "@tag.builtin.javascript",
      }, palette.punctuation)

      -- Tag wrappers (`<`, `>`, `/`) FOLLOW BODY TEXT, so dense markup gets a
      -- quieter frame. They were pinned to `c.base0` while body was base0 too;
      -- when body moved to `body.midpoint` (2026-09-09) that left the two only
      -- dE00 2.6 apart -- a pair that looks identical but is not, which is worse
      -- than either sharing or clearly differing. Tracking `palette.body` keeps
      -- the original intent and cannot drift again.
      --
      -- Keep language-scoped: ordinary comparison and division operators still
      -- follow the syntax palette.
      paint({
        "@tag.delimiter.tsx",
        "@tag.delimiter.vue",
        "@tag.delimiter.html",
        "@tag.delimiter.javascript",
      }, palette.body or c.base0)

      -- This group is `,` `;` `:` AND the `.` of every member access, so on the
      -- keyword colour it put an accent mark on nearly every line of Go and TS.
      paint({ "@punctuation.delimiter" }, separator)

      -- Written as tables because `paint` skips bare string links, and these two
      -- link OUTSIDE the lists above, so skipping would leave them resolving
      -- wrong: @keyword.import -> PreProc -> an alarm red that reads as a
      -- diagnostic, and @keyword.operator -> Operator, which goes neutral below.
      --
      -- PARKED (evening, 2026-09-24): violet lives in custom-v4 and the
      -- custom-swap builds through `palette.import`; `false` keeps the accent.
      --
      -- `import`/`package`/`from` are keywords, so the keyword violet since
      -- 2026-09-24 (was the accent yellow, 16.4 from the green import paths under
      -- them; violet is 63.6). Dose: notes/string-and-member-colours.md.
      hl["@keyword.import"] = { fg = palette.import or palette.punctuation }

      -- Decorators (Python `@dataclass`, TS/NestJS `@Injectable()`). SAME DEFECT
      -- as `@keyword.import`: `@attribute` -> PreProc -> #db302d, byte-identical
      -- to DiagnosticError, so a decorator was painted in the "error" colour.
      -- Uses `palette.punctuation` because `@attribute.builtin` already resolved
      -- there via `Special`, so both decorator kinds now match.
      hl["@attribute"] = { fg = palette.punctuation }
      hl["@keyword.operator"] = { fg = palette.keyword }

      -- Nothing paints Lua's grammar keywords, deliberately: that was tried
      -- twice in 2026-08-09 and rejected wholesale. See palette.lua.

      -- No markup/markdown groups in any of these lists, on purpose: markdown is
      -- prose and keeps the theme's own colours. Exclusion list in the doc.
      paint({
        "Function",
        "Identifier",
      }, palette.func)

      -- Builtin CALLABLES are functions, so they go on the function colour.
      -- `@function.builtin` and `@function.method.builtin` link to `Special`
      -- upstream, which this file paints with the warm accent -- so Lua's
      -- `require`/`pcall`/`tostring`, bash's `echo`, and Python's `print`/`len`
      -- rendered in the accent while every user-defined call beside them was
      -- blue. The distinction the accent was drawing (builtin vs yours) is not
      -- one worth a hue: what you read is "this is a call".
      --
      -- `@variable.builtin` (`self`, `vim`, `this`) deliberately STAYS on the
      -- accent -- those are values, not calls, and there are few of them.
      --
      -- Written as tables, not `paint`: both groups are bare string links in the
      -- theme, and `paint` skips those by design (see the helper). Going through
      -- `paint` here silently did nothing.
      hl["@function.builtin"] = { fg = palette.func_call or palette.func }
      hl["@function.method.builtin"] = { fg = palette.func_call or palette.func }

      -- Declarations vs calls. CLOSED 2026-11-27 on one blue: both roles are
      -- `false` in every build, so all four groups equal `palette.func` and this
      -- block only keeps a future split to one line. The base queries capture
      -- `@function` / `@function.method` ONLY at a definition and `.call` at a
      -- call site, in every language (checked against the pinned
      -- nvim-treesitter), so two group values are the whole change: no query,
      -- no runtime cost. Builtin calls (above) follow the call colour.
      --
      -- WARN: SILENT FAILURE. The theme links `@function.call` -> `@function`
      -- and `@function.method.call` -> `@function.method`, so all four are set
      -- explicitly; setting only the declaration pair would drag calls with it.
      -- With both roles `false` all four equal `palette.func`, as before.
      local func_declaration = palette.func_declaration or palette.func
      local func_call = palette.func_call or palette.func
      hl["@function"] = { fg = func_declaration }
      hl["@function.method"] = { fg = func_declaration }
      hl["@function.call"] = { fg = func_call }
      hl["@function.method.call"] = { fg = func_call }

      -- The theme overrides `@variable.typescript`/`.javascript` yellow but has
      -- no `.tsx`/`.jsx` equivalent, so `.ts` variables were yellow while `.tsx`
      -- stayed white. Link both back to `@variable`.
      hl["@variable.typescript"] = { link = "@variable" }
      hl["@variable.javascript"] = { link = "@variable" }

      -- Symbolic operators go neutral. The theme paints Operator with the keyword
      -- colour, which is what made that colour feel brighter in some files but
      -- not others -- measured at an 11x coverage spread between two Lua files in
      -- the same repo. `=` is punctuation, not a keyword. `and`/`or`/`not` are
      -- the exception and stay on the keyword list above, which must come after
      -- this or it reaches them via @keyword.operator -> @operator -> Operator.
      hl.Operator = { fg = delimiter }

      -- The ternary `?` and `:` are symbolic operators too, but the base queries
      -- capture them as @keyword.conditional.ternary, which falls back to the
      -- keyword colour. Link them to the neutral Operator above.
      hl["@keyword.conditional.ternary"] = { link = "Operator" }

      -- Native CSS fallback: reuse syntax roles instead of Function/PreProc/Noise.
      -- Explicit links survive css.vim's later `hi def link` without buffer hooks.
      -- Function regions supply the colour of otherwise uncaptured calc operators.
      for group, target in pairs({
        cssBraces = "@punctuation.bracket",
        cssMathParens = "@punctuation.bracket",
        cssNoise = "@punctuation.delimiter",
        cssClassNameDot = "@punctuation.delimiter",
        cssAttrComma = "@punctuation.delimiter",
        cssFunctionComma = "@punctuation.delimiter",
        cssMediaComma = "@punctuation.delimiter",
        cssSelectorOp = "Operator",
        cssSelectorOp2 = "Operator",
        cssFunction = "Operator",
        cssMathGroup = "Operator",
        cssAtRule = "@keyword",
        cssAtKeyword = "@keyword",
        cssAtRuleLogical = "@keyword",
        cssPseudoClass = "@keyword",
        cssPseudoClassId = "@keyword",
        cssPagePseudo = "@keyword",
      }) do
        hl[group] = { link = target }
      end

      -- Setting the base group is the whole fix: @type, @type.builtin,
      -- @type.definition, Typedef, Structure and every @lsp.type.* link to it.
      hl.Type = { fg = palette.type }

      -- Booleans. Assigned to the BASE group because the whole chain is bare
      -- string links (`@boolean` -> `Boolean` -> `Constant`) and `paint` skips
      -- strings by design. Setting `Boolean` breaks that link, so `Constant`
      -- itself is untouched and `@boolean` follows automatically.
      hl.Boolean = { fg = palette.boolean }

      -- Numbers, on the same value as booleans and named constants -- the
      -- Tokyo Night grouping, where one colour carries every literal constant.
      -- Set on `Number` rather than `Constant`: `Float` links to `Number`, so
      -- this covers `@number` AND `@number.float`, while `Constant` keeps the
      -- theme's cyan. Before this, `@number` was
      -- dE2000 0.0 from `@string` -- a numeric literal and a string literal
      -- were the same colour.
      hl.Number = { fg = palette.boolean }

      -- Named constants (SCREAMING_SNAKE). Were the theme's `Constant` cyan,
      -- dE2000 0.0 from both `@string` and `@number`.
      --
      -- WARN: set on the CAPTURES, not on `Constant` -- `Constant` is also
      -- `@character` and (until `Number` is set above) every numeric literal, so
      -- assigning the base group reaches further than intended.
      -- See notes/palette-reference.md, "Named constants".
      hl["@constant"] = { fg = palette.boolean }
      hl["@constant.macro"] = { fg = palette.boolean }
      hl["@constant.builtin"] = { fg = palette.boolean }
      -- Go struct FIELDS, every grammatical position on one value. Go names the
      -- same field in three spots and the base queries capture each differently,
      -- so `Width` was teal in `type R struct { Width float64 }`, teal again in
      -- `R{Width: 3}` and BLUE in `r.Width` -- three colours for one name.
      -- `@property` is the access one, which is why field reads looked like calls.
      --
      -- On the accent rather than a colour of its own: fields are what you
      -- actually read in Go, where the receiver is usually one letter, and the
      -- accent is the palette's loudest value.
      --
      -- GO ONLY, and language-scoped rather than painted then undone --
      -- `@variable.member.go` resolves before `@variable.member`, so no other
      -- language needs excluding. The same captures in TS/JS also cover object
      -- members, where a warm colour flooded whole files, so every other language
      -- keeps the theme's own cyan500. `@variable.member.key` links to
      -- `@variable.member` below, so keys sit with member access, not strings.
      --
      -- KNOWN COST: the accent now carries parameters, builtin constants AND
      -- every field position, making it by far the densest colour in a
      -- struct-heavy Go file (imports and escapes left it on 2026-09-24). It
      -- clears the Go literals by dE 27.7, so `Width: 3` still reads as two things.
      --
      -- Rejected on the way here, both 2026-09-08: `@variable.member` on the
      -- keyword violet for all non-Go languages (a field and a keyword read as
      -- one class), and a dedicated salmon for Go (one warm hue too many). See
      -- notes/palette-reference.md.
      -- `palette.field` lets a build hold fields on their own value (2026-09-24,
      -- all-orange builds, so `Width: 3` does not read as one orange run).
      for _, group in ipairs({
        "@variable.member.go",
        "@variable.parameter.go",
        "@variable.member.key.go",
        -- "@variable.",
        "@property.go",
      }) do
        -- hl[group] = { fg = palette.field or palette.punctuation }
        hl[group] = { fg = palette.punctuation }
        hl["@variable.parameter.go"] = { fg = palette.field } -- for go orange field color is better for readability
        -- hl["@variable.member.go"] = { fg = palette. }
        -- hl["@variable.member.key.go"] = { fg = palette.variants.keyword.olive }
        -- hl["@variable.parameter.go"]
      end

      -- Object-literal and type-literal KEYS, normalised. The base ecma queries
      -- file a bare key as @variable.member and a quoted key as @string, so
      -- `{ Cash: 1, 'Credit Card': 2 }` showed its two keys in two colours for
      -- no reason but the quoting. `after/queries/{typescript,tsx,javascript}`
      -- re-capture the key position as @variable.member.key; member ACCESS
      -- (`obj.attr`) keeps @variable.member and stays on the member colour.
      --
      -- Linked to @variable.member since 2026-09-24, so a key and the string
      -- value it introduces read as two things (`url: 'x'`). Until then it
      -- linked to @string, and key, member and string were all one cyan.
      --
      -- WARN: keys now FOLLOW the member colour. Giving `member` a colour of its
      -- own moves every object key with it, which is what flooded object-literal
      -- files with salmon on 2026-09-08. Re-measure dose before doing that.
      hl["@variable.member.key"] = { link = "@variable.member" }
      -- Member access (`obj.attr`) and, through the link above, object keys, on their
      -- own colour when a build sets `palette.member`. `false` keeps the theme cyan.
      -- Go is untouched: `@variable.member.go` is set above and resolves first.
      if palette.member then
        hl["@variable.member"] = { fg = palette.member }
      end

      -- Strings, green in EVERY language since 2026-09-24 (`palette.string`).
      -- `false` keeps the theme cyan. `Character` is a bare link to `Constant` in
      -- the theme, which `paint` skips, so it is assigned directly; a rune or char
      -- literal is a string literal and moves with it.
      --
      -- A per-language version (green only where members are cyan) was tried and
      -- dropped the same day: cyan lost on legibility everywhere. Numbers:
      -- notes/string-and-member-colours.md.
      if palette.string then
        paint({ "String", "@string.documentation" }, palette.string)
        hl.Character = { fg = palette.string }
        -- WARN: SILENT FAILURE. The theme links `@markup.raw` to `String`, and
        -- markdown code blocks (`@markup.raw.block.markdown`) and :help examples
        -- fall back to it, so moving `String` repainted every doc code block in
        -- the string colour (Lua hovers: the indented blocks from Vim's docs).
        -- Code is not a string literal. Was pinned to cyan500 (APCA Lc ~42, the
        -- dimmest text in a hover) until 2026-12-12; now the shared body text.
        hl["@markup.raw"] = { fg = ui_color.text.primary }
      end

      -- Go-only overrides (`palette.go`, a table of role -> value), so a build
      -- can give Go its own strings, parameters and escapes while every other
      -- language keeps the shared roles. `false` means none.
      -- NOTE: below config with palette.go is no longer used, since we no longer use palette.go
      local go = palette.go
      if go then
        if go.string then
          hl["@string.go"] = { fg = go.string }
          hl["@character.go"] = { fg = go.string }
        end
        if go.parameter then
          hl["@variable.parameter.go"] = { fg = go.parameter }
        end
        if go.escape then
          hl["@string.escape.go"] = { fg = go.escape }
        end
      end

      local olive_color = palette.variants.keyword.olive
      local tokyodark = palette.variants.string.tokyodark
      local vivid_bush_green = palette.variants.string.vivid

      -- Trialling tokyonight_cyan_S58: Oct 10, 2026. Status: Rejected (too saturated for daily use, despite good syntax highlighting).
      -- Note: 50% saturation might work, but the 40% variant below is comfortable enough for my eye so i set it to go member color since thats the best option after S58
      -- TODO: Revisit after the config freeze period ends.
      local tokyonight_cyan_S58 = "#73daca"
      local go_member_color = palette.variants.member.tokyonitght_cyan_S40 -- start trialling at 22 Oct 2026
      if palette.override_go then
        hl["@variable.member.key.go"] = {
          fg = go_member_color,
        }
        hl["@variable.member.go"] = {
          fg = go_member_color,
        }
        hl["@property.go"] = {
          fg = go_member_color,
        }
      end
      -- HCL/Terraform attribute names. The member link above is an ecma
      -- decision -- an object literal is a small part of a TS file -- but the HCL
      -- queries file EVERY `key = value` name as `@variable.member.key`, so a
      -- whole `.tf` file rendered its keys and its values in one colour
      -- (dE2000 0.0). `@property` is where YAML and TOML keys already sit, so
      -- config languages now read the same way whatever the syntax.
      for _, lang in ipairs({ "terraform", "hcl" }) do
        hl["@variable.member.key." .. lang] = { link = "@property" }
      end

      -- JSX / HTML attribute NAMES (`className=`, `onClick=`, `href=`), 2026-11-26,
      -- WebStorm parity (it gives attribute names their own colour). The theme
      -- links `@tag.attribute` -> `@property` -> `Identifier`, which is painted
      -- with the FUNCTION blue above, so every prop read as a call.
      --
      -- Linked to the KEY capture, not given a new hue: a JSX attribute is a
      -- prop, i.e. a key of the props object, so `<Card title="x">` and
      -- `{ title: "x" }` now read the same. Member cyan vs the string green of
      -- the value: dE00 22.6; vs the function blue: 24.9; vs the yellow tag
      -- name: 32.7. Language-scoped, so `@property` elsewhere is untouched.
      for _, lang in ipairs({ "tsx", "javascript", "html" }) do
        hl["@tag.attribute." .. lang] = { link = "@variable.member.key" }
      end

      -- OPEN FOLLOW-UP, non-Go `@property`. A different group from the two above,
      -- still at the theme default where it exactly duplicates Function:
      -- struct-literal keys and object/dict keys (JSX/HTML attributes moved off
      -- it, above). So a TS `mode: 'x'` renders its key in
      -- the function colour, and a YAML manifest is ~59% function-blue.
      --
      -- WARN: SILENT NO-OP if you reach for `palette.member` here -- the build
      -- leaves that `false`, so the line would set `fg = nil`. Give the role its
      -- own palette entry first. Do NOT hand it the member value even once it
      -- exists: the two land on the same line constantly and would collide.

      -- @module links to PreProc -> an alarm red 31 degrees from the error red,
      -- so imports read as diagnostics in every language except Go.
      --
      -- On body text since 2026-11-25. Was `c.base2` #ede7d4 at 14.5:1, the
      -- brightest ink on screen (body is 9.4:1). In Go it is the package half of
      -- a qualified type (`*slog.Logger`) plus `package main`: ~2% of ink in
      -- prometheus/caddy/etcd, so low dose, but a cream outlier in signatures.
      -- Package names in calls (`config.Load`) were already body (@variable).
      hl["@module"] = { fg = palette.body or c.base0 }

      -- Selection band. Was tokyonight's `#3b4261`, an import that ended up being
      -- the LIGHTEST surface in the editor (L* 28.6, above even oil's list band)
      -- while carrying almost no hue (C* 20) -- so it identified itself by
      -- BRIGHTNESS, read as a grey-white sheet, and washed out the code under it.
      -- Measured 2026-09-23: comments sat at 2.05:1 and keywords at 2.91:1 on it,
      -- i.e. selecting a block made it harder to read exactly while you checked
      -- what you had selected.
      --
      -- The replacement sits on the theme's OWN violet (`violet900` = #24275a,
      -- hue 297, C* 35): 7 L* darker, 74% more chroma, so it identifies by HUE
      -- instead of by being the brightest thing on screen. Every role improves --
      -- body 4.62 -> 6.53:1, keyword 2.91 -> 4.11:1, comment 2.05 -> 2.89:1 -- and
      -- it pulls further from every other band (dE to CursorLine 21.8 -> 31.5, to
      -- oil's 20.2 -> 33.0, to the explorer's active file 16.8 -> 30.3).
      --
      -- TRIED TWICE AND REJECTED BOTH TIMES, same day: a brighter rung at the same
      -- hue and chroma, `#2b2d61` (violet900 lifted L* 18.2 -> 21.0, dC* 0.04, dh
      -- 0.07 deg). dE2000 between the two is only **1.95**, just over the
      -- just-noticeable difference, so it is a real but marginal change -- viewed
      -- side by side on the real panel, violet900 won.
      --
      -- The lift was for SMALL selections: a `viw` on one word is located by the
      -- band popping, not by its shape, and violet900 lifts 1.40:1 off the
      -- background where the old #3b4261 lifted 1.97:1 (a tiny mark reads
      -- LIGHTNESS first; chroma needs area to register). `#2b2d61` gets that to
      -- 1.52:1 -- and it was not worth what it cost.
      --
      -- WHAT IT COSTS, and THE CEILING if anyone reopens this: every role loses
      -- ~8% of contrast on the band, and the function blue `#359ee9` -- the
      -- dimmest thing that lands on a selection often in TS/JS -- goes 4.77 ->
      -- 4.37:1. Blue is the binding constraint and falls away fast: 4.11:1 at
      -- #303166 (L* 22.9), 3.82:1 at #35366b (L* 25.1). DO NOT GO PAST #303166.
      -- Only LIGHTNESS moves on this ladder; hue 297 and C* 35 are what keep the
      -- band theme-native.
      --
      -- And note what AA does NOT settle here: no usable band reaches 4.5:1 on the
      -- dim roles. violet900 gets 5 of 9 roles there, `#2b2d61` 4 of 9, the old
      -- #3b4261 only 2 of 9. Compare bands against each other, not the threshold.
      --
      -- `Visual` now paints visual mode only. The outline's followed row and the
      -- snacks picker rows used to inherit it; since 2026-09-23 they are pinned to
      -- `ListCursorLine` (below), so retuning this no longer repaints any panel.
      hl.Visual = { bg = c.violet900 }
      hl.VisualNOS = { bg = c.violet900 }

      -- The theme's `yellow700` gutter is a CHROMA problem, not a lightness one:
      -- it read as content competing with code. Keep the gutter a low-chroma grey
      -- on the background's own hue. DO NOT go back toward a saturated hue: raise
      -- LIGHTNESS and keep C* < 10.
      --
      -- Neutral warm grey since 2026-11-08, replacing the blue-teal #3d555b, to
      -- match the #131312 background and the `neutral` comment. Measured on
      -- #131312:
      --
      --   #3d555b  L* 34.5  2.35:1  APCA 14.0  the old value, blue-teal
      --   #5b5a56  L* 38.2  2.69:1  APCA 17.4  SELECTED, same family as comments
      --
      -- On screen (thin strokes render darker than the hex) relative counts rose
      -- from APCA 10.3 to 13.4: easier to read at a glance for `5j`/`12k`, in the
      -- editor and the oil popup alike.
      --
      -- THE STOP RULE IS THE GAP TO `comment` (`neutral` #7d7b77, L* 51.7), the
      -- dimmest value that carries meaning. The gutter must stay under it or the
      -- numbers start reading as content. This holds 13.5 L* and dE00 12.8, above
      -- the ~10 blur band. The comment's 2026-11-08 raise is what made room for
      -- this step; do not lift the gutter again without lifting comments first.
      --
      -- 2026-12-12: back on #5b5a56 after a stretch on the comment ladder's
      -- `dimmest` (#5a7178, only 4 L* under the comment). Comments are now `dim`
      -- (#647b82, L* 50.1): the gap is 11.9 L*, still above the blur band. On
      -- #171716: L* 38.2, C* 2.5, 2.60:1. The blue-grey #4c5f65 (L* 39.0, C* 8.1,
      -- 2.68:1) was offered to match the comment hue; the warm grey won because
      -- its low chroma reads as more faded.
      --
      -- Dose is not the risk here. The gutter is about 5.7% of visible glyphs and
      -- sits in its own column, so the eye can drop it. What to watch for instead
      -- is MOTION: `relativenumber` redraws the whole column on every cursor move,
      -- so if this value ever pulls the eye it will be while navigating, not while
      -- reading. #575652 (L* 36.5) is the fallback one step down.
      --
      -- History: #2d3f43 -> #3d555b on 2026-09-23 (teal background), ladder in
      -- notes/palette-reference.md.
      --
      -- All three carry explicit values in the theme, so all three must be set.
      -- With `number` + `relativenumber` both on, LineNrAbove/Below carry almost
      -- the whole gutter and the cursor's own row is `CursorLineNr` below.
      local gutter_fg = "#5b5a56"
      hl.LineNr = { fg = gutter_fg }
      hl.LineNrAbove = { fg = gutter_fg }
      hl.LineNrBelow = { fg = gutter_fg }

      -- Current-line band, OFF. Turned on 2026-09-23 and turned back off the same
      -- day -- not on the numbers, which were fine, but because months of reading
      -- without a band had set the expectation and the band read as wrong. Taste,
      -- and it is the deciding vote here. The `cursorline` OPTION stays on, so
      -- these two lines are the whole switch: swap them to bring it back.
      --
      -- IF IT COMES BACK, USE `#032732`, NOT THE THEME'S DEFAULT. Upstream sets
      -- `CursorLine = { bg = c.base03 }` (#002c38, groups/editor.lua), and measured
      -- against the retuned syntax colours and the real background (#001014) that
      -- value puts the violet keyword at 4.39:1 and the operator grey at 4.51:1 --
      -- keywords fall under AA on the one line you are reading. #032732 is 2.1 L*
      -- darker, holds every accent at 4.64:1 or better, and is still a clearly
      -- visible band (1.236:1 over the background, the relationship tokyonight
      -- ships). The full ladder is in notes/palette-reference.md, "Cursor line".
      --
      -- Turning it back on also makes Trouble's preview band reappear in the code
      -- window -- expected, not a bug; see lua/config/autocmds.lua.
      -- hl.CursorLine = { bg = "#032732" }
      hl.CursorLine = { bg = "NONE" }

      -- The current-line number indicator. Change the value here.
      hl.CursorLineNr = {
        fg = palette.variants.punctuation.explored.copper,
      }
      -- Oil-only current-row band: a file list needs a row marker even though the
      -- editor's own CursorLine band is off. Oil remaps CursorLine -> OilCursorLine
      -- via winhighlight.
      hl.OilCursorLine = { bg = ui_color.surface.list_cursor }

      -- Other uses of the symbol under the cursor (snacks words / LSP
      -- documentHighlight). A cue, not a colour: VS Code and JetBrains both use a
      -- near-neutral band here, and the theme's own `#541131` was a saturated wine
      -- (C* 33.5, red hue) that read as an error and clashed with the red
      -- parameters. Value: `surface.reference` in lua/config/ui.lua. Every tested
      -- value: notes/palette-reference.md, "Reference highlight".
      -- Cool slate, dE00 15.4 from the indigo of `Visual` (`#24275a`), so a
      -- reference never looks like a selection. Read and write share it, by
      -- preference: a warm write band (`#352822`) was tried 2026-11-26 and
      -- worked, but one colour was preferred. Numbers in the doc above.
      for _, group in ipairs({ "LspReferenceText", "LspReferenceRead", "LspReferenceWrite" }) do
        hl[group] = { bg = ui_color.surface.reference }
      end

      -- The focused row of a LIST panel -- picker, picker preview, and the outline
      -- panel, which remaps its CursorLine here (lua/plugins/trouble.lua).
      --
      -- It used to BE `Visual`: snacks links its groups to `Visual` with
      -- `default = true` (picker/core/list.lua:86 and picker/core/preview.lua:58,
      -- via util/highlight.lua `winhl`), so every one of these inherited the
      -- selection colour. That is why moving `Visual` to violet900 on 2026-09-23
      -- repainted the picker and the explorer too. `default = true` means an
      -- explicit definition here WINS and snacks will not overwrite it, so pinning
      -- the group is the whole fix -- and it keeps `Visual` meaning visual mode.
      --
      -- The value is the OLD `Visual` (tokyonight `#3b4261`), kept on purpose: in
      -- a list the band is the only marker, so here BRIGHTNESS is the right signal
      -- -- the opposite of the editor, where it cost 40% of the contrast on every
      -- syntax role. The picker PREVIEW shares it and does show code, but only one
      -- line under the band, and it wore this same value before 2026-09-23.
      --
      -- It is also what the explorer's active-file band was tuned against: that
      -- band (#003f52, L* 24.2) was set 4.4 L* BELOW this one on 2026-09-04, and
      -- pinning restores that relationship (see lua/plugins/snacks.lua).
      --
      -- Do NOT give this the teal `base02`: tried 2026-09-09, reverted 2026-09-11,
      -- because it is the same hue family as the active-file band and the focused
      -- row then reads as one thing with the open file. Violet against that teal
      -- is the separation.
      --
      -- Muted slate since 2026-10-29 (`surface.list_cursor` in config/ui.lua),
      -- shared by every selected row. Against the warm taupe active-file band
      -- (`surface.active_file`) it separates by lightness and hue: dE00 11.5.
      -- hl.ListCursorLine = { bg = "#3b4261" } -- violet, until 2026-10-29
      hl.ListCursorLine = { bg = ui_color.surface.list_cursor }
      hl.SnacksPickerListCursorLine = "ListCursorLine"
      hl.SnacksPickerPreviewCursorLine = "ListCursorLine"
      -- Explorer tree lines. snacks links them to `LineNr` with `default = true`,
      -- so this definition wins and the tree keeps the dimmer `surface.guide`.
      hl.SnacksPickerTree = { fg = ui_color.surface.guide }
      --
      -- WARN: SILENT FAILURE -- this CANNOT be scoped to the explorer alone, and
      -- both ways of trying look like they work until you look at the window:
      --   * a per-window `winhighlight` is overwritten on EVERY render.
      --     `update_cursorline` (list.lua:538) rewrites the CursorLine entry of
      --     whatever the window already has.
      --   * a window highlight namespace (`nvim_win_set_hl_ns`) is the same slot
      --     as `winhighlight`, not an addition to it. Measured on 0.12.5: with a
      --     namespace attached, the mapped target group is never consulted, and a
      --     group MISSING from the namespace renders with NO highlight rather
      --     than falling back to the global one -- so the explorer would lose its
      --     Normal, border and title colours unless the namespace redefined all
      --     of them.
      -- An explorer-only band has to be an extmark, which is how the active-file
      -- band in `lua/plugins/snacks.lua` does it.

      -- Markdown headings only. The GENERIC @markup.heading links to `Title`,
      -- which help files, pickers and `:set all` share -- so override the
      -- markdown-specific variants instead. render-markdown leaves heading fg to
      -- treesitter, so this is what paints them.
      for level = 1, 6 do
        hl["@markup.heading." .. level .. ".markdown"] = { fg = c.green, bold = true }
      end

      -- JSX/TSX <h1>-<h6> are markup ELEMENTS, not document headings, but the ecma/jsx
      -- queries capture the text inside them as @markup.heading.<level> all the same. That
      -- falls back to `Title` and paints ordinary UI copy (`<h1>Checkout</h1>`) in the same
      -- red as a picker title, while the identical text one element up is plain `Normal`.
      -- Both parsers are named because .tsx uses `tsx` and .jsx uses `javascript`.
      -- Body text is one value by design (`palette.body`, painted onto Normal and
      -- @variable above), so these read it too rather than pinning a second value.
      -- No bold either: nothing about a JSX tag name makes its text a heading.
      local jsx_heading_fg = palette.body or c.fg
      for _, lang in ipairs({ "tsx", "javascript" }) do
        for level = 1, 6 do
          hl["@markup.heading." .. level .. "." .. lang] = { fg = jsx_heading_fg }
        end
      end

      -- Markdown pipe tables, all four pieces painted in body text. A table is
      -- structure, not a heading, and it was reading in picker-title red because
      -- three separate defaults all landed on `Title`:
      --   * `RenderMarkdownTableHead` links to the GENERIC `@markup.heading`
      --     (the plugin's own default) -- the same red trap as the JSX headings
      --     above. `TableRow` already defaults to `Normal`; named here so the two
      --     halves of one frame cannot drift apart.
      --   * header CELL TEXT is captured `@markup.heading` with no level by the
      --     markdown query, so it never reaches the green `.1`-`.6` rules above.
      --     Scoped `.markdown` so help files and picker titles keep `Title`, and
      --     no level variant is shadowed.
      --   * the theme paints `@punctuation.special.markdown` red-bold; in this
      --     query that is the table pipes and `---` delimiter cells (plus a
      --     thematic break, which render-markdown draws as its own rule anyway).
      local table_fg = palette.body or c.fg
      hl.RenderMarkdownTableHead = { fg = table_fg }
      hl.RenderMarkdownTableRow = { fg = table_fg }
      hl["@markup.heading.markdown"] = { fg = table_fg }
      hl["@punctuation.special.markdown"] = { fg = table_fg }

      -- LSP doc surface (hover, signature, diagnostic floats, blink docs).
      -- Deliberately NOT applied to NormalFloat, which would repaint the snacks
      -- picker; reached only via winhighlight in config/keymaps.lua.
      -- DO NOT dim `fg` further -- the next ramp step DOWN is sub-AA and sits
      -- 5 L* off Comment, so there is exactly one usable value below. The
      -- border is no longer chrome (see its own note below) and the title is
      -- text, so the three values deliberately differ.
      -- Full reasoning: notes/palette-reference.md, "LSP documentation surface".
      --
      -- RAISED 2026-09-22, from the theme's own `c.fg` (#839395) to
      -- `body.faded`. Hover prose read as faded grey against the code beside it,
      -- because `c.fg` is the theme's upstream body value while THIS config
      -- paints `Normal` from `palette.body` (#a0b6b8) -- so the doc surface had
      -- silently drifted 12.7 L* below the editor's own text.
      --
      --   #839395 -> #919e9f   +4.3 L*, 6.06:1 -> 7.01:1 (clears AAA)
      --   dE00 7.3 from editor body, so a doc still reads as secondary text
      --   worst neighbour INSIDE the popup is the inline-code blue #8ab4d8 at
      --   dE00 14.4; Comment clears at 15.5, String at 18.6, the title at 19.7
      --
      -- Not `palette.body` itself: prose matching code exactly removes the cue
      -- that the float is a different surface. Not `base0` either -- that is the
      -- file-list value, and 8.19:1 read brighter than a doc needs to be.
      --
      -- SUPERSEDED 2026-12-12: hover prose now uses the shared `ui.text.primary`.
      -- Dimmed prose measured APCA Lc 54, below even the ~60 label target, and a
      -- doc is read word by word. The float's border already marks it as a
      -- separate surface, so dimming the text bought nothing.
      --
      -- 2026-12-17, by preference: hover prose moves to `body.base1` #adb7b7
      -- from `ui.text.primary` #c8d0d0 (which code and `Normal` still use), so
      -- the description sits one step below the signature above it. Code blocks
      -- keep their own colours. Blink's doc (`BlinkCmpDoc`) uses the same value;
      -- it is also what blink's doc ran before 2026-12-12.
      --
      --   candidates vs code #c8d0d0 (dE00) and APCA Lc on #171716:
      --   brighter #b1bebf  5.2  Lc 62.7   lightness-only step, hard to see
      --   base1    #adb7b7  6.6  Lc 58.9   CHOSEN
      --   tinted   #a0b6b8  9.1  Lc 57.1   most visible, but tinted prose
      --   tinted_high_chroma #96b8bb 11.4  only dE00 11.0 from member #77c5b9
      hl.LspDocFloat = { fg = palette.variants.body.base1, bg = c.bg_float }
      -- The `─` divider under the signature, in both doc popups. It is buffer
      -- text in the hover float, so it gets this group from a window-local
      -- match in config/keymaps.lua (style_doc_float); blink draws its own
      -- divider with `BlinkCmpDocSeparator`, set beside `BlinkCmpDoc` below.
      -- The gutter grey: a divider is structure, so it stays well below the
      -- prose instead of drawing the eye like a line of text.
      hl.LspDocSeparator = { fg = gutter_fg }
      -- FLOAT BORDERS, 2026-09-22, by preference. Both surfaces moved off the
      -- theme's `yellow700` (#664c00) to `c.cyan700` -- the faded end of the same
      -- cyan ramp the string green `cyan500` sits on, read by theme key rather
      -- than as a copied hex. First tried at `cyan900`, raised the same day
      -- because it was too faint. Read the live value from `FloatBorder`.
      --
      -- `FloatBorder` is the FALLBACK ring for every popup that does not define
      -- one of its own (lazy.nvim, mason, diagnostic floats, gitsigns blame,
      -- `:Lazy`), so it is painted here beside `LspDocBorder`. Before this it
      -- was the only other group carrying #664c00, which is what made hover
      -- docs and everything else share the olive ring in the first place.
      --
      -- THE PICKER SET THE DIRECTION, NOT THE FINAL VALUE. `SnacksPickerBorder`
      -- (`base02`, #063540) is what "a ring that does not shout" looks like
      -- here, so the search ran down the cyan ramp towards it. The ramp, all
      -- measured against the #001014 background:
      --
      --              L*     C*    hue     vs bg     dE00 vs picker
      --   cyan500   60.4   34.7   187    6.19:1          38.8
      --   cyan700   37.7   21.8   202    2.75:1          15.7   <- live
      --   cyan900   21.8   14.5   202    1.56:1           5.4
      --   base02    19.9   15.4   227    1.47:1           0.0   (the picker)
      --
      -- Two rungs were tried in the editor and rejected BY EYE, in this order:
      -- `cyan500` at 6.19:1 read as a drawn line competing with the text rather
      -- than as chrome, and `cyan900` -- which does match the picker's weight,
      -- dE00 5.4 -- came out too faint to find on a float that, unlike the
      -- picker, has no backdrop dim behind it. `cyan700` settled it.
      --
      -- So the ring deliberately sits ABOVE the picker now (2.75:1 vs 1.47:1).
      -- That is not drift: the picker is a full panel the eye is already aimed
      -- at, a hover popup is not.
      --
      -- STOP RULE: the ramp is exhausted in both directions. `cyan950`
      -- (1.15:1) is below the point the ring resolves at all, `cyan500` is the
      -- rejected loud end, and the yellow is not coming back. Anything further
      -- needs a NEW measured value, not another guess off this ladder.
      --
      -- NOT every border follows, on purpose: `SnacksPickerBorder` is its own
      -- definition and oil links both of its rings to that, so the picker, the
      -- oil popup and the oil startup box are untouched.
      -- `BlinkCmpDocBorder`/`BlinkCmpMenuBorder` are also self-defined.
      --
      -- Border STYLE needed no change -- `rounded` on both sides already. The
      -- snacks picker's `border = true` resolves to `rounded` because
      -- `winborder` is unset, and the hover float asks for `rounded` directly
      -- in `config/options.lua` and `plugins/lsp.lua`.
      -- hl.FloatBorder = { fg = c.cyan700, bg = c.bg_float } -- previous live
      -- hl.FloatBorder = { fg = c.cyan900, bg = c.bg_float } -- teal, until 2026-10-29
      hl.FloatBorder = { fg = c.base02, bg = c.bg_float } -- the same neutral as every other border
      -- A link, so the hover ring can never drift from every other popup's.
      hl.LspDocBorder = "FloatBorder"
      hl.LspDocTitle = { fg = palette.keyword, bg = c.bg_float, bold = true }

      -- Inline `code` spans, everywhere markdown is shown: .md files, LSP hover
      -- docs and anything else render-markdown attaches to. The theme paints them
      -- gold on a dark-olive fill (#b28500 on #2c3300), which turns a doc dense
      -- with paths and names into a row of amber boxes. Global since 2026-11-19;
      -- before that it was scoped to hover floats only, through winhighlight.
      --
      -- Same low-chroma blue CodeCompanion uses for the same job (measured there:
      -- 8.7:1 on the bg, 13 L* from prose). `bg = "NONE"` drops the box, the
      -- colour alone marks the span as code.
      --
      -- WARN: SILENT FAILURE. render-markdown paints its OWN extmark over the
      -- span with `RenderMarkdownCodeInline`, which links to `ColorColumn` and
      -- brings a background back. It is linked here too; render-markdown defines
      -- its groups with `default = true`, so this definition wins.
      hl["@markup.raw.markdown_inline"] = { fg = "#8ab4d8", bg = "NONE" }
      hl.RenderMarkdownCodeInline = "@markup.raw.markdown_inline"

      -- Completion doc: the same background and border as the menu beside it, so
      -- the pair reads as one popup. Was teal `bg_popup` with a `palette.type`
      -- border until 2026-10-29.
      -- Prose on `body.base1` and the divider on the gutter grey since 2026-12-17,
      -- the same as the hover doc (`LspDocFloat`, reasons there), so both doc
      -- popups read alike. Code blocks keep their own colours; the menu items
      -- stay on `primary`.
      hl.BlinkCmpDoc = { fg = palette.variants.body.base1, bg = c.bg }
      hl.BlinkCmpDocSeparator = { fg = gutter_fg, bg = c.bg }
      hl.BlinkCmpDocBorder = { fg = c.base02, bg = c.bg }

      -- Snippet fields: no fill. Nvim links both to `Visual`, so the text typed
      -- inside an accepted `println()` showed a blue selection-like box until
      -- <Tab> or <Esc> ended the snippet. <Tab> still jumps between fields; only
      -- the paint is gone (GoLand draws nothing there either). Added 2026-12-02.
      hl.SnippetTabstop = { bg = "NONE" }
      hl.SnippetTabstopActive = { bg = "NONE" }

      -- hl.BlinkCmpMenu = { fg = c.base1, bg = c.bg_popup } -- current live values
      -- hl.BlinkCmpMenuBorder = { fg = c.base02, bg = c.bg_popup } - current live values
      -- On the editor background, so it follows `bg` instead of a fixed value.
      -- Text from `ui.text.primary` since 2026-12-12 (was base1, APCA Lc 61).
      hl.BlinkCmpMenu = { fg = ui_color.text.primary, bg = c.bg }
      hl.BlinkCmpMenuBorder = { fg = c.base02, bg = c.bg }
      hl.BlinkCmpMenuSelection = { fg = c.base2, bg = ui_color.surface.list_cursor, bold = true }
      hl.BlinkCmpLabel = { fg = ui_color.text.primary, bg = c.none }
      hl.BlinkCmpLabelMatch = { fg = c.blue300, bg = c.none }

      hl.Pmenu = { fg = ui_color.text.primary, bg = c.bg_popup }
      hl.PmenuSel = { fg = c.base2, bg = ui_color.surface.list_cursor, bold = true }
      hl.PmenuSbar = { bg = c.bg_highlight }
      hl.PmenuThumb = { bg = c.base01 }
      -- nvim-scrollview thumb: a neutral grey from the surface ladder, so it reads
      -- as editor chrome. The plugin's defaults (Visual blue, CurSearch on hover
      -- and in restricted mode) were too loud. Defined here, the plugin's
      -- `highlight default link` lines do not override them.
      -- `Restricted` is the group actually shown: plugins/scrollview.lua forces
      -- restricted mode for every buffer.
      --
      -- In Neovide the thumb is a `█` glyph instead (plugins/scrollview.lua), so it
      -- is coloured by fg over the editor background. A bg-coloured cell in the
      -- last column also tints the leftover strip Neovide fills at the window's
      -- right edge, which made the bar read about twice as wide.
      local thumb_key = vim.g.neovide and "fg" or "bg"
      hl.ScrollView = { [thumb_key] = ui_color.surface.thumb }
      hl.ScrollViewRestricted = { [thumb_key] = ui_color.surface.thumb }
      hl.ScrollViewHover = { [thumb_key] = ui_color.surface.thumb_hover }
      -- Current quickfix entry: the same "selected row" slate as every list.
      -- Was the theme's blue #1a6397 until 2026-10-29.
      hl.QuickFixLine = { bg = ui_color.surface.list_cursor, bold = true }
      -- Native cmdline completion row (only shown with `wildoptions` minus `pum`;
      -- blink handles the cmdline here). Slate for consistency.
      hl.WildMenu = { fg = c.base2, bg = ui_color.surface.list_cursor, bold = true }

      -- Incremental and current search match, 2026-11-25. Keeps the theme's own
      -- orange500 #ca4c16 background (preferred by eye over the lighter literal
      -- orange #ed8e55, tried the same night), but the theme's cream text on it
      -- was 3.73:1, under the 4.5:1 floor, on the match you step to with n/N.
      -- White is 4.61:1; dark text would only reach 3.89:1. `CurSearch` links
      -- here in the theme, so this covers both.
      hl.IncSearch = { fg = "#ffffff", bg = c.orange500, bold = true }

      hl.DiagnosticVirtualTextError = { fg = "#ff3b30", bg = c.none }
      hl.DiagnosticVirtualTextWarn = { fg = "#e0af68", bg = c.none }
      hl.DiagnosticVirtualTextInfo = { bg = c.none }
      hl.DiagnosticVirtualTextHint = { fg = "#1abc9c", bg = c.none }

      -- Inlay hints: the types and parameter names the LSP draws inline. The
      -- theme ships a violet badge (fg `violet500` on bg `violet900`), which
      -- read as a blue highlight competing with the code beside it.
      --
      -- PLAIN FADED TEXT, NO BADGE, by preference (2026-11-12). A badge only
      -- works in an IDE because the hint is also set in a smaller font inside a
      -- rounded box; a terminal has neither, so a badge here is just a grey
      -- block per hint.
      --
      -- The colour is `comment.subtle` (#637981), a rung of the old teal comment
      -- ladder. It separates a hint from BOTH neighbours: from a comment by hue
      -- (teal vs the neutral grey, dE 11.5), and from the bracket beside it by
      -- lightness (dE 9.9 from #7f9195).
      --
      -- Measured as DRAWN in a screenshot, where thin strokes render darker
      -- than the hex:
      --
      --   brackets / operators  4.70:1
      --   comments              3.63:1
      --   `comment.dimmer`      3.14:1   one rung down, tried first
      --   line numbers          2.22:1
      --
      -- `subtle` itself was not measured on screen. By value it is 3.91:1
      -- against 3.74:1 for `dimmer`, and only dE 1.5 from it, so expect about
      -- 3.3:1 drawn. The two are near enough to be one colour; `subtle` was
      -- picked by eye.
      --
      -- THE LADDER HAS A LIMIT AT BOTH ENDS. Dimmer rungs fall to the 3:1 floor
      -- for text you read (`dimmest`). Brighter rungs move toward the bracket
      -- grey (`readable` is only dE 7.3 from it) and start to read as code.
      --
      -- Tried the same day and dropped:
      --   the comment colour        readable (3.63:1), but one colour with comments
      --   `comment.hint` #6c6a66    a neutral step under comments; 2.82:1, too faint
      --   `body.faded` on a badge   GoLand's own look (5.06:1 on `surface.raised`)
      --
      -- hl.LspInlayHint = { fg = palette.comment or c.base01, bg = c.none }
      -- hl.LspInlayHint = { fg = palette.variants.comment.hint, bg = c.none }
      -- hl.LspInlayHint = { fg = palette.variants.comment.dimmer, bg = c.none }
      hl.LspInlayHint = { fg = palette.variants.comment.subtle, bg = c.none }

      hl.Folded = { bg = "NONE" }
      hl.UfoFoldedBg = { bg = "NONE" }

      -- grug-far match. Defaults to DiffText, a near-black green band here, so
      -- the match looks faded. Cyan deliberately, so it never reads like a vim
      -- `/` hit (Search is yellow, IncSearch orange).
      hl.GrugFarResultsMatch = { fg = c.base04, bg = c.cyan300, bold = false }

      -- grug-far summary. Defaults to Comment, too dim against the panel.
      hl.GrugFarResultsStats = { fg = c.base2 }

      -- Changed words inside a `ghp` hunk preview. gitsigns' default is
      -- `reverse`, which turns each word's SYNTAX colour into its background,
      -- so one deletion showed as orange/blue/grey patches. One colour per
      -- side instead. Every variant tried, with measurements:
      -- notes/git/hunk-preview-colours.md
      --
      -- The PREVIEW's add line band steps down to cyan950: the theme's DiffAdd
      -- (cyan900, L* 21.8) is far lighter than DiffDelete (L* 8.8) and left no
      -- room for a word band. DiffAdd itself is untouched.
      hl.GitSignsAddPreview = { bg = c.cyan950 }
      if GITSIGNS_WORDS == "bright" then
        -- Backup: bright blocks, dark text. As visible as gitsigns' default,
        -- but changed words lose their syntax colours and the blocks glare.
        hl.GitSignsDeleteInline = { fg = c.bg, bg = "#ff6b6b" }
        hl.GitSignsAddInline = { fg = c.bg, bg = "#9ece6a" }
      else
        -- Primary: dark bands, syntax colours kept. Green, not teal, on the
        -- add side: teal carries almost no colour this dark and read faded.
        -- Hard-coded because the theme's green ramp is olive (hue 68).
        hl.GitSignsDeleteInline = { bg = c.red900 }
        hl.GitSignsAddInline = { bg = "#0e3606" }
      end
      -- A word that REPLACES another (a rename, not a pure insertion) is painted
      -- with ChangeInline, and only on the added line. Left unset, it falls back
      -- to gitsigns' `reverse`, so a red parameter showed as a red block.
      hl.GitSignsChangeInline = hl.GitSignsAddInline

      -- Tab bar fill under transparency. The theme sets TabLineFill twice (grey
      -- in groups/editor.lua, colourless in groups/bufferline.lua) and merges
      -- its groups in an unordered pairs() loop, so the winner changes between
      -- starts (measured 2026-11-13: grey in 4 of 5). Opaque, bufferline paints
      -- every cell itself and the grey never shows. Transparent, bufferline has
      -- no Normal bg to derive from, leaves its cells empty, and they fall
      -- through to this group: the grey became a band behind the tabs.
      if TRANSPARENT then
        hl.TabLineFill = { fg = c.base0, bg = c.none }
      end

      -- TODO: brighten the snacks picker match highlight (currently a faded
      -- olive band). Setting `hl.SnacksPickerMatch` here does NOT take effect --
      -- something re-applies it to `DiffText` AFTER this on_highlights runs
      -- (snacks registers picker hl groups lazily on its own ColorScheme hook).
      -- Needs a late ColorScheme autocmd or the snacks plugin spec instead.
      -- Scope: snacks picker only.
    end,
  },
}
