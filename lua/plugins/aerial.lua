-- React-aware symbol list for JS/TS/JSX/TSX. The extra nodes (hook calls,
-- destructured hook results, object methods, `obj.fn = () => {}`) come from
-- after/queries/{javascript,typescript,tsx}/aerial.scm. This function decides
-- what each symbol is shown as, by reading its treesitter node:
--   Hook       use*() calls and custom hook definitions
--   Component  PascalCase functions, incl. memo()/forwardRef() (JSX languages only)
--   Function   other function values, plus useCallback()/useMemo() results
--   Object     an object literal holding functions, so its methods nest under it
-- Every other variable (plain data) is hidden in .jsx/.tsx only; .js/.ts keep
-- it as a Variable row, like other languages (for .js the extra literal values
-- in after/queries/javascript/aerial.scm make these rows exist at all).
--
-- Do not go back to matching source text: `text:find("memo")` listed
-- `const memoryLimit = 5` as a function, and it cost a buffer read per symbol.

local ECMA_LANGS = { javascript = true, typescript = true, tsx = true }
-- Plain .ts has no JSX, so a PascalCase function there is a factory or a
-- decorator (NestJS `Roles()`), not a component. `javascript` also parses .jsx.
local COMPONENT_LANGS = { javascript = true, tsx = true }

-- Filetypes that hide plain-data variables (keyed by filetype, not treesitter
-- lang: `javascript` parses .js and .jsx alike)
local REACT_FILETYPES = { javascriptreact = true, typescriptreact = true }

local FUNCTION_NODES = { arrow_function = true, function_expression = true, generator_function = true }
-- Calls whose result is still a function or component, so they keep the
-- function/component row instead of the hook row
local FUNCTION_WRAPPERS = { useCallback = true, useMemo = true, memo = true, forwardRef = true }

-- false = the <leader>cs panel opens with every symbol expanded (2026-12-02).
-- true = the old view: everything collapsed to the top-level rows. It drives both
-- collapse points, the <leader>cs key and on_first_symbols, so flip only this.
local COLLAPSE_ON_OPEN = false

local get_node_text = vim.treesitter.get_node_text

local function is_hook_name(name)
  return name:match("^use%u") ~= nil
end

-- `useState` for useState(...), `memo` for React.memo(...)
local function callee_name(call, bufnr)
  local fn = call:field("function")[1]
  if fn and fn:type() == "member_expression" then
    fn = fn:field("property")[1]
  end
  if fn and (fn:type() == "identifier" or fn:type() == "property_identifier") then
    return get_node_text(fn, bufnr)
  end
end

local function has_function_member(object)
  for child in object:iter_children() do
    local type = child:type()
    if type == "method_definition" then
      return true
    end
    if type == "pair" then
      local value = child:field("value")[1]
      if value and FUNCTION_NODES[value:type()] then
        return true
      end
    end
  end
  return false
end

local function set_function_kind(item, lang)
  if is_hook_name(item.name) then
    item.kind = "Hook"
  elseif COMPONENT_LANGS[lang] and item.name:match("^%u") then
    item.kind = "Component"
  else
    item.kind = "Function"
  end
end

local react_post_parse = function(bufnr, item, ctx)
  -- Only the treesitter backend hands over the matched nodes
  if ctx.backend_name ~= "treesitter" or not ECMA_LANGS[ctx.lang] then
    return true
  end
  if item.kind ~= "Variable" and item.kind ~= "Function" then
    return true
  end

  local symbol = ctx.match.symbol and ctx.match.symbol.node
  -- A statement call: useEffect(...) from aerial.scm, or a describe()/it() test
  -- block from aerial's own query, which must stay a Function
  if symbol and symbol:type() == "call_expression" then
    if is_hook_name(item.name) then
      item.kind = "Hook"
    end
    return true
  end

  local value = ctx.match.var_type and ctx.match.var_type.node
  if not value then
    -- Function declarations, and JS function variables the base query already typed
    set_function_kind(item, ctx.lang)
    return true
  end

  local type = value:type()
  if type == "as_expression" or type == "satisfies_expression" then
    value = value:named_child(0)
    type = value and value:type()
  end

  if FUNCTION_NODES[type] then
    set_function_kind(item, ctx.lang)
    return true
  end
  if type == "call_expression" then
    local callee = callee_name(value, bufnr)
    if callee and FUNCTION_WRAPPERS[callee] then
      set_function_kind(item, ctx.lang)
      return true
    end
    if callee and is_hook_name(callee) then
      -- "useState [count, setCount]": the hook says what it is, the binding says which
      item.kind = "Hook"
      item.name = callee .. " " .. (item.name:gsub("%s+", " "))
      item.dim_from = #callee + 1 -- byte offset of " [count, setCount]", dimmed by draw_details
      return true
    end
    return not REACT_FILETYPES[vim.bo[bufnr].filetype]
  end
  if type == "object" and has_function_member(value) then
    item.kind = "Object"
    return true
  end

  -- Plain data (selectedVariant, items.find(...), config objects)
  return not REACT_FILETYPES[vim.bo[bufnr].filetype]
