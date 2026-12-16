# TypeScript "Launch file" needs tsx on PATH

Status: open. Found 2026-12-16 by the Node/Python E2E run for PR #135
(`scripts/e2e/suite_node_py.py`, scenario `node/typescript-launch-sourcemaps`).

## What happens

`<leader>dC` → "Launch file" on a `.ts` file starts no debug session: no stop at
the breakpoint, no debug layout. The screen at the E2E timeout (40 s) showed no
error message.

## Why

LazyVim's typescript extra builds "Launch file" with
`runtimeExecutable = vim.fn.executable("tsx") == 1 and "tsx" or "ts-node"`
(`lazyvim/plugins/extras/lang/typescript/init.lua`, its nvim-dap
configurations). Neither tool is installed on this Mac (checked 2026-12-16):

- nvm: no global `tsx` or `ts-node` in any version (v18.18.2 to v22.22.0);
  v22.22.0 is first on the terminal PATH
- Homebrew node: only `npm` is installed globally
- Volta: default Node 18.18.2, global packages are claude-code and vitest. This
  is the Node that Neovide gets when started from the Dock (item 1 in
  [`known-issues-e2e-2026-12-03.md`](known-issues-e2e-2026-12-03.md))

A project's own `node_modules/.bin/tsx` is not seen either: `executable()` only
searches PATH, so the config falls back to `ts-node`. Not tested.

## Proof it is only the missing tool

With `tsx` installed into a scratch folder and put on PATH for one run, the
scenario passed: the breakpoint in the fixture's `math.ts` was hit through
source maps.

## Options

1. Install it, outside the config: `npm i -g tsx`. nvm keeps global packages
   per Node version, so redo it after switching versions. For Neovide from the
   Dock (Volta): `volta install tsx`.
2. Config change (needs the change gate): add a "Launch file" fallback that is
   always there, such as `npx tsx`, or Node 22's `--experimental-strip-types`
   (not on Volta's Node 18), or at least a clear message when neither tool is
   on PATH. Not tried.

Until then, `node/typescript-launch-sourcemaps` fails on this Mac for this
reason alone, on any branch.
