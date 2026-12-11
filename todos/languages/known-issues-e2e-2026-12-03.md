# Known issues from the 2026-12-03 E2E run

Status: open. Left as is on purpose. Source:
[`docs/advance-features/testing/e2e-report-2026-12-03.md`](../../docs/advance-features/testing/e2e-report-2026-12-03.md),
section 5 "Flagged, not fixed". Read that section for the full reasoning.

This file was referenced from the root `CLAUDE.md` but was never committed. It was
added on 2026-12-10 from the report.

| # | Issue | Why not fixed | Workaround / fix |
|---|---|---|---|
| 1 | **Node 18.** A Neovim started without `.zshrc` (Neovide from the Dock) gets Volta's Node 18, and js-debug needs Node 20+, so the Node debugger fails. | Outside the config. | `volta install node@22`, or start Neovide from a terminal. |
| 2 | **F-TSNEW.** A new `.tsx` file opened with `:e` and never saved gets no project auto-imports (tsserver "inferred" project). Note in `lua/plugins/lsp.lua`. | Upstream (tsserver). | `:w` once after creating the file. |
| 3 | **F-BPFIRST.** The first `<leader>dd` of a session in JS/TS/Python can do nothing if typed under ~100 ms, because that press also loads nvim-dap. | Minor, intermittent. Fix means loading nvim-dap at startup. | Press it again. |
| 4 | **F-WK.** Insert-mode `<C-o>"_D` types the text: which-key's `"` trigger takes the key. Note in `lua/config/keymaps.lua`. | Fix would drop the `"` register popup. | Never put a register after `<C-o>` in a map. Untested fix: which-key `plugins = { registers = false }`. |
| 5 | **TSX first open.** The first `.tsx` of a session costs ~300 ms of treesitter query compiling; later files open in 16 to 43 ms. | Upstream query size. | None needed. |

Older items still open from 2026-11-23: F7 (Vitest `it.each` names), F12 (panicking
Go test inline text), B1 (blink typo items), F24 (TSX breadcrumb). F-TSALIAS (rename
through an import alias) is ignored by choice.