end

-- Signature/type shown dimmed after the name, like the JetBrains Structure view:
-- `divide (a, b float64) (float64, error)`, `Width float64`, `onClick (e): void`.
-- Stored on the item as `detail` and drawn by draw_details() below.
--   lsp        the server's own `detail` (gopls: signatures and field types;
--              its leading `func` is dropped as the icon already says it)
--   treesitter parameters + return type of the function node (`parameters`,
--              `return_type`/`result`). Arrow-function variables use the value.
-- Go and JS/TS only for now (Myo, 2026-11-10); other languages get their own
-- tuning when needed. One node-text read per function symbol, only while aerial runs.
local DETAIL_FILETYPES = {
  go = true,
  javascript = true,
  javascriptreact = true,
  typescript = true,
  typescriptreact = true,
}

local function set_detail(bufnr, item, ctx)
  if not DETAIL_FILETYPES[vim.bo[bufnr].filetype] then
    return
  end
  local detail
  if ctx.backend_name == "lsp" then
    detail = ctx.symbol and ctx.symbol.detail
    detail = detail and detail:gsub("^func%s*", "")
  elseif ctx.backend_name == "treesitter" and ctx.match then
    local fn = ctx.match.var_type and ctx.match.var_type.node
    if not (fn and FUNCTION_NODES[fn:type()]) then
      fn = ctx.match.symbol and ctx.match.symbol.node
    end
    local params = fn and (fn:field("parameters")[1] or fn:field("parameter")[1])
    if params then
      detail = get_node_text(params, bufnr)
      local ret = fn:field("return_type")[1] or fn:field("result")[1]
      if ret then
        -- TS `: void` carries its own colon; Go's result follows a space
        local sep = ret:type() == "type_annotation" and "" or " "
        detail = detail .. sep .. get_node_text(ret, bufnr)
      end
    end
  end
  if detail and detail ~= "" then
    item.detail = (detail:gsub("%s+", " "))
  end
end

