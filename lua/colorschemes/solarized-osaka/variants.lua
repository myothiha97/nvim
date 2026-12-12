-- The solarized-osaka builds, one `:colorscheme` away from each other.
--
--   solarized-osaka-custom-latest  the selection we run  <- default
--   solarized-osaka-custom-v1      the copper build custom-latest replaced
--   solarized-osaka-custom-v2      custom-v1 on the warm keyword (yellow)
--   solarized-osaka-custom-v3      custom-v1 on the softer terracotta punctuation
--   solarized-osaka-custom-v4      2026-09-24 WIP: green strings, vivid yellow, violet imports
--   solarized-osaka-original       upstream craftzdog, nothing of ours applied
--
-- The 2026-09-24 A/B builds (custom-swap, -2 .. -6) have NO `colors/` entry, so
-- they stay out of the colorscheme picker. Load one by hand:
--   :lua require("colorschemes.solarized-osaka.variants").load("custom-swap-2")
--
-- `custom-latest` IS A MOVING NAME -- always "whatever we run today" -- and the
-- numbered ones are frozen snapshots. WHEN custom-latest IS SUPERSEDED: number
-- its current values first, THEN move the new ones into the palette. Never edit
-- a numbered build.
--
-- Costs nothing at startup: nothing here is read until `:colorscheme` names a
-- build, because the only entry points are the one-line files in `colors/`.
--
-- How a build works, why `original` is a precise reference, how to add one, and
-- the `vim.g.colors_name` trap: notes/palette-reference.md, section "Builds".

local palette = require("colorschemes.solarized-osaka.palette")
local ui = require("config.ui")

---@class SolarizedOsakaBuild
---@field palette table<string, string>|nil role overrides, keys from the palette's return block
---@field config table|nil plugin option overrides

