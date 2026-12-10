# Solarized Osaka Upstream Update

## Status

Deferred to the 2026-12-31 config checkpoint (moved from 2026-10-20). The freeze was suspended 2026-11-11 (`rules.md`), so this is no longer blocked, but it is still not urgent: update only if the current theme is broken or you accept the colour-change risk below.

Recorded 2026-08-11 after upstream advertised a large update ending at `0df74ef`.
The current known-good lock is `f675d9a5c58f3b0d6158d665a623f81a62e7bdaf`.

## Why It Is Deferred

The upstream batch refactors palette construction, adds palette tiers, removes color
helpers, and adds a vivid style. The local theme is not a simple option override. It
uses upstream internals while building four local variants:

- `require("solarized-osaka")._load()`
- `require("solarized-osaka.config").options`
- `require("solarized-osaka.colors").setup(...)`
- Upstream highlight and palette names consumed by local syntax overrides

The update may be compatible, but it has a larger-than-normal chance of changing
colors or breaking variant loading. There is no current bug or workflow need that
justifies taking that risk (it was written during the freeze).

## Checkpoint Procedure

1. Create a dedicated branch. Never test the update on `main`.
2. Read the upstream diff from the pinned commit before updating, especially changes
   to `_load`, config options, color construction, and highlight names.
3. Start one unlocked session with `NVIM_LAZY_UNLOCK=1 nvim` and update only
   solarized-osaka.nvim.
4. Run the Lua parse check, clean boot, and `git diff --check`.
5. Load and inspect all five entry points:
   - `solarized-osaka-custom-latest` (the default)
   - `solarized-osaka-custom-v1`
   - `solarized-osaka-custom-v2`
   - `solarized-osaka-custom-v3`
   - `solarized-osaka-original`
6. Confirm custom-latest still has the violet keyword, yellow warm side,
   `#9eabac` brackets, `#7f9195` delimiters, raised body text and `#2ac3de` Type;
   and that custom-v1 still renders the copper build unchanged.
7. Confirm diagnostics, git signs, lualine, CodeCompanion, LSP doc floats, and Trouble
   colors did not inherit syntax-palette changes.
8. Inspect real TSX, Go, and Lua files in Ghostty. Compare against the pinned build.
9. Keep the update only if behavior and appearance are proven equivalent or an
   intentional upstream improvement is explicitly accepted.

If compatibility work becomes large or visual results regress, keep the current pin
and revisit at a later scheduled checkpoint.
