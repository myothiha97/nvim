# Go: Tell Built-in Calls From Your Own

## Status

Open. Filed 2026-12-10. Nothing is applied to the config.

## The Problem

In Go, a built-in call (`len`, `append`, `make`, `copy`, `min`, ...) and a call
to a function in your own package (`serve`, `decodeProblem`) both have no
prefix, and both are painted the same function blue (`#61afef`). So you cannot
tell them apart at a glance. Today the only check is `K` (hover), which says
"built-in function".

Package and method calls (`bytes.Contains`, `t.Errorf`) are not the problem:
their prefix already marks them.

## What Is Known

- Tree-sitter tags Go built-ins as `@function.builtin`, and `serve` does not get
  that capture. So `@function.builtin.go` can style Go built-ins alone, without
  touching other languages.
- gopls semantic tokens do not override it: no `@lsp` function group is painted
  (`lua/plugins/lsp.lua`).
- Today `@function.builtin` is set to the function blue on purpose
  (`lua/colorschemes/solarized-osaka/init.lua`, comment above it).

## Tried

- **Same blue + italic** (`{ fg = "#61afef", italic = true }` on
  `@function.builtin.go`), 2026-12-10. Built on a branch and previewed live.
  Rejected: did not look good.

## Ideas Not Tried Yet

- Cyan `#56b6c2`, the One Dark Pro built-in colour. Risk: close to the member
  teal `#77c5b9`, so `len(` may read like `entry.Msg`.
- Another colour not used by any role yet (check `custom-latest` in
  `lua/colorschemes/solarized-osaka/variants.lua` first).
- Bold instead of italic.

Measure any candidate against its neighbours before choosing (see
`notes/palette-reference.md`).
