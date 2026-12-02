# E2E report: blink.cmp completion in Go, TS and TSX (2026-12-02)

## Bottom line

- Completion works well for clean typing in all three languages. The menu opens as you
  type, the right local symbol ranks first, and `<CR>` accepts it and stays in insert mode.
- **B1, Go typos are filtered by gopls, not by blink.** With a typo, the real Go symbol
  disappears and only plain `buffer` words with the same spelling are left (the `abc` rows
  in your screenshot). This is not a blink config problem; blink never receives the item.
  TS/TSX typos keep the real LSP item.
- **B2, snippets outranked real symbols: fixed on this branch.** After a `.`, an exact
  snippet prefix won over the method (`items.fil` -> `fil` snippet first; `<CR>` gave
  broken code), and the `ctx` / `err` snippets tied with the variables and came first.
  Snippets are now 5 below LSP and hidden right after a `.`.
- **B3, placeholder text after accepting: fixed on this branch** (your request). Go
  functions now insert `name()` with the cursor inside, and snippets insert empty tabstops.

## How tested

- Neovim 0.12.7 (release binary), plugins restored at the `lazy-lock.json` commits
  (blink.cmp 78336bc / v1.10.2, **Rust matcher**, prebuilt binary verified per session),
  treesitter parsers built from their pinned revisions, gopls v0.24.0, vtsls 0.3.0.
- Config: `main` at 92128c8, then this branch.
- The real TUI runs in tmux at 200x50. Keys are typed one character at a time (60 ms
  apart) with `tmux send-keys`. Blink's list (label, source, kind, score) is read over the
  `--listen` socket, after waiting until it stops changing. A screenshot is taken at key steps.
- Fixtures: `scripts/e2e/fixtures/blinkgo` (Go module) and `blinkts` (TS + React 18, TSX),
  copied to `/tmp/blink-e2e-fx` by `suite_blink.py --setup`.
- Every scenario ran 3 times. The frecency database is deleted before each session, so
  runs measure the config, not what earlier runs accepted.

## Limits

- Ran on Linux, not macOS + Ghostty + tmux: fonts, Option-key and `<C-i>`-vs-`<Tab>`
  terminal encoding are not covered. The PNG screenshots have no Nerd Font, so the kind
  icons show as boxes.
- Typing pace is simulated (60 ms per key). A much faster burst could hit different
  gopls re-request timing.
- Server versions: gopls v0.24.0, vtsls 0.3.0, TypeScript 5.6.3. Yours may differ.
- Not covered: Python/Lua/SQL completion, path and cmdline completion, the docs window
  (`<C-f>`), signature help, `<leader>ab` / `<C-b>` menu toggle, auto-imports of
  unimported Go packages, Copilot interaction.
- One leftover swap-file warning (W325) from an aborted exploratory run is visible
  on some screenshots. It is harness noise, not a config issue.

## Results (3 runs each)

| Scenario | Result | Notes |
|---|---|---|
| go/clean-prefix-and-accept | 3/3 pass | `userS` -> `userService` first; `<CR>` accepts; `strings.Conta` -> `Contains`; `retu` -> `return` |
| go/accept-no-placeholders | 3/3 pass (branch) / 0/1 on main | main: `println(args ...Type)`, SELECT mode |
| go/typos | 3/3 fail `[known B1]` | missing letter (`usrService`) passes; swapped/wrong letter and short typos lose the LSP item |
| go/snippets-vs-lsp | 3/3 fail `[known B2]` | `ctx`, `err`, `fmt.pf` |
| ts/clean-prefix-and-accept | 3/3 pass | `userSer`, `console.wa`, `retu` |
| ts/accept-no-placeholders | 3/3 pass (branch) / 0/1 on main | main: `console.log(object);` with `object` selected |
| ts/typos | 3/3 pass | `usreService`, `requestCoumt`, `console.wran`, `ctz`, `console.lgo` all keep the LSP item |
| ts/snippets-vs-lsp | 3/3 fail `[known B2]` | `items.fil`, `items.red` |
| tsx/jsx-and-hooks | 3/3 pass | `{cou`, `{hadnleClick`, `<button onCli` / `onClcik`, `useEf`, `uef` |

Total on branch before B2: 18/27 pass (all 9 failures the known findings, 3/3 the same).
After B2: 24/27, only `go/typos` (B1) fails.
No flaky checks.

### Measured lists (top items, `label[source/kind]score`)