---Values come from `palette.variants`, so a hex is never copied.
---@type table<string, SolarizedOsakaBuild>
local builds = {
  -- `on_highlights` carries everything this repo decided about syntax colour, so
  -- switching it off is the whole difference. Deliberately NOT a full
  -- `config.setup({})`, which would also discard non-syntax plugin-spec options
  -- and make any difference you see ambiguous.
  original = { config = { on_highlights = function() end } },

  -- The daily selection. Only the roles that differ from the base palette.

  --  todo: remaining work with the custom color scheme
  --  2026-10-01: The main editor background was set to
  -- `ui.reference.black_matte_color.second_darkest` (#131312).
  --  2026-11-09: moved to `ui.reference.black_matte_color.medium_dark` (#171716),
  -- one notch lighter for eye comfort. Every text contrast drops ~3.5%; no group
  -- crosses a threshold except CursorLineNr (4.61 -> 4.45:1).
  --
  -- The current palette in `lua/colorschemes/solarized-osaka/palette.lua`
  -- is acceptable for now, but after the freeze date we need to thoroughly
  -- review and synchronize the active palette with the new editor background.
  --
  -- At some point, consider renaming the theme to a unique name, as the
  -- current implementation has evolved substantially beyond the original
  -- Solarized Osaka color scheme.
  --
  -- Planned custom theme variants:
  --   1. Dark / Teal Background
  --      - Teal as the primary editor background.
  --      - Palette and syntax colors tuned around the teal background.
  --
  --   2. Dark / Black Matte Background
  --      - `black_matte_color.medium_dark` as the primary editor background.
  --      - Palette and syntax colors re-adjusted to work optimally with the
  --        darker background.
  --
  --   3. Light
  --      - Implement after the major issues with both dark variants have
  --        been resolved.
  --
  -- The goal of the dark variants is not simply visual consistency, but
  -- improved readability and symbol differentiation across languages and
  -- file types, comfortable long-session usage, and strong/appropriate
  -- contrast ratios.
  --
  -- For future review and enhancement work, refer to:
  -- `todos/theme/colorscheme-review-2026-10-02-and-future-enhancement.md`
  -- and the other theme-related documents under `todos/theme/`.

  ["custom-latest"] = {
    palette = {
      -- type = palette.variants.type.nvim_type, -- the type color feel a bit higher in contrast
      -- type = palette.variants.type.sky_dim, -- more calmer type color, previous live before trialling sky_dimmest
      -- type = palette.variants.type.sky_dimmer,
      -- type = palette.variants.type.sky_dimmest, -- start trialling at 2nd Oct 2026 and the trial end at 21 Oct 2026 due to color value being fade to my eye
      type = palette.variants.type.high_contrast_warn_gold, -- Warm Gold (High Contrast) -- start trialling at 21 Oct 2026,
      -- Punctuation, three roles, SETTLED 2026-11-25 (measured on bg #171716):
      --   delimiter  operators `:= != == < >`   warm_taupe        #b98f79  6.21:1
      --   separator  `. , ; : ?.`               separator_neutral #8f9a9b  6.21:1
      --   bracket    `( ) [ ] { }`              pale_yellow_dim   #a9a88b  7.40:1
      -- Operators carry meaning, so they keep a hue; separators carry none, so they
      -- go neutral (a warm dot read as an orange speck in `config.Load`); brackets
      -- sit just under body text. Of every `delimiter.*` candidate, warm_taupe has
      -- the best worst-pair for operators (12.8, vs `nil`/numbers).
      --
      -- History: `mid_high` grey for all of them 2026-09-09; `kanagawa_mid`
      -- #96abd3 from 2026-11-20; warm_taupe operators + bright `pale_yellow`
      -- #cfcea7 brackets 2026-11-24 (brackets out-shone body at 11.1:1, dimmed
      -- the next day). Every candidate and its numbers: notes/palette-reference.md,
      -- "delimiter". To go back to one grey for all three, set `delimiter` and
      -- `bracket` to `delimiter.mid_high` and `separator` to `false`.
      delimiter = palette.variants.delimiter.warm_taupe,
      separator = palette.variants.delimiter.separator_neutral,
      bracket = palette.variants.bracket.pale_yellow_dim,

      -- Body text: `brighter` since 2026-09-24, replacing `tinted`. The 09-09
      -- "too bright" verdict below was made while strings sat 12 L* under body;
      -- the green strings rose to body level, and `tinted` then read dimmer than
      -- strings and types. Numbers: notes/string-and-member-colours.md, "Body".
      --
      -- Body text: `tinted` since 2026-09-21, replacing `midpoint`, which read a
      -- little faded after some use. The 2026-09-09 notes below are why midpoint
      -- was chosen over base0/brighter; they still describe the ladder.
      --
      -- Body text, 2026-09-09. `brighter` (#b1bebf) read as too bright and
      -- base0 (#9eabac) sat only dE00 8.7 from the delimiter grey above, inside
      -- the band where two values read as one colour. This midpoint clears it at
      -- 11.2. The JSX/TSX/HTML/Vue tag wrappers TRACK THIS VALUE in init.lua --
      -- they used to be pinned to base0 separately, which this change would have
      -- left a bare JND away from body. Ladder and rejects in palette.lua.
      -- body = palette.variants.body.tinted, -- current live
      -- body = palette.variants.body.brighter, -- 2026-10-07 to 2026-12-12 (APCA Lc 65)
      -- 2026-12-12: from the shared text role, so every reading surface follows it.
      body = ui.text.primary,

      -- NOTE: future enhancement
      -- Consider using a distinct blue for functions and other symbols in the future,
      -- as reusing the same blue across too many code elements can result in too much
      -- blue on screen, making syntax highlighting feel visually repetitive.
      -- func = palette.variants.func.vivid, -- current live before onedark_pro_func_blue
      -- func = palette.variants.func.azure, -- Second-best option after func.vivid and func.onedark_pro_func_blue.
      func = palette.variants.func.onedark_pro_func_blue, -- start trialling at 21 Oct 2026, the color code is reference from vscode_onedark_pro and webstorm one dark pro theme
      -- Declarations and calls share `func` (#61afef). CLOSED 2026-11-27: every
      -- split trial (bold, #5cc3fe/#8db0e0, #7aadde, #73aee3) was dropped for one
      -- blue. Do not reopen without reading notes/palette-reference.md,
      -- "Declaration vs call split".
      func_declaration = false,
      func_call = false,

      -- One value for every language, Go included. Tokyo Night's hue at our
      -- L*68, chosen by eye 2026-09-08 for the widest separation from the accent
      -- yellow (dE 29.5). Knowingly over budget on chroma (C*54.8 against the
      -- C*40 this role's dose note asks for) and weak on CVD (5.4 deutan);
      -- `boolean.tokyonight_muted` is the safer swap if either starts to bite.
      boolean = palette.variants.boolean.tokyonight_dim,

      -- Note: Go explicitly overrides struct fields/members to Cyan (#73daca).
      -- The 'field' assignment below primarily acts as a parameter value fallback.

      -- field = palette.variants.boolean.tokyonight_dim,                             -- Legacy default
      -- field = palette.variants.keyword.vscode_onedark_pro_darker_yellow_2,         -- Disabled: Warm yellow causes visual collision with Gold type declarations
      -- field = palette.variants.punctuation.explored.dusty_rose,                    -- Disabled: Low saturation blurs with SQL/string highlights
      field = palette.variants.keyword.coral_red, -- Active Default: High contrast against Gold types. Optimized for backend, scripting, and systems logic.
      -- Back to the theme cyan (`false`) the evening of 2026-09-24: the green
      -- string work is parked as WIP in custom-v4. The history below stays.
      --
      -- Green strings, 2026-09-24, so object keys and member access (both on the
      -- theme cyan) read apart from string values. Every language. `false` is
      -- the one-word revert. `vivid` replaced `tokyodark` the same day.
      -- Measurements in palette.lua, `string`.
      -- string = false,
      -- string = "#9ECE6A", -- the tokyodark green, 2026-10-06
      -- S means saturation,
      string = palette.variants.string.tokyonight_string_S51, -- S 51%, the tokyonight green generated by claude opus in 2026-10-06
      -- string = "#9BC072", -- S 38%,
      -- string = "#95b276", -- S 28%
      -- string = "#8DA375", -- S 20%
      -- go = true,

      -- UNUSED since 2026-09-08, and `false` rather than nil on purpose (`M.load`
      -- iterates with `pairs`, so an absent key is a silent no-op). Go fields are
      -- painted straight from `palette.punctuation` in init.lua, and every other
      -- language keeps the theme's own cyan500. To give fields a colour of their
      -- own again: set this to `punctuation.explored.salmon` (or `.coral`, which
      -- separates marginally better) and point init.lua's Go block back at
      -- `palette.member`.
      -- member = false, -- was a duplicate key: Lua keeps only the LAST `member`
      -- below, so this line never took effect once the cyan was set.
      -- member = "#73daca", -- tokyo night cyan, S 58%
      -- member = "#77c5b9", -- tokyo night cyan, S 40%
      member = palette.variants.member.tokyonitght_cyan_S40,
      -- member = "#7AB8AE", -- tokyo night cyan, S 30%
      -- member = "#73ABA2" -- tokyo night cyan, S 25%
      -- member = palette.variants.member.light_seagreen,
      -- member = palette.variants.member.ghostty_cyan,

      -- `vivid` (#c7b903) since 2026-09-24, chosen by eye after side-by-side
      -- screenshots against the new green strings and `brighter` body. dE 3.7
      -- from `brighter` on screen; every neighbour stays >= 17.0. Accepted cost:
      -- it reads +3.3 brighter than body text (perceived), the 2026-09-08
      -- rejection reason. Revert: both lines to `keyword.brighter`.
      --
      -- Back on `brighter` the evening of 2026-09-24; `vivid` is parked in
      -- custom-v4 with the rest of that day's work.
      --
      -- Punctuation and parameter share the yellow, final call 2026-09-08. A
      -- terracotta red stayed close and suits my taste better, but the census
      -- gave yellow the wider separation and it has held up in daily use. No red
      -- variant beat it. Candidates live in palette.lua, not parked here.
      -- parameter = palette.variants.keyword.brighter,                               -- Legacy default
      -- parameter = palette.variants.keyword.vscode_onedark_pro_darker_yellow_2,     -- Disabled: Warm yellow causes visual collision with Gold type declarations
      -- parameter = "#4fd6be",                                                       -- Mint Teal alternative
      -- parameter = palette.variants.punctuation.explored.dusty_rose,                -- Disabled: Low saturation blurs with string/SQL highlights
      -- parameter = palette.variants.body.brighter,                                  -- React/TSX Fallback: Reduces visual fatigue from massive prop destructuring
      parameter = palette.variants.keyword.coral_red, -- Active Default: High contrast against Gold types. Optimized for backend, scripting, and systems logic.
      punctuation = palette.variants.keyword.brighter,

      -- `import`/`export`/`from`/`package`/`use` on the keyword violet, live since
      -- the evening of 2026-09-24 (the one piece of that day's parked work kept).
      -- With cyan strings it ties the yellow beside import paths (37.3 vs 35.7),
      -- but joins keyword runs (`export function`, `import type`: 9 two-colour
      -- splits -> 0) and calms the import block (C*52 vs C*93 in Ghostty).
      import = palette.variants.keyword.warm_violet,
      -- escape = palette.variants.boolean.tokyonight_dim,

      -- Neutral warm grey since 2026-11-08, replacing `dimmer` (#5f767d).
      -- Measured on the #131312 background: 4.40:1, APCA Lc 31.8 (was 3.87:1,
      -- Lc 27.7, under APCA's Lc 30 floor for secondary text). Drops the blue-teal
      -- tint left over from the teal background. Brighter than `dimmer`, yet
      -- FURTHER from the blue-grey delimiter (dE00 11.4 vs 10.7) because the hue
      -- moved off the delimiter's axis; every chromatic role stays >= 26.4, and
      -- body text 21.5 away, so comments still read as secondary.
      --
      -- History: `dimmer` was chosen 2026-09-09 on the teal background, where
      -- `readable` (4.56:1) read as too bright. Ladder and stops in palette.lua.
      -- 2026-12-10: off `neutral` after some use, onto the blue-grey ladder for
      -- clearer separation from the #171716 background. Live rung is `dim`
      -- (#647b82, 4.01:1 on #171716), not `dimmer` (3.74:1): it keeps ~4 L*
      -- above LineNr #5a7178, where `dimmer` would sit only ~2 L* above it.
      -- comment = palette.variants.comment.neutral,
      -- comment = palette.variants.comment.dimmer,

      comment = palette.variants.comment.dim,
    },
  },

  -- Ran 2026-08-11 to 2026-09-05. The fallback that needs no argument: a full
  -- month of proven daily use.
  --
  -- WARN: SILENT FAILURE. The `false`s are meaningful, not padding -- they mean
  -- "follow the theme's own base0" for body and delimiters, and "follow
  -- `punctuation`" for brackets. They must be `false`, NEVER `nil`: `nil` is an
  -- absent key, so `M.load`'s `pairs` never sees it and the override silently
  -- does not happen. Same for every build below.
  ["custom-v1"] = {
    palette = {
      punctuation = palette.variants.punctuation.copper_mid,
      parameter = palette.variants.punctuation.copper_mid,
      bracket = false,
      body = false,
      delimiter = false,
    },
  },

  -- The warm keyword, kept switchable after violet won on 2026-08-10. Reach for
  -- it if violet ever reads as too recessive. Built on custom-v1 deliberately:
  -- custom-latest already spends this yellow on the warm side.
  ["custom-v2"] = {
    palette = {
      keyword = palette.variants.keyword.balanced,
      punctuation = palette.variants.punctuation.copper_mid,
      parameter = palette.variants.punctuation.copper_mid,
      bracket = false,
      body = false,
      delimiter = false,
    },
  },

  -- The punctuation colour from before 2026-08-11, on the custom-v1 base. The one
  -- value that satisfies the keyword/punctuation chroma pairing perfectly.
  --
  -- WARN: SILENT FAILURE. `parameter` is named alongside `punctuation` and MUST
  -- be: it defaults to the punctuation VALUE, not the punctuation ROLE, so a
  -- build moving `punctuation` alone silently leaves parameters behind.
  ["custom-v3"] = {
    palette = {
      punctuation = palette.variants.punctuation.terracotta,
      parameter = palette.variants.punctuation.terracotta,
      bracket = false,
      body = false,
      delimiter = false,
    },
  },

  -- 2026-09-24, PARKED WORK IN PROGRESS: custom-latest exactly as it stood at the
  -- end of that day's session, before custom-latest went back to cyan strings
  -- and the `brighter` yellow. Green strings, vivid yellow, orange escapes and
  -- interpolation, violet imports, `brighter` body. The reasoning and every
  -- measurement: notes/string-and-member-colours.md. The custom-swap builds are
  -- built FROM this one, so they keep that day's values too.
  ["custom-v4"] = {
    palette = {
      type = palette.variants.type.nvim_type,
      delimiter = palette.variants.delimiter.mid_high,
      bracket = palette.variants.delimiter.mid_high,
      body = palette.variants.body.brighter,
      func = palette.variants.func.vivid,
      boolean = palette.variants.boolean.tokyonight_dim,
      string = palette.variants.string.vivid,
      member = false,
      parameter = palette.variants.boolean.tokyonight_dim,
      punctuation = palette.variants.boolean.tokyonight_dim,
      comment = palette.variants.comment.dimmer,
      escape = palette.variants.boolean.tokyonight_dim,
      import = palette.variants.keyword.warm_violet,
    },
  },
}

-- A/B build, 2026-09-24: the two warm accents swapped. The yellow's roles
-- (punctuation, parameters, Go fields, JSX tags, builtins) take the orange, and
-- the literals (booleans, numbers, constants) take the yellow. Escapes and
-- interpolation stay on the orange through their own `escape` role. Built FROM
-- custom-v4 (was custom-latest until the evening of 2026-09-24, when that went
-- back to cyan strings; custom-v4 froze the values this build was made on).
--
-- WARN: SILENT FAILURE. `parameter` must be named alongside `punctuation`, for
-- the reason given on custom-v3 above.
builds["custom-swap"] = {
  palette = vim.tbl_extend("force", {}, builds["custom-v4"].palette, {
    punctuation = palette.variants.boolean.tokyonight_dim,
    parameter = palette.variants.boolean.tokyonight_dim,
    boolean = palette.variants.keyword.vivid,
    escape = palette.variants.boolean.tokyonight_dim,
  }),
}

-- A/B build, 2026-09-24: custom-swap with the literals (booleans, numbers,
-- constants) on `member.rose_soft` (#e197a3) instead of the yellow. Measured as
-- the best non-yellow literal colour next to the orange: every neighbour >= 22.7,
-- zero weak contacts in real files. Pink was turned down twice before on
-- high-dose roles; this tests it on a low-dose one. Built FROM custom-swap.
builds["custom-swap-2"] = {
  palette = vim.tbl_extend("force", {}, builds["custom-swap"].palette, {
    -- boolean = palette.variants.member.rose_soft,
    -- boolean = palette.variants.member.iris,
    -- boolean = palette.variants.keyword.gold,
    -- boolean = palette.variants.keyword.vivid,
    boolean = palette.variants.boolean.tokyonight_dim,
    field = palette.variants.boolean.tokyonight_dim,
    -- Go fields on the old yellow so `Width: 3` stays two colours (fields 29.5
    -- from the orange literals). Go score 65.1 -> 81.5 against all-orange.
    -- field = palette.variants.keyword.brighter,
  }),
}

-- A/B build, 2026-09-24: custom-swap-2 with Go fields on the member cyan, the
-- colour fields/keys use in every other language. The yellow fields read badly
-- beside the orange literals (two warm hues side by side). Cyan fields sit 46.5
-- from the orange, so `Width: 3` stays two things; the cost is field vs type at
-- 16.4 in struct definitions, the same pair TS type literals already show.
builds["custom-swap-3"] = {
  palette = vim.tbl_extend("force", {}, builds["custom-swap-2"].palette, {
    field = palette.variants.member.theme_cyan,
  }),
}

builds["custom-swap-4"] = {
  palette = vim.tbl_extend("force", {}, builds["custom-swap-2"].palette, {
    field = palette.variants.keyword.brighter,
    parameter = palette.variants.keyword.brighter,
    string = palette.variants.member.theme_cyan,
  }),
}

builds["custom-swap-5"] = {
  palette = vim.tbl_extend("force", {}, builds["custom-swap-2"].palette, {
    field = palette.variants.boolean.tokyonight_dim,
    -- field = palette.variants.member.theme_cyan,
    parameter = palette.variants.boolean.tokyonight_dim,
    string = palette.variants.member.theme_cyan,
    -- keyword = palette.variants.keyword.brighter,
    -- string = palette.variants.string.vivid,
    -- member = palette.variants.boolean.tokyonight_dim,
    -- member = palette.variants.member.theme_cyan,
    -- func = palette.variants.keyword.brighter,
  }),
}
-- A/B build, 2026-09-24: custom-swap-2 (all orange) for every language, with Go
-- given its own values: cyan strings, and the old `brighter` yellow on
-- parameters, fields and escapes. Chosen by eye on real Go files.
builds["custom-swap-6"] = {
  palette = vim.tbl_extend("force", {}, builds["custom-swap-2"].palette, {
    field = palette.variants.keyword.brighter,
    go = {
      string = palette.variants.member.theme_cyan,
      parameter = palette.variants.keyword.brighter,
      escape = palette.variants.keyword.brighter,
    },
  }),
}

local M = {}

---Load one of the builds as a colorscheme.
---@param name string build key: "custom-latest", "custom-v1" .. "custom-v4", "custom-swap", "custom-swap-2", "custom-swap-3", "custom-swap-6", "original"
function M.load(name)
  local build = builds[name]
  if not build then
    vim.notify(("solarized-osaka: unknown build %q"):format(tostring(name)), vim.log.levels.ERROR)
    return
  end

  -- Restoring afterwards is load-bearing: these tables are shared, so leaving one
  -- mutated makes a later `:colorscheme` silently keep this build's colours.
  local saved_roles = {}
  for role, value in pairs(build.palette or {}) do
    saved_roles[role] = palette[role]
    palette[role] = value
  end

  -- Reassigned rather than mutated, because the plugin's own `extend()`
  -- reassigns it too and every consumer reads it at call time.
  local plugin_config = build.config and require("solarized-osaka.config") or nil
  local saved_options = plugin_config and plugin_config.options or nil
  if plugin_config then
    plugin_config.options = vim.tbl_deep_extend("force", {}, saved_options, build.config)
  end

  -- The same path the plugin's own colors/solarized-osaka.lua uses, so every
  -- override in init.lua applies exactly as it does by default.
  local ok, err = pcall(function()
    require("solarized-osaka")._load()
  end)

  for role, value in pairs(saved_roles) do
    palette[role] = value
  end
  if plugin_config then
    plugin_config.options = saved_options
  end

  if not ok then
    vim.notify(("solarized-osaka: build %q failed to load: %s"):format(name, err), vim.log.levels.ERROR)
  end

  -- `vim.g.colors_name` is deliberately LEFT as "solarized-osaka". DO NOT "fix"
  -- it to the build name: it is the key plugins look themselves up by, and
  -- lualine resolving `lualine/themes/<colors_name>` silently falls back to a
  -- duller auto theme if renamed. Build names are ENTRY POINTS, not identities.
end

return M