-- Symbol kind colours for the panel, copied from the GoLand/WebStorm Structure
-- view: JetBrains' exact dark-theme icon colours (IntelliJ New UI icons,
-- platform/icons/src/expui/nodes/*_dark.svg), as Myo asked (2026-11-11), so
-- these are fixed hex values, not theme links. They are muted and sit at the
-- weight of the theme's syntax colours. The icon shapes stay LazyVim's, except
-- methods (see opts.icons).
-- (The snacks symbol pickers, <leader>ss, keep their own.)
local JB_RED = "#DB5C5C" -- method (JetBrains: method, lambda)
local JB_ORANGE = "#C77D55" -- variable, constant, parameter
local JB_BLUE = "#548AF7" -- class, record, type
local JB_PURPLE = "#B589EC" -- function (purple ƒ as in GoLand, Myo), property
local JB_VIOLET = "#A571E6" -- enum
local KIND_COLORS = {
  Function = JB_PURPLE,
  Method = JB_RED,
  Constructor = JB_RED,
  Variable = JB_ORANGE,
  Constant = JB_ORANGE,
  EnumMember = JB_ORANGE,
  Class = JB_BLUE,
  TypeParameter = JB_BLUE,
  Component = JB_BLUE,
  Interface = JB_BLUE, -- Myo: blue, not JetBrains green
  Property = JB_PURPLE,
  Enum = JB_VIOLET,
}
-- Theme links (Myo's picks, 2026-11-11): structs keep aerial's default yellow
-- (`Type`); struct fields and interface members (Field) are cyan like their
-- icons in the <leader>ss picker (`@variable.member`); the rest have no
-- JetBrains colour.
local KIND_LINKS = {
  Struct = "Type",
  TsType = "Type", -- JS/TS interfaces and type aliases (mark_ts_type), like structs
  Field = "@variable.member",
  Hook = "Special",
  Object = "Special",
  Module = "Special",
  Namespace = "Special",
  Package = "Special",
}

local function set_kind_hl()
  for kind, fg in pairs(KIND_COLORS) do
    vim.api.nvim_set_hl(0, "Aerial" .. kind .. "Icon", { fg = fg })
  end
  for kind, group in pairs(KIND_LINKS) do
    vim.api.nvim_set_hl(0, "Aerial" .. kind .. "Icon", { link = group })
  end
end

-- Go, gopls only: methods arrive at the top level as `(*Rectangle).Scale`.
-- A method declared right after its type (or after that type's other methods)
-- moves under the type as `Scale`, like the JetBrains Structure view. Every Go
-- symbol is also flagged exported or not (capitalised name) for the lock marker
-- drawn by draw_details. Uses aerial's public post_add_all_symbols.
--
-- WARN: only methods that directly follow their type are nested. aerial maps the
-- cursor to a panel row by walking the rows in order (window.get_symbol_position),
-- so rows must stay in file order. A method declared elsewhere in the file keeps
-- its flat `(Type).Method` row; nesting it would make the panel highlight the
-- wrong symbol while the cursor moves, and break aerial's next/prev symbol jumps.
local function is_exported(name)
  -- A flat `(Type).Method` row is exported by its method name
  return (name:match("%)%.(.+)$") or name):match("^%u") ~= nil
end

local function mark_exported(items)
  for _, item in ipairs(items) do
    -- No lock on rows that are not identifiers (a constraint's `~int | ~string`)
    if item.name:match("^[%a_(]") then
      item.exported = is_exported(item.name)
    end
    if item.children then
      mark_exported(item.children)
    end
  end
end

local function post_add_all_symbols(bufnr, items, ctx)
  if ctx.backend_name ~= "lsp" or vim.bo[bufnr].filetype ~= "go" then
    return items
  end
  local kept = {}
  for _, item in ipairs(items) do
    -- `(*List[T]).Push` -> receiver `List`, method `Push`
    local recv, method = item.name:match("^%(%*?([%w_]+)[^)]*%)%.(.+)$")
    local owner = kept[#kept]
    if recv and owner and owner.name == recv and owner.lnum < item.lnum then
      item.name = method
      item.parent = owner
      item.level = owner.level + 1
      owner.children = owner.children or {}
      table.insert(owner.children, item)
    else
      kept[#kept + 1] = item
    end
  end
  mark_exported(kept)
  return kept
end

-- JS/TS `interface X {}` and `type X = ...` (which aerial's query also reports
-- as an Interface) take the struct colour, Myo (2026-11-11): a custom TsType
-- kind with the interface icon, so Go interfaces stay blue. Runs after aerial's
-- kind filter, so the filter still sees "Interface".
local function mark_ts_type(item, ctx)
  if item.kind == "Interface" and ctx.backend_name == "treesitter" and ECMA_LANGS[ctx.lang] then
    item.kind = "TsType"
  end
end

local post_parse_symbol = function(bufnr, item, ctx)
  mark_ts_type(item, ctx)
  local keep = react_post_parse(bufnr, item, ctx)
  if keep ~= false then
    set_detail(bufnr, item, ctx)
  end
  return keep
end

-- `l` in the panel: expand a collapsed row, otherwise jump like <CR>. A leaf or
-- an already open row has nothing to expand, and aerial's own `tree_open` would
-- then do nothing at all.
local function open_or_jump()
  local bufdata = require("aerial.data").get(0)
  local item = bufdata and bufdata:item(vim.api.nvim_win_get_cursor(0)[1])
  if item and bufdata:is_collapsable(item) and bufdata:is_collapsed(item) then
    require("aerial").tree_open()
  else
    require("aerial").select()
  end
end

-- zm in the panel: close one level above the CURSOR's symbol, not above the deepest
-- symbol in the file. aerial's own zm (like Vim's) starts from the tree's max depth,
-- and in a .tsx file that is nested JSX far off screen: ClassAddBookingDrawer.tsx is
-- 8 levels deep, so the rows you look at (level 1) closed only on the 6th press.
-- Since the panel opens fully expanded (COLLAPSE_ON_OPEN), that start point is the
-- first thing you hit. New level = min(current, cursor level + 1) - count, so with
-- the cursor on a level-1 row one zm closes every level-1 symbol with children and
-- the next closes level 0. zr stays aerial's own: +1 from wherever zm left it.
--
-- WARN: SILENT FAILURE - reads aerial internals `collapse_level` and `max_level`. If
-- an update renames them, the pcall fails and aerial's own zm runs instead.
local function fold_from_cursor(bufdata, item, count)
  local aerial = require("aerial")
  local ok = item
    and pcall(function()
      local current = math.min(bufdata.collapse_level, bufdata.max_level)
      aerial.tree_set_collapse_level(0, math.min(current, item.level + 1) - math.max(1, count))
    end)
  if not ok then
    aerial.tree_decrease_fold_level(0, count)
  end
end

-- Folds in the panel survive edits (2026-12-03). aerial remembers a collapsed row by
-- `item.id`, which data.set_symbols builds as "<index>:<name>". Adding or removing a
-- symbol above a folded one shifts every index below it, so on the next symbol
-- update the fold silently reopened. Re-key each symbol by its path instead, the way
-- trouble.lua's assign_path_ids does: parent path + kind + name, with `#n` for
-- same-name siblings (JSX `p`, `div`). In aerial 28fe6e8 `id` is read only by the
-- collapsed table (BufData:is_collapsed / set_collapsed), so nothing else changes.
-- Runs once per symbol update (after aerial's update delay), one pass over the
-- symbols; never per keystroke.
--
-- A symbol whose name changes still loses its fold: its path changed. For a hook
-- row that includes the destructured names (`useX { a, b }`), so editing those
-- reopens it too. Stale keys of deleted symbols stay in the table, as they already
-- did with index ids.
local function stamp_path_ids(items, prefix)
  local count = {}
  for _, item in ipairs(items) do
    local base = prefix .. "/" .. tostring(item.kind) .. ":" .. tostring(item.name)
    local n = (count[base] or 0) + 1
    count[base] = n
    item.id = n == 1 and base or (base .. "#" .. n)
    if item.children then
      stamp_path_ids(item.children, item.id)
    end
  end
end

-- WARN: SILENT FAILURE - wraps aerial's internal data.set_symbols, relying on it to
-- keep `items` as bufdata.items (same tables) and to assign ids before returning. If
-- an update renames or reworks it, folds go back to reopening after edits; nothing
-- errors (the guard skips the wrap, the stamp is pcall'd).
local function keep_folds_across_edits()
  local data = require("aerial.data")
  local set_symbols = data.set_symbols
  if type(set_symbols) ~= "function" or data.path_ids_wrapped then
    return
  end
  data.path_ids_wrapped = true
  data.set_symbols = function(buf, items, ...)
    set_symbols(buf, items, ...)
    pcall(stamp_path_ids, items, "")
  end
end

-- zm / zr / zM / zR in the panel: refold the tree but keep the cursor on the symbol
-- it was on, like GoLand's structure view. aerial's own versions end in
-- tree.set_collapse_level -> _post_tree_mutate(bufnr) with no cursor position, which
-- re-syncs the panel cursor to the symbol under the CODE cursor, so every refold
-- made the cursor jump away (often to the top). `za`/`zo`/`zc` pass a position and
-- keep it already. A symbol the refold hides hands the cursor to its nearest
-- visible parent. Runs only on these keypresses: one pass over the visible rows.
--
-- WARN: SILENT FAILURE - relies on aerial internals: `bufdata:item(row)`, items'
-- `parent` links, and BufData:iter({ skip_hidden = true }) rows matching the panel
-- rows (as draw_details does). If an update breaks them, the cursor just stays
-- where aerial put it (pcall'd); the refold itself is aerial's own and still works.
-- `fold` is an aerial action name, or a function(bufdata, item, count) for zm below.
local function keep_cursor(fold)
  return function()
    local win = vim.api.nvim_get_current_win()
    local bufdata = require("aerial.data").get(0)
    local item = bufdata and bufdata:item(vim.api.nvim_win_get_cursor(win)[1])
    if type(fold) == "function" then
      fold(bufdata, item, vim.v.count)
    else
      require("aerial")[fold](0, vim.v.count)
    end
    if not item then
      return
    end
    pcall(function()
      local rows = {}
      for _, visible, row in bufdata:iter({ skip_hidden = true }) do
        rows[visible] = row
      end
      local target = item
      while target and not rows[target] do
        target = target.parent
      end
      if target then
        vim.api.nvim_win_set_cursor(win, { rows[target], 0 })
      end
    end)
  end
end

-- The lualine breadcrumb is on by default, but only from the first file opened
-- (BREADCRUMB_AUTO_GROUP below), so startup and the dashboard never load aerial.
-- While it is drawn, aerial is attached to every buffer and re-reads symbols
-- after each edit (debounced), even with the panel closed. Hidden (<leader>uB),
-- aerial does nothing until <leader>cs.
--
-- It is hidden by swapping in an empty component rather than removed, so it
-- keeps its slot, and lualine never `require`s the aerial component (which
-- would load the plugin). The key marks the slot, because lualine.get_config()
-- returns a deep copy and a table reference would not survive.
local BREADCRUMB_KEY = "aerial_breadcrumb"
local BREADCRUMB_AUTO_GROUP = "aerial_breadcrumb_default"

local function hide_breadcrumb(component)
  component[1] = function()
    return ""
  end
  component.cond = function()
    return false
  end
end

-- Aerial runs only while it is on screen: the panel open in any tab, or the
-- breadcrumb shown. Once started it never stops by itself (it keeps attaching
-- every buffer you enter and re-reading symbols after each edit), so the last
-- panel closing (q, :q, <leader>cs) stops it here, and <leader>cs starts
-- it again through its own setup(). Nothing of aerial or of this file is left
-- running while it is off: the WinClosed watcher only exists while it runs.
--
-- WARN: SILENT FAILURE - stop_aerial() relies on aerial internals: the
-- "AerialSetup" and "AerialBuffer" augroups and the `b:aerial_backend` var.
-- A missing "AerialSetup" group is reported, not ignored. After `:Lazy update`,
-- check that closing the panel still leaves 0 autocmds in groups named Aerial*.
local setup_opts -- aerial's resolved opts, kept for restarting it
local running = false
local breadcrumb_shown = false
local watcher_group = "aerial_on_demand"

local function panel_open()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "aerial" then
      return true
    end
  end
  return false
end

local function detach_all()
  local backends = require("aerial.backends")
  local data = require("aerial.data")
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    local name = backends.get_attached_backend(bufnr)
    if name then
      backends.get_backend_by_name(name).detach(bufnr)
      pcall(vim.api.nvim_clear_autocmds, { group = "AerialBuffer", buffer = bufnr })
      vim.b[bufnr].aerial_backend = nil
      data.delete_buf(bufnr)
    end
  end
end

local function stop_aerial()
  if not running or breadcrumb_shown or panel_open() then
    return
  end
  running = false
  pcall(vim.api.nvim_del_augroup_by_name, watcher_group)
  if not pcall(vim.api.nvim_del_augroup_by_name, "AerialSetup") then
    vim.notify(
      "aerial: no 'AerialSetup' group to remove, so it may keep running in the background",
      vim.log.levels.WARN
    )
  end
  detach_all()
  -- Closing the panel moves focus, and aerial reacts to that through a 10 ms
  -- throttled timer that is already queued and attaches the current buffer
  -- again. With the group gone nothing can queue another, so one late sweep
  -- after that timer is final.
  vim.defer_fn(function()
    if not running then
      detach_all()
    end
  end, 50)
end

-- Dimmed details (set_detail above) drawn into the panel. aerial has no hook for
-- extra text on a row, so after each of its redraws this adds an end-of-line
-- virtual text per row, plus a dim highlight over a hook's binding. The row
-- text itself is untouched, so jump, follow, `s`, `l` and folding are unaffected.
-- Runs only on aerial redraws (its own debounced re-renders), never on keystrokes
-- or cursor moves; one pass over the visible rows.
--
-- WARN: SILENT FAILURE - relies on aerial internals: `aerial.data`.get() and
-- BufData:iter({ skip_hidden = true }) yielding items in the same order as the
-- panel rows (as render.lua does), and panel buffers being created fresh with
-- filetype "aerial" (bufhidden=wipe). If an update breaks this, the details
-- just disappear (all calls are pcall'd). After `:Lazy update`, open
-- <leader>cs on a Go file and check that signatures still show after the names.
local detail_ns = vim.api.nvim_create_namespace("aerial_detail")
-- Byte length of each guide unit in opts.guides below (keep in sync)
local GUIDE_UNITS = { ["├╴"] = #"├╴", ["└╴"] = #"└╴", ["│ "] = #"│ ", ["  "] = 2 }

local function draw_details(aer_buf)
  if not vim.api.nvim_buf_is_valid(aer_buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(aer_buf, detail_ns, 0, -1)
  local ok, bufdata = pcall(require("aerial.data").get, aer_buf)
  if not ok or not bufdata then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(aer_buf, 0, -1, false)
  pcall(function()
    for _, item, row in bufdata:iter({ skip_hidden = true }) do
      local line = lines[row]
      if not line then
        break
      end
      -- Expand arrow before the icon (`›` collapsed, `⌄` open, blank for a
      -- leaf so icons stay aligned). The icon starts right after the guides,
      -- which take one 2-cell unit per level.
      local icon_col = 0
      for _ = 1, item.level do
        local unit = GUIDE_UNITS[line:sub(icon_col + 1, icon_col + 6)]
          or GUIDE_UNITS[line:sub(icon_col + 1, icon_col + 4)]
          or GUIDE_UNITS[line:sub(icon_col + 1, icon_col + 2)]
        if not unit then
          break
        end
        icon_col = icon_col + unit
      end
      local arrow = "  "
      if item.children and #item.children > 0 then
        arrow = bufdata:is_collapsed(item) and "› " or "⌄ "
      end
      vim.api.nvim_buf_set_extmark(aer_buf, detail_ns, row - 1, icon_col, {
        virt_text = { { arrow, "AerialArrow" } },
        virt_text_pos = "inline",
      })
      if item.exported ~= nil then
        -- Go visibility, like GoLand's lock icons: exported = green open lock,
        -- unexported = dim closed lock. Codicon locks: the thinnest lock glyphs,
        -- and `lock_small` is drawn smaller than a full lock. A terminal draws
        -- every glyph in one cell, so they cannot be shrunk below that.
        vim.api.nvim_buf_set_extmark(aer_buf, detail_ns, row - 1, #line - #item.name, {
          virt_text = item.exported and { { " ", "AerialVisibilityPublic" } } or { { " ", "AerialVisibility" } },
          virt_text_pos = "inline",
        })
      end
      if item.dim_from then
        -- The name is the end of the row: guides .. icon .. " " .. name
        local name_col = #line - #item.name
        vim.api.nvim_buf_set_extmark(aer_buf, detail_ns, row - 1, name_col + item.dim_from, {
          end_col = #line,
          hl_group = "AerialDetail",
          priority = 5000, -- above aerial's own name highlight
        })
      end
      if item.detail then
        vim.api.nvim_buf_set_extmark(aer_buf, detail_ns, row - 1, 0, {
          virt_text = { { " " .. item.detail, "AerialDetail" } },
          virt_text_pos = "eol",
          hl_mode = "combine",
        })
      end
    end
  end)
end

-- Redraw the details after aerial rewrites the panel lines; one scheduled pass
-- per batch of line changes. Detaches itself once aerial is stopped.
local function attach_details(aer_buf)
  local pending = false
  vim.api.nvim_buf_attach(aer_buf, false, {
    on_lines = function()
      if not running then
        return true
      end
      if not pending then
        pending = true
        vim.schedule(function()
          pending = false
          draw_details(aer_buf)
        end)
      end
    end,
  })
  vim.schedule(function()
    draw_details(aer_buf)
  end)
end

local function start_aerial()
  if running then
    return
  end
  running = true
  -- On a restart aerial's own setup() re-creates its autocmds and attaches the
  -- current buffer; before the first use it only stores the opts.
  require("aerial").setup(vim.deepcopy(setup_opts))
  local group = vim.api.nvim_create_augroup(watcher_group, { clear = true })
  -- Each panel buffer is new (aerial wipes hidden ones), so this sees them all
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "aerial",
    callback = function(args)
      attach_details(args.buf)
    end,
  })
  -- Switch a buffer to a better backend once its LSP attaches (Go: gopls).
  -- aerial's own LspAttach handler is meant to do this, but it picks the backend
  -- for the *current* buffer (backends.attach -> get_best_backend() without
  -- bufnr). When <leader>cs is pressed before gopls is ready, the current buffer
  -- is the panel, so the Go file stays on treesitter until the panel is reopened.
  -- This re-runs the same choice with the source buffer current. It does nothing
  -- when the backend is already the best one, and only exists while aerial runs.
  --
  -- WARN: SILENT FAILURE - relies on aerial internals `aerial.backends`.attach(buf,
  -- true) and get_attached_backend(). Remove this once aerial passes bufnr there
  -- (upstream bug in lua/aerial/backends/init.lua, M.attach). After `:Lazy
  -- update`, open a .go file, press <leader>cs at once, and check the panel shows
  -- struct fields (lsp) once gopls is up.
  vim.api.nvim_create_autocmd("LspAttach", {
    group = group,
    callback = function(args)
      local buf = args.buf
      vim.schedule(function()
        if not running or not vim.api.nvim_buf_is_valid(buf) then
          return
        end
        pcall(function()
          local backends = require("aerial.backends")
          -- A buffer aerial has not attached yet gets the right backend on BufEnter
          if backends.get_attached_backend(buf) then
            vim.api.nvim_buf_call(buf, function()
              backends.attach(buf, true)
            end)
          end
        end)
      end)
    end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      local win = tonumber(args.match)
      if win and vim.api.nvim_win_is_valid(win) and vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "aerial" then
        -- The window still exists during WinClosed, so check after it is gone
        vim.schedule(stop_aerial)
      end
    end,
  })
end

local function set_breadcrumb(show)
  if show == breadcrumb_shown then
    return
  end
  local lualine = require("lualine")
  local config = lualine.get_config()
  for _, component in ipairs(config.sections.lualine_c) do
    if type(component) == "table" and component[BREADCRUMB_KEY] then
      breadcrumb_shown = show
      if breadcrumb_shown then
        start_aerial()
        -- aerial's component, with hook bindings trimmed (lua/lualine/components)
        component[1] = "aerial_breadcrumb"
        component.cond = nil
      else
        hide_breadcrumb(component)
      end
      lualine.setup(config)
      if not breadcrumb_shown then
        stop_aerial()
      end
      return
    end
  end
end

local function toggle_breadcrumb()
  -- A manual choice wins over the default-on below, even before the first file
  pcall(vim.api.nvim_del_augroup_by_name, BREADCRUMB_AUTO_GROUP)
  set_breadcrumb(not breadcrumb_shown)
  vim.notify("Aerial breadcrumb " .. (breadcrumb_shown and "on" or "off"))
end

return {
  {
    "stevearc/aerial.nvim",
    -- LazyVim's extra loads aerial on LazyFile (every file open). A function is
    -- the only way to drop it: lazy.nvim merges list keys across fragments.
    event = function()
      return {}
    end,
    -- Breadcrumb on by default: shown once the first file is read, never at
    -- startup. Before VeryLazy lualine is not loaded yet (`nvim file.go`), so it
    -- waits for it; lazy.nvim's own VeryLazy handler is registered first, so
    -- lualine and its opts (the breadcrumb slot) are ready when this runs.
    -- Costs one autocmd until the first file, then nothing.
    init = function()
      local group = vim.api.nvim_create_augroup(BREADCRUMB_AUTO_GROUP, { clear = true })
      local function show()
        vim.schedule(function()
          pcall(vim.api.nvim_del_augroup_by_name, BREADCRUMB_AUTO_GROUP)
          set_breadcrumb(true)
        end)
      end
      vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
        group = group,
        once = true,
        callback = function()
          if package.loaded.lualine then
            show()
          else
            vim.api.nvim_create_autocmd("User", { group = group, pattern = "VeryLazy", once = true, callback = show })
          end
        end,
      })
    end,
    keys = {
      {
        "<leader>uB",
        toggle_breadcrumb,
        desc = "Toggle Aerial Breadcrumb",
      },
      {
        "<leader>cs",
        function()
          start_aerial()
          require("aerial").toggle()
          if COLLAPSE_ON_OPEN and require("aerial").is_open() then
            require("aerial").tree_close_all()
          end
        end,
        desc = "Aerial Symbols View",
      },
    },
    opts = function(_, opts)
      -- Sync options
      -- opts.autojump = true
      -- opts.highlight_on_hover = true
      -- opts.highlight_closest = true
      -- opts.highlight_mode = "last"

      -- Panel size & position rules (matching your 28% width choice)
      opts.default_direction = "right"
      -- opts.width = 0.28
      -- Dynamically clamp the 28% width between a minimum of 30 columns
      -- and a maximum of 43 columns, matching your snacks explorer layout logic.
      -- opts.width = math.min(math.max(math.floor(vim.o.columns * 0.28), 30), 43)
      opts.layout = {
        default_direction = "right",
        width = nil,
        -- Width fits the content, capped by max_width (the lesser of 60 columns
        -- or 35% of the editor); min_width wins over the cap in a narrow pane
        min_width = 50,
        max_width = { 60, 0.35 },
        -- Replacing `layout` drops LazyVim's win_opts, which left the rows flush
        -- against the window edge. The empty 2-cell sign column is the left
        -- padding; statuscolumn = "" stops LazyVim's global one drawing in it.
        win_opts = {
          signcolumn = "yes",
          statuscolumn = "",
        },
      }
      -- Tree-guide lines, drawn faint (AerialGuide in config below) so they show
      -- nesting without competing with the symbol names. The `╴` stubs are
      -- lighter than aerial's default `─` and match the snacks picker tree.
      opts.show_guides = true
      opts.guides = {
        mid_item = "├╴",
        last_item = "└╴",
        nested_top = "│ ",
        whitespace = "  ",
      }
      -- Go reads gopls first: its symbols carry types, struct fields and
      -- signatures (`detail`), which aerial's Go treesitter query does not have
      opts.backends = {
        ["_"] = { "treesitter", "lsp", "markdown", "man" },
        go = { "lsp", "treesitter" },
      }
      -- .jsx/.tsx keep the React-focused list (post_parse_symbol above relies on
      -- it). Every other filetype, .js/.ts included, shows all the symbols its
      -- backend reports.
      local react_kinds = {
        "Class",
        "Constructor",
        "Enum",
        "Function",
        "Interface",
        "Module",
        "Method",
        "Struct",
        "Variable",
        "Constant",
        "Component",
      }
      opts.filter_kind = {
        ["_"] = false,
        javascriptreact = react_kinds,
        typescriptreact = react_kinds,
      }
      -- React kinds (post_parse_symbol) get their own icons. Every kind keeps
      -- its icon when collapsed: the `›`/`⌄` arrow (draw_details) shows the
      -- state instead of LazyVim's generic "Collapsed" chevron.
      opts.icons = opts.icons or {}
      opts.icons.Component = " "
      -- Methods get the VS Code method cube (nf-cod-symbol_method): LazyVim gives
      -- Function and Method the same glyph
      opts.icons.Method = " "
      opts.icons.Constructor = " "
      opts.icons.TsType = opts.icons.Interface
      opts.icons.Hook = "󰛢 "
      -- (Collected first: adding keys while iterating with pairs() is undefined in Lua)
      local collapsed = {}
      for kind, icon in pairs(opts.icons) do
        if type(icon) == "string" and not kind:find("Collapsed$") and kind ~= "Collapsed" then
          collapsed[kind .. "Collapsed"] = icon
        end
      end
      for kind, icon in pairs(collapsed) do
        opts.icons[kind] = icon
      end
      opts.post_parse_symbol = post_parse_symbol
      opts.post_add_all_symbols = post_add_all_symbols

      opts.manage_folds = false
      -- Block two-way sync between your code folds and the aerial tree
      opts.link_folds_to_tree = false
      opts.link_tree_to_folds = false

      if COLLAPSE_ON_OPEN then
        opts.on_first_symbols = function(bufnr)
          require("aerial").tree_close_all(bufnr)
        end
      end
      opts.keymaps = {
        -- ["<2-LeftMouse>"] = "actions.tree_toggle", -- Double click to expand/collapse node
        ["<RightMouse>"] = "actions.tree_toggle",
        -- `s` scrolls the code to the symbol and keeps focus here (aerial's default is `p`)
        ["s"] = "actions.scroll",
        ["p"] = false,
        ["l"] = { callback = open_or_jump, desc = "Expand the symbol, or jump to it when there is nothing to expand" },
        -- aerial's own fold-level actions, minus the cursor jump (see keep_cursor);
        -- zm counts from the cursor's level instead (see fold_from_cursor)
        ["zm"] = { callback = keep_cursor(fold_from_cursor), desc = "Decrease the fold level from the cursor" },
        ["zr"] = { callback = keep_cursor("tree_increase_fold_level"), desc = "Increase the fold level of the tree" },
        ["zM"] = { callback = keep_cursor("tree_close_all"), desc = "Collapse all nodes in the tree" },
        ["zR"] = { callback = keep_cursor("tree_open_all"), desc = "Expand all nodes in the tree" },
      }
      return opts
    end,
    config = function(_, opts)
      -- Only stores the opts (aerial lazy-loads); start_aerial() runs the real setup
      setup_opts = vim.deepcopy(opts)
      require("aerial").setup(opts)
      keep_folds_across_edits()
      -- Signatures, types and hook bindings: the picker's secondary-text colour
      -- (path prefix), not Comment, which is italic in this theme
      vim.api.nvim_set_hl(0, "AerialDetail", { link = "SnacksPickerDir" })
      -- Guide lines take the explorer/picker tree colour (`surface.guide`), not
      -- aerial's default Comment fg, which reads as text. AerialGuide1..9 link here.
      vim.api.nvim_set_hl(0, "AerialGuide", { link = "SnacksPickerTree" })
      -- Icon colour per kind, JetBrains colours (KIND_COLORS above)
      set_kind_hl()
      -- Expand arrows and the Go exported/unexported lock: secondary text, like
      -- the details, so they read as structure, not content
      vim.api.nvim_set_hl(0, "AerialArrow", { link = "SnacksPickerDir" })
      vim.api.nvim_set_hl(0, "AerialVisibility", { link = "SnacksPickerDir" })
      -- Exported Go symbols: the green of GoLand's public lock (sampled, dark theme)
      vim.api.nvim_set_hl(0, "AerialVisibilityPublic", { fg = "#AAD07A" })
      -- Force Aerial's hover highlight to use your theme's grep/search highlight color
      vim.api.nvim_set_hl(0, "AerialHoverHighlight", { link = "Search" })
    end,
  },

  -- Mark the breadcrumb LazyVim's aerial extra adds and start it hidden; the
  -- aerial spec's init shows it on the first file, <leader>uB toggles it
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      for _, component in ipairs(opts.sections and opts.sections.lualine_c or {}) do
        if type(component) == "table" and component[1] == "aerial" then
          component[BREADCRUMB_KEY] = true
          -- One arrow between every symbol, and before the first one (the
          -- filename has separator = ""); none after the last one. An empty
          -- sep_highlight keeps the arrows in the section's own colour instead
          -- of aerial's default NonText.
          -- No leading arrow when the breadcrumb is empty, or while a tabline is
          -- drawn: the filename is hidden then (plugins/performance.lua), so the
          -- arrow would point from nothing.
          -- U+203A, single right-pointing angle quotation mark: a small text
          -- chevron. U+F105 (nf-fa-angle_right) was tried and looked too large.
          local arrow = "\u{203a}"
          component.sep = " " .. arrow .. " "
          component.sep_highlight = ""
          local tabline = require("config.tabline-visibility")
          component.fmt = function(str)
            return (str ~= "" and tabline.hidden()) and (arrow .. " " .. str) or str
          end
          component.separator = ""
          hide_breadcrumb(component)
          break
        end
      end
    end,
  },
}