```
Go  'userSrevice'      -> userService[buffer/Text]165 | UserService[buffer/Text]161
Go  'requestCoumt'     -> requestCount[buffer/Text]185
Go  'strings.Contians' -> (no menu)
Go  'ctz'              -> ctx[snippets/Snippet]141 | ctx[buffer/Text]38 | ...
Go  'usrService'       -> userService[lsp/Variable]273 | ...
TS  'usreService'      -> userService[lsp/Variable]268 | UserService[lsp/Class]264 | ...
TS  'console.lgo'      -> log[lsp/Method]159 | group[lsp/Method]154 | ...
Go  'ctx'              -> ctx[snippets/Snippet]170 | ctx[lsp/Variable]170 | ...
Go  'err'              -> err[snippets/Snippet]170 | err[lsp/Variable]170 | ...
Go  'fmt.pf'           -> pf[snippets/Snippet]152 | Printf[lsp/Function]132
TS  'items.fil'        -> fil[snippets/Snippet]170 | fill[lsp/Method]180 | filter[lsp/Method]180 | ...
TS  'items.red'        -> red[snippets/Snippet]170 | reduce[lsp/Method]180 | ...
Go  'fmt.pf' + <CR>    -> fmt.fmt.Printf("\n", )        (broken code)
TS  'items.fil' + <CR> -> items..filter(() => {          (broken code; on main: items.array.filter(...))
```

## Fixed on this branch: B3, no placeholder text after accepting

Seen (your screenshot and reproduced): accepting `println` gave `println(args ...Type)`
with `args ...Type` selected. Custom snippets did the same (`console.log(object);`,
`array.filter((item) => {`).

| Cause | Fix | File |
|---|---|---|
| LazyVim's Go extra sets gopls `usePlaceholders = true` | `usePlaceholders = false`: gopls still adds `()`, cursor inside | `lua/plugins/lsp.lua` |
| Custom snippet bodies have default text (`${1:object}`) | snippets provider `transform_items` rewrites `${N:text}` to `${N}` | `lua/plugins/blink-cmp.lua` |

After the fix:

```
Go  printl     -> println()            insert mode, cursor inside ()
Go  fmt.Printl -> fmt.Println()
Go  handleReq  -> handleRequest()
Go  fn         -> func ()  {           (was: func name() returnType {)
TS  clg        -> console.log();       cursor inside ()
TS  fil        -> .filter(() => {      (was: array.filter((item) => {)
```

- Cost: the transform runs once per completion request on the filetype's snippet list
  (~30 Go, ~60 TS items): one `gsub` each. It does not run on every keystroke, because the
  snippets source is not re-queried while you keep typing the same word. Startup: main
  median 117.0 ms vs branch 119.5 ms (n=15 each, ranges overlap: noise). No new modules.
- Trade-off: snippets whose default text was useful now start empty, e.g. `pf` ->
  `fmt.Printf("\n", )` (was `%+v` / `value`), `wr`, `fori`, `forr`. Tab still walks the stops.
  If you want a few to keep their defaults, an exception list is a 2-line change.
- TS functions insert the bare name with no `()`. That is unchanged: your
  `completeFunctionCalls = false` + blink `auto_brackets` off. JetBrains inserts `name()`
  with the caret inside. Turning `auto_brackets` on would match it; not done, since
  you didn't ask.
- Regression checks: `go/accept-no-placeholders`, `ts/accept-no-placeholders`. Both go red
  on main (negative control below).


## Fixed on this branch: blue fill while typing inside an accepted call

- Seen (your screenshot): after `println()` was accepted, the text typed between the
  parentheses had a blue box until you left insert mode.
- Cause: gopls sends the call as a snippet (`println(${1})$0`). Nvim highlights the
  field being typed with `SnippetTabstopActive`, which links to `Visual` (`#24275a`).
- Fix (`lua/colorschemes/solarized-osaka/init.lua`, `on_highlights`): `SnippetTabstop`
  and `SnippetTabstopActive` get `bg = "NONE"`. The snippet session itself is unchanged.
- Check: `go/accept-no-placeholders` types inside `println(|)` and asserts both groups
  have no background. Red on main (`2369370` = `#24275a` on both), green 3/3 with the fix.

## Flagged, not fixed: B4, `<Tab>` never jumps between snippet fields

- `config/keymaps.lua:560` maps insert `<Tab>` to cursortab accept, then Copilot NES,
  otherwise a literal tab. That replaces Nvim's default `<Tab>` snippet jump, so a
  snippet's later fields (e.g. `fori`, `fn`, `fil`) can only be reached by moving the
  cursor by hand. Leaving insert mode ends the session (`autocmds.lua` ModeChanged).
- Same on main; not caused by this branch. Matters more now that tabstops are empty.
- Suggested fix: in that mapping, before the literal tab, return
  `<Cmd>lua vim.snippet.jump(1)<CR>` when `vim.snippet.active({ direction = 1 })`
  (and `<S-Tab>` for -1). Keymap change, so your decision. ~15 min + a suite check.

## Flagged, not fixed (your decision)

