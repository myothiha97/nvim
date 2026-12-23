# Session Context: Neovim Insert-Mode Workflow (macOS)

Handoff from a claude.ai chat session (2026-10-28). Load this file at the start of a new session to continue.

## About me
- Developer on macOS; daily editor is Neovim (config in Lua).
- Stack: Go, React/Node/TS, Python, Lua, Bash, Rust, Solidity, C++.

## Goal
Stay in **insert mode** while editing and writing code. I do **not** want to:
- press `Esc` (or switch to normal mode) to navigate,
- use arrow keys,
- press `Ctrl-O` manually (fine if mappings use it under the hood).

Navigation and editing should live on **Option (Alt/Meta)** and/or **Cmd** + hjkl-style keys, mirroring normal-mode letters. Cmd mappings should override macOS/terminal Cmd shortcuts while inside nvim.

## What's been established
- On macOS, "Meta" = Option. Neovim treats `<M-x>` and `<A-x>` identically; requires the terminal's "Option as Meta/Alt" setting.
- Cmd is written `<D-x>` in Neovim. Terminals intercept Cmd shortcuts, so they must either:
  1. **Translate Cmd+key → Alt+key** (works in any terminal; nvim config only needs `<A-…>`; bonus: readline Meta keys in the shell), or
  2. **Pass Cmd through natively** (Ghostty `keybind = cmd+h=unbind`, Kitty `map cmd+h no_op`, Neovide) and map `<D-…>` in nvim.
- The terminal can't see nvim's mode; passed-through Cmd keys reach every mode and the shell. Insert-only behavior comes from defining mappings with mode `'i'`.
- OS-level shortcuts (Cmd+Tab, Cmd+Space, Cmd+Shift+3/4/5) never reach the terminal; disable in System Settings → Keyboard → Keyboard Shortcuts, or use Karabiner-Elements scoped to the terminal app.
- Keep Cmd+C / Cmd+V / Cmd+Q / Cmd+W unmapped.

## Proposed keymap (not yet confirmed as applied)
```lua
local keys = {
  h = '<Left>', j = '<Down>', k = '<Up>', l = '<Right>',
  w = '<C-o>w', b = '<C-o>b', e = '<C-o>e',
  x = '<Del>', d = '<C-o>dw', o = '<C-o>o',
  y = '<C-o>yy', p = '<C-o>p', u = '<C-o>u', r = '<C-o><C-r>',
  s = '<Cmd>w<CR>',
}
for key, rhs in pairs(keys) do
  vim.keymap.set('i', '<A-' .. key .. '>', rhs, { silent = true })  -- Option
  vim.keymap.set('i', '<D-' .. key .. '>', rhs, { silent = true })  -- Cmd
end

-- Extras proposed earlier:
-- <A-0> → <C-o>^   <A-4> → <End>   <A-g>/<A-G> → gg/G   <A-[>/<A-]> → {/}
-- <A-O> → <C-o>O   <A-D> → <C-o>D  <A-J>/<A-K> → move line down/up (<Cmd>m .+1<CR> / <Cmd>m .-2<CR>)
-- Finer undo while staying in insert mode:
-- vim.keymap.set('i', '<Space>', '<Space><C-g>u')
```

Built-in insert keys to keep available: `Ctrl-W`, `Ctrl-U`, `Ctrl-H`, `Ctrl-T`/`Ctrl-D`, `Ctrl-R {reg}`, `Ctrl-N`/`Ctrl-P`, `Ctrl-X` submodes, `Ctrl-G u`. Don't remap `Ctrl-H`.

## Next steps
1. Review my actual dotfiles: `~/.config/nvim`, terminal config, shell rc files.
2. Identify which terminal I use and configure Cmd pass-through or Cmd→Alt translation for it.
3. Check existing keymaps and plugins for conflicts with the mappings above.
4. List findings first, then propose edits — don't change files until I approve.