| # | Finding | Cause | Suggested fix | Effort |
|---|---|---|---|---|
| B1 | Go: a swapped/wrong letter removes the real symbol; only `buffer` words remain | gopls filters server-side (`format.go`: `matchScore <= 0` -> dropped) and marks results incomplete, so blink re-asks each keystroke. No gopls option turns this off. VS Code + gopls behaves the same | (a) Accept it; backspace past the typo. (b) Wrap blink's LSP source to treat gopls results as complete for the current word, so blink filters the earlier list itself (typo-tolerant). Risk: items gopls would only find for a longer prefix (deep completions, unimported packages) don't appear until a new word starts. Needs its own trial | (a) 0 / (b) ~1 h + test |


## Fixed on this branch: B2, snippets below real symbols

- Cause: snippets `score_offset = 100` (same as LSP), the `exact` sort, and no
  trigger-character check in blink's snippets source.
- Fix (`lua/plugins/blink-cmp.lua`): snippets `score_offset = 95`, and `should_show_items`
  hides them when the word follows a `.` (one character read per request).
- After: `ctx`/`err` list the variable first, snippet second; `fmt.pf` -> `fmt.Printf()`;
  `items.fil` -> `fill`/`filter` only; `clg`/`uef` on an empty line still put the snippet first.
- Visibility check (the reason snippets were set to 100: a fully typed prefix once showed
  no snippet). Every prefix typed in full on an empty line, 94 snippets:

| Setting | Shown | Ranked 1st | Worst rank |
|---|---|---|---|
| 100 (before) | 93/94 (`bench` missed once, shown in the other runs) | 93 | 1 |
| 95 + hidden after `.` (now) | 94/94 | 86 | 3 |
| blink default (-4) | 94/94 | 87 | 3 |

  The 8 below first are Go snippets named like a real symbol (`ctx`, `err`, `fmt`, `http`,
  `json`, `main`, `pkg`, `test`): the symbol is first, the snippet right under it. The
  `exact` sort is why even -4 shows every snippet; the old disappearance most likely
  predates that sort (history is squashed, so not provable).
- Suite after B2: 24/27, the 3 failures per run are B1 (`go/typos`, 3/3 the same).

## Comparison with JetBrains and VS Code

| | This config | JetBrains (2026.3 docs) | VS Code (defaults, source) |
|---|---|---|---|
| Typo tolerance | blink allows missing/wrong letters; TS keeps the LSP item, Go loses it (gopls) | not documented; in practice none | only swaps of two neighbouring letters, 3+ chars |
| Ranking | exact, then fuzzy score + frecency + proximity, then server order | relevance (ML ranking on usage) | fuzzy score, then server order |
| Snippets | same weight as LSP (B2) | live templates mixed in by relevance | mixed in by score, no boost |
| After accepting a function | Go `name()` (branch), TS bare name | `name()` caret inside, parameter-info popup | server-defined |

## Negative controls

- Placeholder checks with the fix stashed (unchanged main config): 6/6 red, with the
  exact symptom (`println(args ...Type)` in SELECT mode; `console.log(object);`).
- B2 checks with the trial fix: green; with main: red. So the checks detect the defect,
  not a tie or a harness artefact.

## Harness issues met

- Treesitter tarball downloads blocked (HTTP 403) -> a `Press ENTER` prompt blocked
  Neovim. Built each parser from its pinned git revision instead.
- `o` on the `// E2E` marker line continued the comment (formatoptions). The suite uses `S`.
- blink loads on `InsertEnter`, so the Rust-matcher check runs after the first keystrokes.
- vtsls labels optional props as `onClick?`. The checks strip the `?`.
- `:Lazy! restore` on a fresh install rewrote `lazy-lock.json` with newer commits. It was
  reverted and restore was run again; plugins match main's lockfile.

## Files changed

- `lua/plugins/lsp.lua`: gopls `usePlaceholders = false` (B3)
- `lua/plugins/blink-cmp.lua`: snippets `transform_items`, empty tabstops (B3); score 95 and hidden after `.` (B2)
- `lua/colorschemes/solarized-osaka/init.lua`: no fill on snippet fields
- `docs/CLAUDE.md`: Completion section
- `scripts/e2e/suite_blink.py`, `scripts/e2e/fixtures/blinkgo/`, `scripts/e2e/fixtures/blinkts/`,
  `scripts/e2e/README.md`: new suite
- this report

## Manual check on your Mac

1. `:Lazy reload blink.cmp` is not enough for gopls; restart Neovim.
2. Go: type `printl` then `<CR>` -> `println()` with the cursor inside, no selection.
3. TS: type `clg` then `<CR>` -> `console.log();` with the cursor inside the parens.
4. Go: type `prind` -> still only `abc` (buffer) rows. That is B1, unchanged.
