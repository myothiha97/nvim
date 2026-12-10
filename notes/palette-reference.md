# Palette reference

Compact companion to the three theme files. Holds the prose that used to live in
their comments, so the code can stay a data table.

- **Deep archive** (full arguments, session-by-session measurements, rejected
  experiments): [`syntax-palette-decisions.md`](syntax-palette-decisions.md)
- **Follow-up items and their status**: [`../todos/theme/syntax-palette-followups.md`](../todos/theme/syntax-palette-followups.md)
- **Silent-failure traps across the whole config**: [`silent-failure-surfaces.md`](silent-failure-surfaces.md)

Read this before changing a value. Most obvious ideas have already been tried,
measured, and rejected for a recorded reason.

> ## Most sections below are HISTORY. Live values: the table right below.
>
> Most role sections were written for the **salmon build** (2026-09-08) and the
> September retune. Since then most roles moved again (One Dark Pro function and
> type colours, green strings, coral parameters, warm grey gutter) and the theme
> went transparent on a `#171716` background.
>
> The **reasoning, the measurements and the rejected candidates are still valid
> and still worth reading** — that is why this file is kept. Older contrast
> figures were taken on the teal backgrounds (`#031219`, `#001014`), not on
> `#171716`; check which one a number used before extending it.
>
> **The authority is a running editor and `custom-latest` in `variants.lua`:**
> `:lua =vim.api.nvim_get_hl(0,{name='@boolean',link=false})`
>
> Still open: `@property` == `Function` (now both `#61afef`).

---

## Live values as of 2026-12-10

Measured with `nvim_get_hl` on a headless editor. Background `#171716`
(`reference.black_matte_color.medium_dark` in `lua/config/ui.lua`), transparent
in the terminal, opaque in Neovide. Contrast is WCAG against `#171716`. Ghostty
tags content display-p3, so authored numbers are **not** what the panel emits:
accents arrive with more chroma.

> **This table is a hand-maintained SNAPSHOT and drifts.** Re-check with
> `nvim_get_hl` before quoting it.

| role | hex | source | note |
| --- | --- | --- | --- |
| body / `@variable` / `@module` | `#b1bebf` | `body.brighter` | 9.39:1. `@module` on body since 2026-11-25 |
| delimiter (operators) | `#b98f79` | `delimiter.warm_taupe` (2026-11-24) | 6.21:1. Base build uses `mid_high` `#7f9195` |
| separator (`.` `,` `;` `:` `?.`) | `#8f9a9b` | `delimiter.separator_neutral` (2026-11-25) | 6.21:1. Base build follows `delimiter` |
| bracket | `#a9a88b` | `bracket.pale_yellow_dim` (2026-11-25) | 7.40:1. Base build uses `mid_high` |
| HTML/JSX/TSX/Vue tag wrappers | `#b1bebf` | tracks `palette.body` in `init.lua` | was pinned to `base0` `#9eabac` until 2026-09-09 |
| function (declarations and calls) | `#61afef` | `func.onedark_pro_func_blue` (2026-10-21) | 7.59:1. Decl/call split closed 2026-11-27 |
| type / `@constructor` | `#e5c07b` | `type.high_contrast_warn_gold` (2026-10-21) | 10.39:1. Interfaces use it too |
| boolean / `@constant` / `@constant.macro` / `@number` | `#ed8e55` | `boolean.tokyonight_dim` | 7.35:1. `Number` is painted with it (`hl.Number`) |
| punctuation accent (`Special`, `@punctuation.special`, `@string.escape`, `@attribute`, `@variable.builtin`) | `#baac0d` | `keyword.brighter` | 7.68:1 |
| parameter (`@variable.parameter`) | `#e06c75` | `keyword.coral_red` | 5.61:1. Also painted from LSP tokens (`@lsp.type.parameter`) |
| `@variable.member` | `#77c5b9` | `member.tokyonitght_cyan_S40` | 8.95:1. Every language, Go included |
| string / `Character` | `#9ece6a` | `string.tokyonight_string_S51` (2026-10-06) | 9.82:1 |
| keyword / `@keyword.import` | `#a17bcc` | `keyword.warm_violet` | import keywords via the `import` role since 2026-09-24 |
| comment | `#5f767d` | `comment.dimmer` (2026-12-10) | 3.74:1. Back on `dimmer` after a trial of `neutral` `#7d7b77` (2026-11-08 to 2026-12-10, 4.25:1); clearer separation from the `#171716` background |
| `@property` (object/dict keys, JSX attrs) | `#61afef` | links to `Identifier` | **unstyled**, duplicates Function; see [member](#member) |
| gutter `LineNr` | `#5b5a56` | hardcoded in `init.lua` | 2.60:1, warm grey |
| keyword_grammar | *unread* | nothing paints it | experiment rejected twice |

**Palette status: the closure is SUSPENDED since 2026-11-11** (`rules.md`). It
was "closed, ~90% done" on 2026-09-08 with four items left open (a red to
replace the subdued yellow, member colours, key and value colours, boolean
colours); all four have since moved.

### The copper keyword (2026-09-08)

`keyword` was moved from violet to `punctuation.explored.copper_soft` `#ba662b`
and **reverted the same day**, so violet is live again. Kept because the numbers
are the argument for not retrying it casually: it put **two** dense roles on the
warm side. Measured against the live background `#031219`:

| role | hex | L\* | C\* | hue | contrast |
| --- | --- | --- | --- | --- | --- |
| keyword (new) | `#ba662b` | 52.0 | 54.8 | 58 | 4.55:1 |
| keyword (violet, base build) | `#a17bcc` | 58.1 | 47.8 | 310 | 5.63:1 |
| punctuation | `#aea134` | 65.5 | 56.3 | 98 | 7.20:1 |
| error red | `#ff3b30` | 56.7 | 88.7 | 36 | 5.36:1 |

What the numbers say, for and against:

- **It satisfies the pairing rule well.** Keyword C\* 54.8 against punctuation
  56.3 is a gap of 1.5 — the closest balanced pairing this palette has had
  (violet/terracotta was 0.4, violet/copper_mid was 23.2). Both calm, neither
  drowns the other.
- **The error-red constraint holds**, at dE76 43.0. Note the metric: the recorded
  17.8 figure for `copper_mid` is dE2000, which is not comparable — dE76 numbers
  run larger. Do not read 43.0 as "2.4x better than copper_mid".
- **It is now the palette's dimmest accent, at 4.55:1** — 0.05 over the WCAG AA
  floor, where violet had 5.63:1. Nothing is sub-AA, but there is no headroom.
- **Two dense warm roles 40° apart.** Keyword is the densest capture in the daily
  stack and punctuation the densest accent, and they are now dE76 40.7 apart
  where violet/yellow was 100.3, i.e. 2.5x closer. What separates them is
  lightness (13.5 L\*), which is rule 1 broken knowingly — the same trade the
  Type/Function pair makes. The thing to watch is whether keywords and brackets
  blur together in dense TSX; that is a dose question, so judge it on real files.

### The punctuation verdict (2026-09-08)

Terracotta red and subdued yellow stayed close. Analysis scored yellow better and
it still reads best in daily use, so **yellow stays even though it goes against
personal colour preference**, and no red variant has beaten it. The `punctuation`
and `parameter` lines are therefore left commented out in `custom-latest`, which
falls through to the base palette's `keyword.subdued`.

(2026-12-10: no longer live. `custom-latest` now sets `punctuation =
keyword.brighter` `#baac0d` and `parameter = keyword.coral_red` `#e06c75`.)

Candidates kept commented in place as one-line toggles, in the order they were
tried: `punctuation.terracotta`, `punctuation.explored.copper`,
`punctuation.explored.clay`. `explored.salmon` was tried live on 2026-09-08 and
reverted the same session.

---

## Why the theme is overridden at all

Stock solarized-osaka had three measured faults:

1. **Roles collided with meaning.** `Type` was yellow500, so every `int`,
   `string`, `float64`, `ReactNode`, `Optional` read as gold, which in Go and TS
   is most of a signature. `@module` and `@keyword.import` linked to a saturated
   alarm red 31° of hue from the error red, so `import` and `package main` read
   as diagnostics.
2. **Punctuation was painted as language.** `Operator` and
   `@punctuation.delimiter` carried the keyword colour, so every `=`, `.`, `,`,
   `;` counted as a keyword. Measured at an 11× coverage spread between two Lua
   files in the same repo.
3. **It ran hot on a near-black background.** High chroma against L\* 5 is what
   reads as glare; stock sits ~17% higher in weighted chroma.

Priority order when solving it: long-session comfort, then role separation, then
staying recognisably Solarized. Not "prettier".

Where it landed against upstream on real files: −17% weighted chroma in TSX,
−23% in Go, loudest accent down from C\* 90.6 to 75.5, four of five accents still
on canonical Solarized hues. Less saturated, not darker.

## One accent hue on the warm side

The palette's shape is **four lightness steps ordered by how much the thing
means** — body 76.0, names 65.5, punctuation 62.8/58.9, comments 44.6 — with
**exactly one accent hue on the warm side instead of two**.

(2026-12-10: written for the September build. The live palette now has gold
types, a yellow accent, orange booleans and coral parameters on the warm side,
so re-measure before quoting this rule as satisfied or broken.)

That last clause is the one that gets broken, and 2026-09-08 confirmed it
empirically. Yellow punctuation beside a salmon `member` was rejected on sight.
The census shows the reason is **not dose** — total warm ink was identical either
way, to two decimal places:

| file | three warm hues | total | two warm hues | total |
| --- | --- | --- | --- | --- |
| `api.ts` | salmon 15.40 + yellow 11.98 + amber 4.48 | **31.86%** | salmon 27.38 + amber 4.48 | **31.86%** |
| `demo.go` | 6.66 + 3.49 + 2.84 | **12.99%** | 9.50 + 3.49 | **12.99%** |
| `Panel.tsx` | 12.11 + 3.50 + 2.24 | **17.85%** | 15.62 + 2.24 | **17.86%** |

So no amount of retuning a hex fixes it: splitting one warm field into two
similar-dose warm hues 58° apart is what reads as busy. Keep the warm side to one
dominant hue plus at most one **low-dose** accent — which is what `boolean` is,
at 0.65–4.48%.

**Corollary.** `punctuation` and `member` are separate roles, so splitting member
off the string cyan does *not* require moving punctuation. Moving it anyway is
still correct: unifying the two keeps the warm side to one hue and leaves room
for the boolean. Tightest warm pair is 20.0 unified, against 16.1 when
punctuation and member hold different hues and the boolean has to squeeze between
them.

## Four rules that keep being relearned

1. Two roles must not share a hue band; splitting by lightness alone fails.
2. Tune hue and chroma. Lightness-only moves land under the perceptual floor.
3. Frequency is inversely related to brightness.
4. If a colour looks right in some files and wrong in others, the variable is
   **coverage**, not value.

Corollaries used throughout: dE ~4.7 is where two colours already read as one,
and "make it brighter" is almost always a chroma request, not a lightness one.

---

## keyword

`Keyword`, `Statement`, `@keyword`, `@keyword.function`, `@label`, plus the
`.tsx`/`.javascript` scoped variants. `@keyword.operator` (`and`, `or`, `not`) is
written explicitly in `init.lua` because it is stored as a bare string link whose
target goes neutral.

Densest capture in the daily stack, so rule 3 binds hardest here.
**Stop rule: re-measure if keyword dose passes ~7% of ink.**

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `warm_violet` | `#a17bcc` | L\* 58.1, C\* 47.7, h310; emits 58.6/52.3/312 | **SELECTED 2026-08-10.** Sits inside the band its neighbours occupy, 10.3 L\* below body text |
| `kanagawa` | `#957fb8` | C\* 33.5 | best minimum separation (22.6) but flat |
| `tokyonight` | `#9d7cd8` | — | more vivid and cooler, drifts to the blue family |
| `warm_rose` | `#b67faf` | — | clearest from blue, but reads rose not keyword |
| `tokyonight_magenta` | `#bb9af7` | L\* 69.7 | above body text, rule 3 |
| `catppuccin_mauve` | `#cba6f7` | L\* 74.0 | same problem, worse |
| `olive` | `#849900` | h111, L\* 59.6, C\* 67.0, 5.92:1 | held the slot 2026-08-09 only. Rejected on **display stability**: shifts 4.2° toward green between laptop and external monitor (yellow shifts 0.5), and lands dE ~0.2 from git-added green `#859900`, undoing what commit `bdb87f0` decoupled |
| `balanced` | `#aea10c` | h98, L\* 65.4, C\* 67.4, 7.16:1 | held 2026-08-08→08-10, still reachable as `custom-v2`. Highest contrast, the only hue here that reads as actual yellow (below ~L\* 62 it turns khaki). Lost to violet on emitted chroma (87.9), not hue. Dose reference still valid: comfortable to ~6% of glyphs, uncomfortable past ~10%; only Lua exceeded, at 11.6% |
| `darker` | `#a3970b` | h98, L\* 61.6 | ladder rung |
| `brighter` | `#baac0d` | h98, L\* 69.5, 7.68:1 on `#171716` | **live value of `punctuation`** (the accent yellow) |
| `amber` | `#b59a00` | h92 | warmer |
| `citron` | `#9ea100` | h104 | cooler |
| `subdued` | `#aea134` | h98, C\* 56 | base-build value of `punctuation` + `parameter`; was live in `custom-latest` until September |
| `hushed` | `#aea042` | h98, C\* 50 | C\* 35 is the muddiness floor |
| `gold` | `#b99004` | — | the theme's own yellow500, ruled out by hand |
| `drab` | `#8c9644` | h111, C\* 44 | rejected 2026-08-08, "too fade" |
| `verdant` | `#5da100` | h125, C\* 75 | rejected, "dracula green" |
| `sage` `moss` `fern` `clover` `juniper` `leaf` `grass` | `#66985e` `#629959` `#5d9a53` `#599e49` `#569f41` `#4ea339` `#56a325` | — | older greens, all rejected as cool/vivid rather than warm |

## keyword_grammar

Lua's `end` / `then` / `do`, dimmed so block grammar reads as chrome.

**Rejected wholesale 2026-08-09, and nothing reads the table.** The mechanics
worked and the coverage numbers were real (8.6% of glyphs down to 6.3%); every
quiet colour simply read as out of place next to the accents, five in a row. Lua
is a config language here, not part of the daily stack, so its density is not
worth a fourth colour.

Two structural things to know before reopening:

- `end` is the right target and `local` is not. An `end` sits alone on its line
  where a quiet colour reads as chrome; a `local` sits against a variable name
  where the same colour reads as dirt.
- Keep candidates **cool**. A warm hue dimmed far enough to recede stops being
  that hue and becomes brown; every warm candidate was rejected as bronze.

Redoing it needs `after/queries/lua/highlights.scm` back (deleted 2026-08-09):
`; extends`, then `[ "end" "then" "do" ] @keyword.structure`, because the runtime
query files those tokens under the construct they close.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `cool_grey` | `#75878a` | h215, L\* 55.0, C\* 7.0, 5.06:1 | the wired default. 10.7 dE from Comment, 12.2 from body |
| `base00` | `#637981` | 4.15:1 | one step down, 4.7 dE from Comment, sub-AA |
| `fg` | `#839395` | — | one step up, only 7.8 dE from body text |
| `warm_grey` | `#888474` | h98, C\* 9.3 | rejected, still read as bronze |
| `bronze` | `#8b8465` | h98, C\* 17.9 | rejected, a brown |
| `base0` | `#9eabac` | L\* 69.0 | brighter than the keyword it defers to |

## comment

Full ladder with numbers is in `palette.lua` (`comment`). Ratios marked
"teal" were taken on the old teal background; `#171716` ones are current.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `neutral` | `#7d7b77` | L\* 51.7, C\* 2.4, 4.25:1 on `#171716` | warm grey, live 2026-11-08 to 2026-12-10. Dropped for `dimmer`, which separates more clearly from the `#171716` background |
| `readable` | `#698087` | L\* 52.1, 4.56:1 (teal) | the only AA rung on the teal background; read as too bright there |
| `subtle` | `#637981` | L\* 49.4, 4.15:1 (teal) | small approved lift from upstream `#576d74` (3.48:1). Live briefly in September |
| `dimmer` | `#5f767d` | L\* 48.0, 3.74:1 on `#171716` | selected 2026-09-09, replaced by `neutral` 2026-11-08, **LIVE again since 2026-12-10** |

## body

`Normal`, `NormalFloat` and `@variable`, one value by design: a plain identifier
**is** body text in this palette. Rule 3 binds hardest here since it is the most
frequent colour on screen, so it is raised only far enough to be seen.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `base0` | `#9eabac` | L\* 69.0, 8.23:1 | the theme's own, and the pre-2026-09-05 default |
| `base1` | `#adb7b7` | L\* 73.7, +4.6, dE 3.7 | the theme's next rung, at the perceptual floor: measured, too small to see |
| `brighter` | `#b1bebf` | L\* 76.0, +7.0, 10.19:1, dE 5.3 | **SELECTED.** Clears the floor, still 3.7 L\* under the base Type |
| `brightest` | `#bcc9ca` | L\* 80.0, +11.0 | passes the Type colour, rule 3. Reviewed 2026-09-07: not needed |
| `base2` | `#ede7d3` | L\* 91.6 | the theme's base2, and a cream rather than a grey |

## delimiter

Operators and delimiters (`=` `.` `,` `;` `:`, and via `init.lua` the JSX
wrappers, which are separately pinned to `base0`).

Why there is a choice at all: upstream paints these olive `#849900`. Moving them
to `base0` put them on the **same value as `@variable`**. The value of a variable
never changed, but `base0` went from 32.0% to 38.1% of glyphs on
`lua/config/quickfix-persistence.lua` and from 272 to 464 separate runs (+71%),
so a name lost the coloured edge its operators used to give it. That is what
"variables look faded next to upstream" was. Rule 4: the variable is not the
variable.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `kanagawa_mid` | `#96abd3` | L\* 69.7, C\* 22.7, 8.21:1 | LCh midpoint between `kanagawa` and `kanagawa_saturated`, trialled 2026-09-07; live again 2026-11-20 to 11-24. As an operator colour its worst pair is func blue (11.3) |
| `kanagawa_green` | `#8db488` | L\* 69.5, C\* 28.4, h140, 8.16:1 | rejected, user preferred returning to blue |
| `kanagawa_saturated` | `#90abdd` | L\* 69.7, C\* 28.4, 8.20:1 | user liked it; kept as the stronger end of the comparison |
| `pale_yellow` | `#cfcea7` | L\* 81.9, C\* 20.5, 11.81:1 | warmer comparison, user preferred Kanagawa's tone. Brackets 2026-11-24 for one day: 11.14:1 on `#171716`, brighter than body, so dimmed to `bracket.pale_yellow_dim` |
| `pale_cyan` | `#9cc8ca` | L\* 77.7, C\* 15.1, 10.44:1 | closer to variables and cyan Type than Kanagawa |
| `kanagawa` | `#9cabca` | L\* 69.8, C\* 17.6, 8.23:1 | user likes this tone; the reference for the trials |
| `warm_taupe` | `#b98f79` | L\* 62.8, C\* 21.9, 6.58:1 | rejected 2026-09 as muddy for all punctuation. **LIVE for operators only since 2026-11-24** (6.21:1 on `#171716`); best worst-pair of every candidate here for operators, 12.8 vs `nil`/numbers |
| `base0` | `#9eabac` | L\* 69.0, 8.23:1 | identical to `@variable`, the problem described above |
| `base00` | `#637981` | L\* 49.4, 4.25:1 | dE 18.0 from base0 (the edge comes back) but **sub-AA** and only dE 4.7 from Comment, so punctuation starts reading as commented-out. Judged by eye 2026-09-05, lost to the maximin rung |
| `base01` | `#576d74` | — | Comment itself. Listed to be explicit it is not a candidate |
| `mid_high` | `#7f9195` | L\* 58.9, 5.93:1, worst sep 13.8 | **the maximin rung, and the BASE-build value of both punctuation roles** |
| `mid` | `#798c91` | L\* 56.9, 5.54:1, worst 12.4 | one rung down |
| `mid_low` | `#73878d` | L\* 55.0, 5.18:1 | most body edge, closest to Comment |
| `brighter` | `#859699` | L\* 60.9, worst 12.1 | above the maximin, kept to show the curve turn over |
| `brightest` | `#8b9b9e` | L\* 62.8, worst 10.4 | held `delimiter` for one day |
| `separator_neutral` | `#8f9a9b` | L\* 62.8, C\* 4.2, 6.21:1 on `#171716` | **LIVE for the `separator` role since 2026-11-25.** Same contrast as `warm_taupe`, neutral hue; dE00 body 10.3, comment 12.0, bracket 13.7, operator 22.1 |

### The maximin ladder, and why not to rebuild it

The theme's ramp jumps 19.6 L\* from `base00` to `base0` with nothing between, so
`mid*` are synthesised on the same grey axis (hue 206, C\* interpolated).
Punctuation has to stay clear of body text **above** it and Comment **below** it,
and those pull in opposite directions, so the best value is the crossover:

| hex | L\* | AA | dE body | dE comment | worst |
| --- | --- | --- | --- | --- | --- |
| `#798c91` | 56.9 | 5.54:1 | 15.7 | 12.4 | 12.4 (`mid`) |
| `#7f9195` | 58.9 | 5.93:1 | 13.8 | 14.4 | **13.8 ← selected** |
| `#859699` | 60.9 | 6.33:1 | 12.1 | 16.2 | 12.1 |
| `#8b9b9e` | 62.8 | 6.75:1 | 10.4 | 17.9 | 10.4 (`brightest`) |
| `#91a0a2` | 64.8 | 7.19:1 | 8.7 | 19.5 | 8.7 |

So "make it brighter to distinguish it better" is **false** above this rung: past
58.9 every step buys comment separation by giving up more body separation, and
the worst pair gets worse.

**The two-rung split was tried and dropped.** 2026-09-05 to 09-06 `delimiter` sat
one rung above `bracket` (`brightest` over `mid_high`), on the argument that
operators carry more meaning than brackets. Dropped because the gap it bought was
dE 3.5, and this palette's own precedent treats dE 4.7 as the point where two
colours read as one. It paid the delimiter's best body separation (13.8 → 10.4)
for a difference nobody can see. The roles still exist separately so a future
build can move them apart; `custom-latest` currently holds one value for both.

**The split came back on 2026-11-25, by role rather than by rung.** Operators,
separators and brackets are now three roles (`delimiter`, `separator`,
`bracket`). The deciding observation was the member-access dot: on a warm hue it
sat between two cool tokens (`config.Load`, `syscall.SIGINT`) at dE 36 from both,
so a one-glyph mark read as an orange speck on most Go lines. Separators went to a
neutral grey at the same 6.21:1; operators kept `warm_taupe`, which sits 22.1 from
the separator grey, so `:=` and `.` read as two classes. Brackets went to
`bracket.pale_yellow_dim` (7.40:1), the bright pale yellow dimmed under body.

**Colour was tried here too, 2026-09-06, and lost.** The delimiter role is 10.5%
of code ink in TS/TSX and 14.6% in Go, the highest dose in the palette. A sweep of
every hue at 5° steps, chroma 6–45, across L\* 50–68, tops out at worst-case
dE 23.3 against the twelve live colours. The wheel is full. Do not reopen without
a new colour to make room with. Full argument:
[`syntax-palette-decisions.md`](syntax-palette-decisions.md), "2026-09-06:
punctuation settles".

`mid_high` was also verified by measuring rendered pixels of real Go, TSX, TS and
Lua screens rather than by eye: every operator glyph peaks at exactly that hex,
including the thinnest ones (`*` and `.` at 26 lit pixels) and the `==`/`!=`
ligatures.

## punctuation

`Special`, `Debug`, `@variable.builtin`, `@module.builtin`, `@punctuation.special`
(`${}`), `@keyword.import`, JSX tag names, and via the `parameter` role also
`@variable.parameter` and `@constructor`.

The densest accent in the palette: 19.1% of ink in markup-heavy TSX. Whatever sits
here is the warm side of the screen on its own, because every other accent is cool
(violet 310, azure 250, sky 249, cyan 187).

**Hard constraint:** keep clear of the error red `#ff3b30` (L\* 56.7, C\* 88.7,
h36, set in `init.lua`) so brackets never read as diagnostics. Chroma does that
work, not hue: every warm value here sits within a few degrees of h36, and the
only one measured to clear dE 20 was an amber at h70 that failed for other
reasons.

**Live value is `keyword.brighter` `#baac0d` (2026-12-10), not anything in this
table.** It was `keyword.subdued` `#aea134` when this was written. Yellow
replaced copper on 2026-09-05 and the choice was reaffirmed 2026-09-08. It wins on
two things copper could not fix: copper was the palette's only sub-AA colour
(4.56 → 7.37:1) and its tightest pair against the error red (dE 17.8 → far).
Dropping copper also removes the chroma outlier from the accent set, so emitted
spread falls 31.2 → 24.0. AI analysis scored yellow better and it still reads best
in daily use, so it stays even though it goes against personal colour preference.
`punctuation.copper_mid` is the one-word revert.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `copper_mid` | `#be6421` | L\* 52.0, C\* 60.0, h58, 4.56:1, emits C\* 75.5 | selected 2026-08-11, replaced 2026-09-05. Fixed terracotta's two defects: 4.26 → 4.56:1, and error-red distance 13.4 → 17.8. **Known cost:** emits C\* 75.5 against violet's 52.3, a gap of 23.2 where terracotta held 0.4, so punctuation out-saturates the keyword. If the screen ever reads punctuation-heavy, that gap is the cause |
| `terracotta` | `#b55f4a` | L\* 50.1, C\* 42.9, h40, 4.26:1, emits C\* 52.0 | held until 2026-08-11, wired as `custom-v3`. The only value satisfying the pairing rule perfectly. Two defects: the palette's only sub-AA colour, and the tightest pair against the error red. Display-stable where copper is not, but fades against bright neighbours on P3 |

### The pairing rule (found 2026-08-11)

The keyword and punctuation accents want the **same emitted chroma** or one drowns
the other. Exactly two balanced pairings exist: both loud (upstream olive 87.3 /
orange500 90.6, gap 3.2) or both calm (violet 52.3 / terracotta 52.0, gap 0.4). It
is a two-data-point rule and it cannot see temperature, which is why it was
overruled for copper. Check it before raising either of this pair.

### `punctuation.explored`

Everything measured on 2026-08-11, kept as one group so the same three ladders are
not rebuilt a fourth time. **Nothing reads it.** All were rejected on **looks**
despite measuring well ("too orange or too pink"), so judge anything from here on
looks, never on the numbers alone.

Lightness ladder at h40, chroma held at the balance point. The measured best
direction: closes the 9.1 L\* gap to the accent cluster, fixes the sub-AA
contrast, and is the only axis that keeps the pairing intact. Rejected because
h40 stops being earthy and starts reading pink on the way up.

| value | hex | numbers |
| --- | --- | --- |
| `clay` | `#c16953` | L\* 54.0 (+4), 4.90:1 |
| `coral` | `#c76e58` | L\* 56.0 (+6), 5.25:1 |
| `salmon` | `#cd735d` | L\* 58.0 (+8), 5.62:1, lands exactly on the cluster |

Hue ladder at salmon's lightness, so hue is the only variable. Rotating toward red
is close to free: contrast stays flat and the error-red distance **improves**
(11.8 at h40 → 13.1 at h26), because rotating off that red's own h36 beats
matching its lightness. The browner direction at the same three lightnesses was
measured and not pursued: h46 gives `#be6b4d` / `#c47052` / `#ca7557`.

| value | hex | hue |
| --- | --- | --- |
| `sunset` | `#cf7163` | 34 |
| `blush` | `#d16f68` | 30 |
| `dusty_rose` | `#d16e6c` | 26 |

Chroma ladder at h58, the one that produced the 2026-08-11 selection. All share
L\* ~52, so saturation is the only variable; `terracotta` is the C\* 42.9 end of
the same axis. Each rung roughly halves the pairing gap.

| value | hex | numbers |
| --- | --- | --- |
| `copper_soft` | `#ba662b` | C\* 54.8, emits 67.9, pairing gap 15.6 |
| `copper_warm` | `#c26116` | C\* 65.1, emits 83.7, gap 31.4. dE 1.3 from `copper_mid`, i.e. the same colour, and 8 points worse on pairing, so do not re-run that comparison |
| `copper` | `#cb6001` | C\* 72.6, emits 97.2, gap 44.9. Judged too bright. **Live value of `CursorLineNr`** |

Why `copper` reads "brighter": it is only +2.9 L\* over terracotta, under the
perceptual floor, so the whole impression is chroma (+29.7). A "make it brighter"
request on this role is almost always a chroma request. Check which axis the
complaint is on before building a ladder.

Off-axis, measured and rejected for reasons worth keeping:

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `ember` | `#c85c27` | C\* 63.1, gap 26.0, h51 | the redder middle |
| `sienna_hot` | `#d85d13` | C\* 74.7, gap 44.1 | — |
| `balanced_amber` | `#a67136` | L\* 52.0, C\* 43.1, h70, 4.56:1 | satisfied **every** numeric constraint at once: balanced, AA-clean, and the only warm value ever measured to clear dE 20 from the error red (24.9). Lost because h70 is amber, and at 19.1% of TSX ink it would have put gold back on screen, which is what moved `Type` off yellow originally |
| `solarized_orange` | `#cb4b16` | L\* 49.2, C\* 72.5, h48, 4.13:1 | the real Solarized orange, for reference: copper's saturation at a redder hue, and why copper reads as "more solarized". The theme's own orange500 `#c94c16` is the same colour to within dE 1. Both sub-AA |

Untried in place. `tokyonight` measures better than terracotta on both defects
(7.19:1, dE 21.3 from the error red) but at L\* 65.5 it clears the accent cluster
entirely rather than joining it.

`#f7768e` (`tokyonight`), `#c75b6b` (`muted_contrast`), `#bf2c47` (`crimson`),
`#b02669` (`magenta`), `#e03857` (`vivid`), `#ab3a4f` (`bright`), `#b83e55`
(`lighter`), `#993141` (`darker`), `#f6524f` (`red300`), `#b7211f` (`red700`).

## parameter

Parameter names. Split off `punctuation` on 2026-09-05 so a build can recolour
them alone. It held the same yellow until the October retune; **live now is
`keyword.coral_red` `#e06c75`** (5.61:1 on `#171716`), chosen for contrast
against the gold types. Uses are painted too, through `@lsp.type.parameter`
(vtsls/gopls semantic tokens, 2026-11-26). `@constructor` no longer follows this
role: it sits on the type gold.

No variant table of its own: every candidate is already measured under
`punctuation` or `keyword`. One constraint is specific to this role: hue 70 and
below is the same colour as copper punctuation (`balanced_amber` measures dE 8.5
from it), which is why the warm band below yellow is closed to it.

**`parameter` must be named alongside `punctuation` in any build.** It defaults to
the punctuation **value**, not the punctuation **role**, so a build that moves
`punctuation` alone silently leaves parameters behind, and nothing errors.

## func

`Function`, `Identifier`, `@markup.link`.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `azure` | `#1d98cd` | hsl(198,75,46), L\* 59.1, C\* 38.5 | the base-build selection |
| `vivid` | `#359ee9` | hsl(205,80,56) | live in custom-latest until 2026-10-21, retained on review 2026-09-07 |
| `deeper` | `#2797e7` | hsl(205,80,53) | — |
| `brighter` | `#268bd2` | — | the theme's own blue500 |
| `blue300` | `#49aef5` | — | — |
| `balanced` | `#4488ab` | C\* 27.2 | reads muddy on this background |
| `onedark_pro_func_blue` | `#61afef` | L\* 69.1 C\* 39.6 h262, 7.59:1 | **live `func` in custom-latest** since 2026-10-21 |

### Declaration vs call split (TRIAL from 2026-11-26)

Roles `func_declaration` (`@function`, `@function.method`) and `func_call`
(`@function.call`, `@function.method.call`, builtin calls). Constraint: blue hue
only; bold rejected. On `#171716`, separation as Ghostty draws it (P3):

| option | declaration | call | call WCAG / APCA | call P3 C\* | decl vs call | notes |
| --- | --- | --- | --- | --- | --- | --- |
| today | `#61afef` | `#61afef` | 7.59 / 54.7 | 44 | 0 | |
| 1 | `#61afef` | `#96aac5` | 7.56 / 54.3 | 18 | 12.2 | readable, but greyish: risk of "tinted body text" |
| 2 | `#61afef` | `#879dbb` | 6.47 / 47.3 | 20 | 12.2 | readability loss |
| — | `#61afef` | `#7090bb` | 5.46 / 40.6 | 28 | 12.2 | best CLEARLY-blue call with decl kept; too dark |
| 4 | `#5cc3fe` | `#8db0e0` | 8.05 / 57.3 | 31 | 12.3 | **REJECTED on screen 2026-11-26**: call too faded, hue drifted (h270 vs 262) |
| 6 | `#61afef` | `#7aadde` | 7.57 / 54.4 | 34 | 3.9 | same hue + lightness, chroma 40 -> 30. Swapped for 7 the same day before an on-screen verdict |
| **7 (trial)** | **`#61afef`** | **`#73aee3`** | **7.60 / 54.6** | **37** | **2.6** | chroma 40 -> 33, Myo's pick. At the JND: a calmer call blue, not a visible split |

Same-hue ladder behind option 6 (L\* 69, h262, only chroma moves, so every rung
reads 7.56-7.61:1 / APCA 54.3-54.6): C\*36 `#6caee9` dE 1.6, C\*33 `#73aee3`
2.6, **C\*30 `#7aadde` 3.9**, C\*27 `#81add8` 5.3, C\*24 `#86acd3` 6.7, C\*21
`#8cacce` 8.3, C\*18 `#91abc8` 10.1. The tension it shows: rungs drawn at P3
C\* <= 30 (C\*27 and below) are as desaturated as `#8db0e0`, which read faded,
while every rung that stays vivid is under dE 4 from the declaration. A
same-hue split here is a calmer page, not an obvious role change. If no
difference is visible after the trial, keeping one blue is the honest verdict.

Why the declaration has to move for option 4: `#61afef` sits near the top of
the blue gamut at its lightness, so a call colour 12 away must go greyish or
dark. Lifting the declaration by the little room above it (max 6.7) lets the
call stay saturated (on paper). Costs: the declaration blue changes slightly; red-green
(deutan) separation of calls from the lavender interface drops to 4.7 (7.5 for
today's blue). Also ruled out: cyan-blue h225 `#30a3bd` (off-hue), violet-blues
(crowd keyword + lavender), a stronger declaration with calls unchanged (6.7 max).

**VERDICT, 2026-11-27: CLOSED. One blue, `#61afef`, for declarations AND calls,
no bold.** `func_declaration` and `func_call` are both `false` (the roles and the
four group assignments in `init.lua` stay, as a no-op, so a future split is one
line). No new colour introduced.

Why, in Myo's words first: a softer call blue like `#73aee3` needs more on-screen
testing to judge, and the colour work was already tiring; the config is being
wrapped up and needs quick decisions. Supporting evidence:

- **The trialled split could not be decided.** Side-by-side splits of the same
  file (2026-11-27, Ghostty screenshots, call-name pixels sampled): `#61afef`
  calls drew at C\* 26-27, `#73aee3` at C\* 20-23, a measured on-screen dE00
  of 3.2-3.6. Visible as "calmer", not as a role change, and not decidable.
- **Bold was measured and still declined.** Bold declaration ink drew at L\* 64
  C\* 30.5 (~6.46:1) against plain calls at L\* 61-62 C\* 26-27 (~5.9:1), about
  9% more contrast and 20-35% more ink per glyph. Effective, but disliked on
  look; in TSX every `const handleX = () =>` would be bold.
- **Popular themes do not split.** Checked from their sources, 2026-11-27:

| ecosystem | same colour for declaration and call | splits |
| --- | --- | --- |
| VS Code (resolved for TS + Go scopes) | Dark Modern, Dark+, One Dark Pro, Tokyo Night, Monokai, Night Owl, Ayu Dark, Dracula, GitHub Dark, Catppuccin (10/10) | none |
| Neovim (treesitter groups) | Tokyo Night, Catppuccin, Kanagawa, Gruvbox, OneDark, Nightfox, Everforest, Material, Sonokai, Dracula, vscode.nvim (11/13) | Rosé Pine: method calls only (`iris` vs `rose`); GitHub theme: bash commands only |
| JetBrains (`DefaultColorSchemesManager.xml`, Dracula theme) | Dracula | **Darcula**: declarations `#ffc66d`, calls uncoloured (plain text) |

  No theme uses a same-hue softer call colour. Not verified: JetBrains' New UI
  dark default, GoLand/WebStorm language-specific defaults (not public),
  Cyberdream, VS Code Nord and Gruvbox (files not found).

## type

`Type`, `@type.builtin`, `@constructor`. Setting the base `Type` group is the
whole fix: `@type`, `@type.builtin`, `@type.definition`, `Typedef` and `Structure`
all link to it, and so does every `@lsp.type.*` group (inert here:
`lua/plugins/lsp.lua` clears every `@lsp` group except a short list of links,
so treesitter stays the main painter).

Hard to place for two reasons. TSX tags every imported PascalCase name as `@type`,
React components included, so it is the densest capture there and genuinely rare
in Go and Python. When this was written the blue band was full: String/member
cyan sat at h187 and Function at h250, leaving only the middle. (Strings are
green now.)

**Closed 2026-09-07, reopened 2026-10-21.** The base build keeps the historical
bright selection. `custom-latest` used `nvim_type` from 2026-09-07 (item 8 of
`../todos/theme/syntax-palette-followups.md`), then the sky rungs, and since
2026-10-21 the gold `high_contrast_warn_gold` (last row). The reasoning recorded
in `palette.lua`: a hue across the wheel from the function blue separates types
from functions better than another blue-cyan.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `sky` | `#0edfff` | h220, L\* 82.0, C\* 43.6, 11.79:1 | the only rung in the blue band clearing dE 20 against Function (20.7); everything at L\* 74–78 scores 13–18. Rejected on sight as too bright: it buys that separation purely with lightness |
| `sky_calm` | `#56cae7` | h225, L\* 76.0, C\* 34.0, 9.96:1 | tried 2026-08-09, rejected after a pass over Go/Lua/TS/TSX. Scores well in isolation, but h225 sits **between** String (187) and Function (250), so it reads as ambiguous rather than distinct: String separation falls to 18.8 where `#7dcfff` holds 25.5. A worst-neighbour score cannot see that, only reading real files can |
| `sky_soft` | `#49ddff` | h225, C\* 39.6, vs Function 19.8 | — |
| `sky_softer` | `#61dbff` | h230, C\* 36.5, vs Function 19.0 | — |
| `sky_dim` | `#39cce9` | h222, L\* 76, C\* 38 | dE 4.6 from `sky`, borderline |
| `tokyonight` | `#7dcfff` | h249, L\* 79.7, C\* 33.5, 11.08:1 | **the base selection.** Restored 2026-08-09 after three replacements were tried and rejected on real files. Shares h249 with Function and splits on lightness alone (dE 16.2), rule 1 broken knowingly. What carries the pair is the 20.6 L\* gap, the largest of any candidate; it is also 25.5 from String where the closest rival managed 18.8 |
| `vscode_entity` | `#c0caf5` | h284, C\* 22.9 | rejected 2026-08-09, read "flat". De-accenting via chroma failed here exactly as on the keyword ladder: treat chroma as presence in this palette, never as the calming lever |
| `periwinkle` | `#a7b1fe` | h290, C\* 42.0 | measured best of everything tried (worst 20.9, and it dissolved the Type/Function pair entirely) and still lost on looks |
| `nvim_type` | `#2ac3de` | 15.2 from func, 16.4 from string | live in custom-latest until 2026-10-21 (now the gold `high_contrast_warn_gold`) |
| `vscode_support` | `#0db9d7` | 12.7 from func | rejected |
| `high_contrast_warn_gold` | `#e5c07b` | 10.39:1 on `#171716` | **LIVE in custom-latest since 2026-10-21.** One Dark Pro's type gold; also `@constructor` and interfaces |

### interface (`@type.interface`, 2026-11-26)

Its own role so TS and Go interfaces read apart from classes, structs, enums and
aliases (GoLand/WebStorm parity). `false` follows `type`. Painted from LSP tokens
only (`lua/plugins/lsp.lua`); builtin `error`/`any`/`comparable` stay gold.

**ON TRIAL: `lavender` `#c0b3f5` in `custom-latest` since 2026-11-26.**
Fallback: `periwinkle`, one line in `variants.lua`.

Sweep, 2026-11-26: every in-gamut LCh value at L\* 62-76 (not above body),
C\* 20-60, every 5 degrees of hue, scored by worst dE00 against the 13 live code
roles on `#171716` (body, keyword, func, type, string, literal, parameter,
member, accent, operator, separator, bracket, comment).

| value | hex | L\* | C\* | h | contrast | vs func | vs keyword | vs body | worst | verdict |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `periwinkle` | `#a7b1fe` | 74.1 | 41.7 | 290 | 8.85:1 | **14.6** | 17.3 | 20.6 | func 14.6 | first pick (best of the 6 existing type candidates); too close to the function blue it sits beside in every signature. Fallback |
| **`lavender`** | `#c0b3f5` | 76.1 | 35.9 | 300 | 9.40:1 | 21.6 | **15.6** | 20.2 | keyword 15.6 | **trial.** Trades keyword distance (a neighbour only at the declaration) for function distance (a neighbour at every use). Less saturated than periwinkle but 2 L\* lighter, at the body ceiling |
| muted lavender | `#c6b5d8` | 76.1 | 19.9 | 309 | 9.40:1 | 27.0 | 18.1 | 19.3 | keyword 18.1 | not tried: low chroma, the "reads flat / tinted body" failure of `vscode_entity` on 2026-08-09 |
| dusty mauve | `#d9b0c8` | 76.1 | 19.9 | 341 | 9.39:1 | 34.0 | 20.9 | 22.8 | keyword 20.9 | best measured, not tried: pink, rejected twice in these notes ("pink, not wanted") |
| `vscode_entity` | `#c0caf5` | 81.9 | 22.9 | 284 | 11.11:1 | 17.8 | | 16.9 | body 16.9 | above body lightness; rejected for types 2026-08-09 as flat |

The pink/mauve band (h 340s) is the only open space left in this palette; every
non-pink option trades function distance against keyword distance.
Not measured: the hover-doc inline-code blue `#8ab4d8` (dE00 9.3 from
periwinkle), a different surface that never sits next to code.

**Go declarations: tried on `periwinkle`, back on `lavender` the same day
(2026-11-26, Myo).** Worry: in `type Context interface {` the name sits between
two keywords, and lavender is the same purple family as the keyword violet
(hue 300 vs 310, only 10 degrees). Measured: dE00 15.6 from the keyword, wider
than pairs this palette already lives with side by side (body/separator 10.3,
operator/literal 12.8), and lavender actually separates by LIGHTNESS more than
periwinkle does (18 L\*, luminance ratio 1.77 vs 1.67); periwinkle's edge is
hue (20 degrees). So one value for every interface, declaration and use, Go and
TS. Bold on the declaration was offered (to match bold function declarations)
and declined. Periwinkle for declarations was a separate role for a few
minutes; removed, not parked.

**Scope cut, 2026-11-27 (Myo): Go only.** TypeScript interfaces went back to
the gold type colour, like every other TS type; the vtsls
`@lsp.type.interface` link was removed from `lua/plugins/lsp.lua`. Go
interfaces keep lavender through the gopls hook.

~~Verdict, 2026-11-27: kept for now, provisional~~ (superseded the same day).

**FINAL VERDICT, 2026-11-27: DROPPED. Interfaces use the type colour in every
language** (Myo). The `interface` role, the `@type.interface` group and the
gopls `LspTokenUpdate` hook were removed; the candidates above stay as measured
values only. Why: a source check of popular themes found none that colours an
interface apart from a struct, in Go or TS, at the declaration or at a use:

- VS Code (10 themes): the Go grammar tags every type name, declared or used
  (params, vars, fields, assertions, generics, maps, switch), as
  `entity.name.type.go`, so a theme cannot tell them apart. Ayu's semantic
  `interface`/`struct` colours match token TYPES other servers send; gopls sends
  `type` + an `interface` modifier, which they do not match.
- Neovim (13 themes): tree-sitter tags all Go type names `@type`. Several themes
  colour `@lsp.type.interface` (Gruvbox, Material, Rose Pine), but none defines
  the gopls form `@lsp.typemod.type.interface.go`.
- JetBrains Dracula: every Go interface/struct key, declaration and reference,
  is the same cyan `#8be9fd`. GoLand's own defaults are not public; the shared
  Darcula scheme leaves interface and class names uncoloured.

The original gap report listed this as GoLand parity because GoLand has separate
keys; it did not verify GoLand's defaults colour them differently. Dropping it
also removed the only runtime cost the change carried (the per-token hook).

## boolean

`true` / `false`, painted through `Boolean` in `init.lua`.

**Added 2026-09-08.** Before that the whole chain `@boolean` -> `Boolean` ->
`Constant` resolved to the theme's cyan `#29a298`, byte-identical to `@string`
**and** `@number` — a boolean was indistinguishable from a string.

Modelled on Tokyo Night's `orange` `#ff9e64` (the value the VSCode
`enkia.tokyo-night` theme also uses for booleans) by reproducing its
**relationship**, not its hex — the same invariant used for `LineNr`:

| | bg L\* | body L\* | orange L\* | orange vs body |
| --- | --- | --- | --- | --- |
| Tokyo Night (night) | 10.1 | 81.9 | 74.0 | **−7.9** |
| ours | 4.7 | 76.0 | 68.0 | **−8.0** |

So the equivalent on our brighter body text is L\* 68, not 74. Copying `#ff9e64`
verbatim would sit only 2.1 L\* under body and read hotter than TN intends,
because our background is 5.4 L\* darker (9.35:1 here vs 8.40:1 on TN's own bg).

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `tokyonight_dim` | `#ed8e55` | L\* 68.0, C\* 54.8, h55.5, 7.35:1 on `#171716` | tried first; **blurred into salmon** (dE 20.2, 16° hue) and was replaced. **LIVE again** in `custom-latest` (already in the 2026-09-24 build parked as `custom-v4`): the salmon member is gone, so the objection is too |
| `tokyonight` | `#ff9e64` | L\* 74.0, C\* 54.6, h55.6, 9.35:1 | TN exactly as shipped; only −2.1 L\* under body here |
| `amber` | `#d19c59` | L\* 68.1, C\* 44.1, h73.8, 7.80:1 | selected 2026-09-08 against salmon (dE 27.4 / 34°). Still the base-build value |
| `gold` | `#b5a73b` | L\* 67.9, C\* 55.9, h97.9, 7.75:1 | dE 50.3 / 58° — max clarity, but yellow not orange |

**Why this hue is available at all: dose.** The amber band was closed to
`punctuation` because that role is ~19% of TSX ink and would have put gold back
on screen. Booleans are a fraction of a percent, so rule 3 permits a bright,
saturated mark where a dense role could not have one.

**The one thing to watch.** With `keyword` on copper (hue 58) this lands 2° away
in hue, separated by lightness alone at dE 16.2 — rule 1 broken knowingly. That
pairing is not currently live: on the base violet keyword the two are dE 82 apart
with a 105° hue gap, no warm conflict at all. If copper is ever reinstated for
`keyword`, switch this role to `amber` at the same time.

`@number` was left alone at first. **Closed since:** `init.lua` now sets
`hl.Number = { fg = palette.boolean }`, so numbers share the boolean orange
`#ed8e55` and no longer equal String. The base `Constant` group itself still
keeps the theme's cyan `#29a298`.

## member

Fields and properties (`@variable.member`, `@property`, `@tag.attribute` by
link).

**Reopened and APPLIED 2026-09-08.** `custom-latest` sets `member`, and
`init.lua` paints `@variable.member` again, so a value set there now takes effect.
**Live on 2026-12-10: `member.tokyonitght_cyan_S40` `#77c5b9`** (8.95:1 on
`#171716`), the Tokyo Night cyan at 40% saturation, in every language including
Go (the older Go-only `#73daca` is gone). Read `custom-latest` in `variants.lua`
before trusting this line.

From 2026-08-09 until then the paint line was commented out, which made this role
a **silent no-op**: setting `member` in a build changed nothing, because nothing
read `palette.member`. If a `member` change ever appears to do nothing again,
check that line in `init.lua` first.

It had been turned off because rose was only ever a measurement winner, never
judged on looks, and it did not hold up in huge files (rule 4). Living with the
String collision was preferred at the time.

`@property` is a **different group** and is still on the theme default, a link to
`Identifier`, so it exactly duplicates Function (`#61afef` today, `#359ee9` when
this was written). It covers struct-literal keys, object/dict
keys and JSX attributes (`@tag.attribute` links to it), so a TS `mode: 'x'` still
renders its key in the function colour. It needs a role of its own before being
recoloured, not `palette.member` — the two land on the same line constantly and
would collide. A commented `hl["@property"]` line sits next to the member one.

Guidance if retuning: clear String, and stay **in** the accent band (L\* ~60),
because these symbols appear on nearly every line and a bright value drains its
neighbours. Scores below predate the keyword move to violet, so
re-measure anything that was close to keyword.

| value | hex | numbers | verdict |
| --- | --- | --- | --- |
| `rose` | `#b67faf` | h330, L\* 60.1, C\* 33.6, 6.02:1, worst 21.4 | best score measured here, level with String (60.4) and Function (59.1) rather than above them. Rejected on looks 2026-08-09 |
| `iris` | `#8d8de3` | h295, L\* 62.0, C\* 48.0, worst 20.9 | best non-rose |
| `purple` | `#a17bcc` | h310, L\* 58, worst 20.7 | one step further round |
| `rose_warm` | `#be7ca6` | h340 | — |
| `rose_cool` | `#ac82b7` | h320 | — |
| `mauve` | `#c49ac6` | L\* 68.7 | rejected, above String and Function |
| `violet` | `#9b9fec` | L\* 67.9 | rejected, above the accent band |
| `tokyonight` | `#73daca` | dE 15.7 | rejected, 5° from String cyan (strings were cyan then) |
| `tokyonitght_cyan_S40` | `#77c5b9` | 8.95:1 on `#171716` | **LIVE.** `#73daca` at 40% saturation. Strings are green now, so the old String clash no longer applies |

Non-purple families measured and rejected on collisions: green-teal hits keyword
at h135 (20.8) and String from h150 on (15.9 falling to 10.6); tan hits
punct/tag and keyword from both sides (15.5–17.9).

---

## Coverage and dose findings

These are the measurements that keep getting re-derived. All are **coverage**
problems, and rule 4 applies: retuning a hex cannot change how much of the screen
a colour covers.

### Symbolic operators are not keywords (2026-08-08)

The theme paints `Operator` with green500, the same colour as keywords, which is
what makes the keyword colour feel brighter in some files but not others:

| file | real keywords | symbolic ops | total |
| --- | --- | --- | --- |
| `ai-prompts.lua` | 5.4% | 2.1% | 8.0% |
| `solarized-osaka/init.lua` | 0.2% | 0.5% | 0.7% |

An 11× spread between two Lua files in the same repo with the **same** colour, so
the variation is density, not value. Symbolic operators are 26% of it in the
dense file and 74% in the config-style one, because every `key = value` line in a
Lua table pays for one. Dropping them to neutral cuts the dense file to 5.9% and
the config file to 0.2%: it flattens the difference **between** files rather than
dimming the colour everywhere. `=` is punctuation, not a keyword, so this is also
the more correct reading. `and`, `or`, `not` are the exception and stay on the
keyword colour.

### JSX tags (2026-08-09)

Reference measurement, taken by walking treesitter captures over two regions of
the **same** production file and resolving `@cap.tsx` → `@cap` the way the
highlighter does:

| region | coverage | marks | run length |
| --- | --- | --- | --- |
| logic-heavy (hooks, consts) | 12.5% | 74 | 2.0 ch |
| markup-heavy (nested JSX) | 34.7% | 91 | 4.3 ch |

**Known cost, accepted deliberately:** the punctuation colour reaches 30.2% of
glyphs in markup-heavy TSX against 12.5% in logic-heavy TSX of the same file.
Tags are most of that, because a tag is a **word** where a bracket is one
character. This is a dose problem, not a colour problem. The only lever that works
is moving captures off the list, and the two candidates
(`@variable.parameter`, `@punctuation.bracket`) were measured to be 88% of that
colour in logic-heavy regions, so moving them would strip the files that already
read well.

### `${}` is a mode switch, not a bracket

Deliberately **not** grouped with brackets even though it is brace-shaped: it
marks where a string stops being text and becomes an expression, so it carries
meaning and the "punctuation carrying no meaning worth a hue" rule does not apply.

It also has to survive being read **inside** the string colour, which is the
measurement that settled it (strings were cyan then; green `#9ece6a` now).
Separation from `@string` cyan `#29a298`: copper
46.9, the accent yellow 32.9, the neutral grey only 17.7. It was grouped with the
brackets in the first cut of the 2026-09-05 rebuild and moved out because the
marker was disappearing into the string.

Language-free in practice: Go and Lua emit **zero** of this capture, and it is
0.16% of TSX / 0.24% of TS.

---

## Grammar traps in `init.lua`

Cases where one character or name matches two captures and query order decides
the winner. Each of these is a per-language pin, not a preference.

- **Lua `{` is both `@punctuation.bracket` and `@constructor`.** The same
  character, matched twice, so Lua's `@constructor` is a grammar quirk rather
  than a construct (Go's composite literals are plain `@punctuation.bracket`).
  Without the `@constructor.lua` pin, a build that moves `palette.parameter`
  recolours every `{` `}` in every Lua file. Pointing `@constructor` at the
  **type** colour was tried 2026-08-07, reasoned from TSX, which turned out not
  to use the group. The effect was Lua-only: blue `{` `}` beside copper `[` `]`
  in the same expression. Reverted 2026-08-09.
- **A TSX tag matches both `@tag` and `@tag.builtin`, and query order decides.**
  Measured on real JSX: `Accordion`, `Button`, `If`, `SadFaceSVG` resolve through
  `@tag`, while `div`, `h2` **and** `DragAndDrop` resolve through
  `@tag.builtin`. So splitting the two captures does **not** split "HTML element"
  from "React component": it renders `<DragAndDrop.Droppable>` as two colours
  inside one name. Both captures must therefore carry the same value, and
  `@tag.builtin.*` is listed explicitly rather than inherited so a drift in the
  theme cannot bring the split-colour tag name back. Sending `@tag` to the type
  colour was tried 2026-08-09 and rejected.
- **`@variable.typescript` / `@variable.javascript` have no `.tsx` / `.jsx`
  equivalent** in the theme, so `.tsx`/`.jsx` fell back to base `@variable` while
  `.ts` variables were yellow. Both are linked back to `@variable`.
- **`@keyword.import` and `@keyword.operator` cannot go through `paint`.** Both
  are stored as bare string links whose target is outside the painted lists, so
  skipping them (correct for links like `@keyword.return` → `@keyword`) would
  leave them resolving somewhere wrong. `@keyword.import` → `Include` → `PreProc`
  → red500, a saturated alarm red 31° from the error red, so `import` and Go's
  `package main` read as diagnostics. `@keyword.operator` → `@operator` →
  `Operator`, which goes neutral, taking `and`/`or`/`not` with it.
- **`@module`** links to `Include` → `PreProc` → red500 at 4.01:1, same
  diagnostics problem in every language except Go. **Painted with
  `palette.body` since 2026-11-25** (`#b1bebf`). Before that it was `c.base2`
  (`#ede7d3`), the brightest ink on screen, a cream outlier in Go signatures
  (`*slog.Logger`).
- **`@attribute` fell through to the error red** (fixed 2026-09-08). Decorators
  -- Python's `@dataclass`, and the TS/NestJS/Angular `@Injectable()` family --
  link `@attribute` -> `PreProc` -> `#db302d`, which is byte-identical to
  `DiagnosticError`, `DiagnosticSignError`, `DiagnosticFloatingError`, the error
  undercurl and `ErrorMsg`. So a decorator was painted in the exact colour that
  means "error": measured at 8.9% of a decorated Python class and 12.4% of a
  NestJS-style controller. Now pointed at `palette.punctuation`, because
  `@attribute.builtin` (`@property`, `@staticmethod`) already resolved there via
  `Special` -- before the fix, a builtin and a user-defined decorator on adjacent
  lines rendered in two different colours, one of them the error red. Same defect
  and same fix shape as `@keyword.import` and `@module` above.
- **`@constant.macro` had the identical problem**, via `Define` -> `PreProc`.
  Fixed alongside the named-constant change and pointed at `palette.boolean`.
- **Object keys were two colours depending on quoting** (fixed 2026-09-08). The
  base ecma queries file a BARE key as `@variable.member` and a QUOTED key as
  `@string`, so `{ Cash: 1, 'Credit Card': 2 }` rendered its two keys in salmon
  and cyan for no reason but the quotes. The same split exists in Lua
  (`@property` vs `@string`) and Terraform (`@variable.member` vs `@string`);
  YAML is the only language that was already consistent.

  It **cannot** be fixed with a highlight override, because the grammar gives an
  object key and a member *access* the same capture name. So
  `after/queries/{typescript,tsx,javascript,lua,terraform,go}/highlights.scm`
  re-capture the key position as `@variable.member.key`. `init.lua` linked it
  to `@string` when this was written; **today it links to `@variable.member`**
  (`hl["@variable.member.key"]`, since 2026-09-24), with per-language
  exceptions in `init.lua`: Go keys painted the member cyan directly, and
  Terraform/HCL keys linked to `@property`. Member access (`obj.attr`, `var.environment`,
  `aws_s3_bucket.artifacts.arn`, `t.field`) keeps `@variable.member` and stays on
  the member colour — verified per language.

  Two mechanics worth remembering: a capture on a **wrapper** node does not
  override a deeper one (Terraform's `object_elem key:` had to be captured at the
  `identifier` / `string_lit` leaf), and an **unknown node name makes the whole
  query file error out**, not just that pattern — which is why the javascript
  file has no `property_signature` rule (TypeScript-only node).

  Keys were first linked to `@string` so a key sat with the value it introduces.
  The live choice since 2026-09-24 is `{ link = "@variable.member" }`, which puts
  keys on the member colour and keeps key and value distinct. Trap: giving
  `member` its own colour moves every object key with it (the 2026-09-08 salmon
  flood).

  Python and Go were left alone deliberately: there the quoted form is a genuine
  string literal used as a key (`d = {'a': 1}`, `map[string]int{"a": 1}`) rather
  than a quoted identifier, so it is a different case.
- **Markdown is prose, not a programming language**, so it keeps the theme's own
  colours. Deliberately left out of every painted list: `@markup.list`,
  `@markup.link`, `@markup.list.checked`, `@punctuation.special.markdown`,
  `@markup.list.markdown`, `markdownLinkText`, `markdownHeadingDelimiter`,
  `mkdCodeStart`/`End`, `htmlH2`. Headings are the one exception, below.
- **Native CSS keeps its grammar limitations.** Function names and their outer
  parentheses share one group; Dockerfile JSON-form command arrays still fall
  back to body text. Neither calls for retuning the core palette, and no parser
  or runtime hooks were added. Explicit links survive `css.vim`'s later
  `hi def link` without buffer hooks; `cssFunction`/`cssMathGroup` supply the
  colour of otherwise-uncaptured calc operators while their nested numbers,
  strings and function names keep their own groups.

---

## UI highlights set in `init.lua`

### Background: one value, one legitimate `on_colors`

Background from `lua/config/ui.lua` (`#171716` since 2026-11-09). The theme was
**opaque** from 2026-09-04 and is **transparent again since 2026-11-13**
(`TRANSPARENT = not vim.g.neovide`, so Neovide stays opaque). The `on_colors`
assignments below still matter under transparency: floats, sidebars and popups
keep painting their own background.

Since 2026-10-29 `on_colors` also re-points the dark ramp at the background
(`base04` = `surface.panel`, `base03` = `surface.raised`, `base02` =
`surface.selection`) and then re-derives `bg_popup` and `bg_highlight`, because
the theme derives those two before the hook runs.
`on_colors` is banned for the syntax ramp but correct for the background: the ban
is about names shared with the UI (`green500`, `orange500`, `blue500`,
`cyan500`), where a syntax choice silently repaints git signs and diagnostics.
Repainting the UI is the entire point of the background assignment, so the
propagation that makes the ramp dangerous is what makes this correct.

Measured non-syntax consumers of the ramp, which is how the keyword colour turned
git-added markers yellow on 2026-08-08:

| name | reaches |
| --- | --- |
| `green500` | GitSignsAdd, diffAdded, MiniDiffSignAdd, NeoTreeGitAdded, NvimTreeGitNew, GitGutterAdd, NeogitDiffAdd, neotest |
| `orange500` | dashboard, snacks, indent-blankline, rainbow delimiters |
| `blue500` | neogit, neotest, semantic_tokens, editor |
| `cyan500` | DiagnosticHint (`colors.hint` is an alias), Question, healthSuccess, MiniStatuslineModeOther, blink/cmp, lspsaga |

Why all of `bg`, `bg_float`, `bg_sidebar` and not just `bg`: the theme spreads
four other backgrounds around it and each shows up as a panel that does not match
the editor. `bg_float` reaches `NormalFloat`, `FloatBorder`, `FloatTitle`, i.e.
the oil browser, snacks pickers and explorer sidebar, blink-cmp's docs window and
the lazy.nvim UI. `bg_sidebar` reaches `NormalSB`, the `sidebars` filetypes
(`qf`, `help`).

`on_colors` runs **last** in the theme's colour setup
(`solarized-osaka/colors.lua` calls it after every derived value), so these
assignments are not overwritten and nothing needs recomputing. Lualine is
unaffected: it carries its own theme rather than reading `StatusLine`.

### WinBar

The theme links `WinBar` → `StatusLine`, whose background is `base03` (`#002c38`),
so it reads as a lighter strip against `Normal`. It is a real visible row in two
places: the global 1-row winbar from `options.lua`, and the padding row under
oil's path label. Linking to `Normal`/`NormalNC` makes the row take whatever
background the window already has, which is the point of a blank winbar. The
statusline itself is untouched.

### LineNr

The theme points `LineNr` at `yellow700` (`#664c00`), a dark but **saturated**
warm amber. Chroma is the problem, not lightness:

| group | value | L\* | C\* | hue | dL\* over bg | contrast |
| --- | --- | --- | --- | --- | --- | --- |
| solarized `LineNr` | `#664c00` | 34.0 | 42.9 | 84 | 28.8 | 2.33:1 |
| tokyonight `LineNr` | `#3b4261` | 28.6 | 20.1 | 287 | 18.5 | 1.74:1 |

Chroma is more than double tokyonight's, and h84 sat in the same warm family as
the syntax accents (the keyword was yellow at h98 when this was written; it is
violet now, but punctuation is warm, so the collision argument still holds). The
gutter read as **content competing with code** rather than as chrome, which is
what makes relative-jump numbers tiring to scan.

**Live today: `#5b5a56`**, a warm grey in the same family as the comment colour
(2.60:1 on `#171716`). Its stop rule is the gap to `comment`; `#575652` is the
fallback one step down. History: `#2d3f43` -> `#3d555b` on 2026-09-23 on the
teal background, then `#5b5a56` on 2026-11-08 to match the warm `#131312`
background and the `neutral` comment. (The stop rule was set against `neutral`
`#7d7b77`; comments are on `dimmer` `#5f767d` again since 2026-12-10, so the
gutter-to-comment gap is smaller now. Re-measure before lifting the gutter.)
The paragraphs below are the original teal-background reasoning; the rule
(low chroma, match the relationship, not the hex) still holds.

`#2d3f43` is a low-chroma cool grey on the background's own hue, and it reproduces
tokyonight's **relationship** rather than its absolute value, which is the right
invariant when the two backgrounds differ (L\* 5.2 here vs 10.1 there):
L\* 25.3, C\* 7.7, dL\* 20.1, 1.71:1 against tokyonight's dL\* 18.5, 1.74:1.

If it is ever too dim, `#33474b` is the one step up (dL\* 23.5, 1.92:1). **Do not
go back toward a saturated hue to make it visible**: raise lightness, keep C\*
under about 10. All three groups (`LineNr`, `LineNrAbove`, `LineNrBelow`) carry
explicit values in the theme rather than links, so all three have to be set.

### LSP documentation surface

Hover, signature help, diagnostic floats, mouse hover, blink's doc popup.

The original problem: `bg_float` was `base04`, byte-identical to `bg`, so a float
was the same colour as the editor and only differed by being opaque. Under the old
`transparent = true` it was worse: `Normal` bg was `NONE`, so the editor showed
Ghostty's `#031219` blended with the wallpaper, landing anywhere from L\* 4.1 to
L\* 12.9, with the float's L\* 5.2 sitting **inside** that band.

A raised `base03` panel (L\* 15.94) was tried 2026-08-07 and rejected on looks: it
read as a lighter box pasted over the editor. Separation now comes entirely from
the border and a brighter foreground. **Do not reach for a darker bg to
compensate**: bg is already L\* 5.15 and the darkest usable step is −2.5 L\*,
below the perceptual threshold.

Deliberately **not** applied to `NormalFloat`: `SnacksPickerBorder` and
`SnacksPickerPreviewTitle` read `c.bg_float` and the picker body falls back to
`NormalFloat`, so touching it repaints the picker. These groups are reached only
by doc floats, via `winhighlight` in `config/keymaps.lua`.

`LspDocFloat`'s `fg` paints the **description prose** and essentially nothing
else, which is why it is worth a value of its own. Measured 2026-08-09 by dumping
the top treesitter capture of every cell in a real vtsls hover: markdown paragraph
text resolves to `@spell` and `*@param*` tags to `@markup.italic`, both
attribute-only, so the prose falls through to `Normal`. Everything else already
carries a colour: the fenced signature gets injected captures, inline chips get
`LspDocInlineCode`, links get `@markup.link`.

It was `base1` (`#adb7b7`, L\* 73.7, 9.19:1) until 2026-08-09, which made the
description the **brightest** text in the popup, above the signature it describes
(`@variable` L\* 69.0, `@function.call` L\* 59.1) and above the editor's own body
text. VSCode runs that hierarchy the other way round, and the inversion is what
made hover docs read as a wall of text. `c.fg` (`#839395`, L\* 59.8, 5.90:1) drops
the prose 13.9 L\* below the signature's identifiers and still clears AA.

**Live today: `body.base0` `#9eabac`** (7.58:1 on `#171716`,
`hl.LspDocFloat` in `init.lua`). The 2026-09-22 step below was the one before
it; the date of the move to `base0` is not recorded. Note the code comment above
`hl.LspDocFloat` still argues against `base0`, so it is stale too.

**RAISED 2026-09-22 to `body.faded` (`#919e9f`, L\* 64.1, 7.01:1).** `c.fg` is the
theme's UPSTREAM body value, and this config repaints `Normal` from `palette.body`
(`#a0b6b8`), so the doc surface had silently drifted 12.7 L\* below the editor's
own text. Two measurements decided it:

- `c.fg` sat **dE00 1.3** from the operator grey `#7f9195`, which appears in the
  same popup (2.1% of the ink, inside the fenced signature). That is below the
  just-noticeable threshold: prose and operators were not similar, they were the
  same colour. `faded` clears it at 5.0.
- Separation from `Comment` went 11.6 -> 15.5, out of the band where prose starts
  reading as a comment.

Scored against a measured glyph census of a live vtsls/lua_ls hover (1015 inked
glyphs inside the float, prose 71.0%, inline code 12.7%, String 5.4%), weighting
each neighbour by its dose:

| prose | contrast | worst neighbour | composite |
| --- | --- | --- | --- |
| `#839395` (was) | 6.06:1 | Operator, dE00 1.3 | 49.9 |
| `#919e9f` (now) | 7.01:1 | Operator, dE00 5.0 | 74.9 |
| `#93a3a6` | 7.41:1 | `@variable`, dE00 5.7 | 78.3 |
| `#9eabac` base0 | 8.19:1 | `@variable`, dE00 4.1 | 70.5 |

Composite is contrast scored against AAA 7:1 plus worst-neighbour dE00 scored
against 10, 50/50 — a ranking aid, not a standard. Note `base0` scores WORSE
despite the best contrast, because it closes on `@variable` in the code block:
**more contrast is not automatically more readable on this surface.** `#93a3a6`
is the best of the four and holds the old chroma rather than trading it for
lightness; it was left on the table because `faded` already existed as a rung.

**Do not go dimmer.** The next ramp step, `base00` (`#637981`), is 4.11:1 (under
AA) and sits only 5 L\* off the comment colour. There is exactly one usable value
below, so dimming is not a knob to tune.

Border and title need **different weights**, which is the whole point. (Live
today: `LspDocBorder` links to `FloatBorder`, which is the neutral `base02`
`#333332` like every other ring, since 2026-10-29. The `yellow700` and
`cyan700`/`cyan900` borders below are history.)

- **border** is chrome, so it wants to be barely there. `yellow700` sits at
  2.33:1 against the float, in the same register as `BlinkCmpMenuBorder`'s
  `base02` (1.43:1). A syntax accent was tried first at ~7:1 and read as a heavy
  box. Deliberately not `palette.type`: the border used to follow it, so every
  retune of the syntax type colour silently moved this chrome with it.
- **title** is actual text, so it needs contrast, which is why it follows
  `palette.keyword` rather than the border's amber. When written, the keyword was
  yellow so title and border shared a hue family; the keyword moved to violet on
  2026-08-10 and the title followed automatically. Left alone deliberately: it
  still reads fine, and the alternative is hardcoding a hex that stops tracking
  the palette.

(Live today: there is no `LspDocInlineCode` group any more. `init.lua` paints
`@markup.raw.markdown_inline` itself, `#8ab4d8` with `bg = NONE`, for every
inline code span, and `RenderMarkdownCodeInline` links to it. The paragraph
below describes the older, hover-only version.)

`LspDocInlineCode` (`#8ab4d8`, `bg = NONE`) is the inline code spans inside a
hover doc, the `"nil"` / `"number"` chips in a Lua signature. The theme paints
`@markup.raw.markdown_inline` yellow on a dark-green fill (`#b28500` on
`#2c3300`), a row of amber boxes in a float that has no other background. This is
the same colour CodeCompanion uses for the same job
(`CodeCompanionInlineCode`), so inline code reads identically whether it comes
from the chat or an LSP doc; `bg = NONE` matches that too, making the chip
coloured text rather than a filled box. Scoped via `winhighlight` in
`config/keymaps.lua` rather than globally, because that capture is also every
inline span in a real `.md` file, and markdown keeps the theme's colours.

### Completion menu

Uses `c.bg_popup`, **not** `c.bg_float`, for the whole family (`Pmenu`,
`BlinkCmpMenu`, `BlinkCmpDoc` and their borders). Both were `base04` until
2026-09-04, when `on_colors` repointed `bg_float` at the shared editor background,
silently dragging the completion menu with it and leaving it with no panel of its
own: measured, the menu interior and the code beside it were both `#031216`, so
only the selected-row band separated them. `bg_popup` is still `base04`, and it
is the semantically right key. These are popups, not floats. (Was `#001419` on
the teal background. Since 2026-10-29 `on_colors` sets `base04 =
surface.panel`, `lift(bg, 0.03)`, and `bg_popup = c.base04`, so the menu panel is
`#1e1e1d` on `#171716`.)

### Markdown headings

The theme links the **generic** `@markup.heading` to `Title` (orange500), and
`Title` is shared by help files, pickers and `:set all` output. Overriding the
markdown-specific `@markup.heading.{1..6}.markdown` recolours `.md` titles
without touching `Title` or any other filetype. render-markdown leaves heading fg
to treesitter (`foregrounds = {}`), so this is what paints them.

### Cursor line

**OFF (`bg = NONE`).** It was tried on 2026-09-08, judged "not bad", parked,
turned on at `#032732` on 2026-09-23 and turned back off the same day: months of
reading without a band had set the expectation (taste, not numbers). The
`cursorline` **option** is always on, so the highlight is the whole switch; the
commented `#032732` line in `init.lua` brings it back. The numbers below were
measured on the teal background `#001014` and need re-measuring on `#171716`
before reuse.

`OilCursorLine` (`#063540`) and the outline panel's `CursorLine → Visual` remap
stay: a LIST wants a heavier row marker than a text buffer, where the band has to
sit under code without dimming it.

**The theme's own default is NOT used, and that is the finding.** Upstream ships
`CursorLine = { bg = c.base03 }` = `#002c38`. Re-measured 2026-09-23 against the
**retuned** palette and the real background `#001014` (the table below was taken
on the dead salmon build, against a different bg), it is one rung too light:

| band | L\* | dL\* over bg | band/bg | worst accent | verdict |
| --- | --- | --- | --- | --- | --- |
| `#032732` | 13.8 | +10.0 | 1.236:1 | violet `#a17bcc` 4.64:1 | the value to use if it comes back, AA-safe |
| `#002839` | 14.5 | +10.7 | 1.257:1 | violet 4.57:1 | last AA-safe rung |
| `#002c38` | 15.9 | +12.1 | 1.307:1 | violet 4.39:1 | theme default — **sub-AA** |
| `#063540` | 19.9 | +16.1 | 1.467:1 | violet 3.91:1 | oil's list band |

At the theme default the violet keyword lands at 4.39:1 and the operator grey at
4.51:1 — keywords fall under AA on the one line you are reading. The worst accent
is now the **violet keyword**, not salmon: salmon is gone from the build.
Comments unavoidably dip (4.03:1 → 3.26:1); every cursorline does that.

Synthesised on the background's own hue rather than taken from the theme's ramp,
and bounded from both sides:

- **Floor** — it has to be seen. dL\* +9.11 over `bg`, band/bg ratio 1.213:1,
  which reproduces tokyonight's own cursorline relationship (+9.2 dL\*, 1.27:1).
  Same "match the relationship, not the hex" invariant as `LineNr`.
- **Ceiling** — it must not push text under AA on the cursor row. The dimmest
  accents bind: at this value salmon is 4.63:1 and violet 4.66:1.

**The table below is the ORIGINAL 2026-09-08 measurement**, kept for the method,
not for its numbers: it was taken on the salmon build against the older
background, so its ratios are ~0.01–0.02 off the live ones above. Where the two
disagree, the table above wins.

| band | L\* | band/bg | worst accent | note |
| --- | --- | --- | --- | --- |
| `#032732` | 13.8 | 1.213:1 | 4.63:1 | the parked value, AA-safe |
| `#002839` | 14.5 | 1.234:1 | 4.55:1 | last AA-safe rung |
| `#002c38` | 15.9 | 1.283:1 | 4.38:1 | theme `base03` — **sub-AA** |
| `#063540` | 19.9 | 1.441:1 | 3.90:1 | oil's popup band |

"worst accent" is salmon; violet tracks it within 0.03. Comments unavoidably dip
(3.48:1 → 2.87:1) — every cursorline does that.

**More chroma is not an option here.** sRGB's gamut narrows to a point at black,
so at this lightness C\* is already at the ceiling on this hue: every attempt to
raise it clipped and came back as extra *lightness*. Same geometry as the hard
floor documented in `lua/config/ui.lua`. Lightness is the only axis.

### Reference highlight (word under cursor)

**LIVE at `#262b33` since 2026-11-23** (switched back from `#24282f` the same day; `surface.reference` in
`lua/config/ui.lua`), used by `LspReferenceText`, `LspReferenceRead` and
`LspReferenceWrite`. It paints the other uses of the symbol under the cursor
(snacks words, LSP `documentHighlight`). The goal is a cue, not noise: the word
keeps its own syntax colour and only gets a soft band behind it, which is what
VS Code (translucent grey) and JetBrains (dark low-chroma tints) both do.

Measured against the live bg `#171716` with `scripts/palette/palette.py`
(dE2000, WCAG). "screen" is the band sampled from real Ghostty screenshots
(transparent nvim, 90% opacity), against the sampled bg `#171815`.

| band | dE vs bg | C\* | hue | body | red param | violet keyword | screen | verdict |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `#541131` | 24.5 | 33.5 | 355 | 7.32 | 4.38 | 4.14 | `#5d0833`, dE 28.1 | theme default. Saturated wine: reads as an error, same hue family as red parameters |
| `#3a3a38` | 11.1 | 1.3 | 110 | 5.96 | 3.57 | 3.38 | | VS Code-like grey. Too loud, text loses most contrast |
| `#344134` | 15.9 | 10.4 | 143 | 5.63 | 3.37 | 3.19 | | Darcula-like green. Loudest of the quiet set |
| `#2f2f2d` | 7.6 | 1.4 | 110 | 7.02 | 4.20 | 3.97 | | neutral grey. dE 1.6 from the explorer's active-file row `#312f2b`: reads as the same mark |
| `#25333a` | 11.1 | 7.3 | 239 | 6.81 | 4.07 | 3.86 | | teal-slate. Drifts toward the member cyan |
| `#2b313a` | 10.3 | 6.6 | 269 | 6.85 | 4.10 | 3.88 | | tried as a separate WRITE step: only dE 2.0 from `#262b33`, invisible |
| **`#262b33`** | 8.6 | 5.9 | 270 | 7.45 | 4.45 | 4.22 | `#252a34`, dE 10.3 | **live.** Clearest single word. Was the first value, then replaced by `#24282f`, then chosen again. A screen full of matches is noisier |
| `#24282f` | 7.5 | 5.2 | 271 | 7.74 | 4.63 | 4.38 | `#212930`, dE 8.1 to 8.9 | previous live value (same day). Quieter with many matches; red parameters pass AA. Step back down to this if matches feel noisy |
| `#22262d` | 7.1 | 5.2 | 271 | 7.94 | 4.75 | 4.50 | | measured only. dE 0.6 from live: not a real step |
| `#20242a` | 6.3 | 4.6 | 268 | 8.16 | 4.88 | 4.62 | | measured only. Starts to disappear |

For scale, on the same screen: status line dE 3.1, explorer active row 7.8,
`list_cursor` 15.6. The `#262b33` band (dE 8.6) sits just above the active row, so it is
clearly visible but always weaker than a selected row.

Rules this table settled:

- **One LIGHTNESS for read and write.** A visible write step needs a brighter band,
  and write spots are often parameters (`membership =>`), which would drop under
  AA. A step small enough to keep AA (`#2b313a`) is too small to see.
  **Tried 2026-11-26 on the other axis, and dropped by preference:** a write band
  differing by HUE at the same L\* (`#352822`, warm, L\* 17.4 C\* 8 h51), the
  way JetBrains tints write usages. Every syntax role kept exactly its contrast
  (red parameter 4.45:1), dE00 12.2 from the read band. Checked on screen: it
  worked and read well, but one colour for both was preferred. It is the value
  to use if a write cue is ever wanted.
- **Cool slate, not indigo.** `#262b33` is about dE 15 from `Visual` (`#24275a`), so a
  matched word never looks like a selection. Same hue family as `list_cursor`,
  which already means "cursor is here".
- **The violet keyword under AA does not matter here.** The band lands on
  identifiers, never on keywords.

**The final pick was between two good values, and it is a trade-off, not a
winner.** Both were tested on screen in `ClassAddBookingDrawer.tsx`:

| | `#262b33` (live) | `#24282f` |
| --- | --- | --- |
| pro | clearest single match (screen dE 10.3) | quiet when 20+ matches fill the screen |
| pro | | every text colour reads better on it; red parameters pass AA (4.63:1) |
| con | noisy when many matches are on screen at once | a single match is fainter (screen dE 8.1 to 8.9) |
| con | red parameters only just reach AA (4.45:1 authored) | |

History on 2026-11-23: `#24282f` was chosen first because matches usually come
in groups (an object built from one variable, a long callback). After a trial,
Myo went back to `#262b33` for READABILITY: the band stands out a little more
from the background (dE 8.6 vs 7.5), so the matches are easier to find. The cost
is slightly lower text contrast on the band (body 7.45:1 vs 7.74:1). If many matches feel
noisy again, `#24282f` is the step back down; there is no useful value between
them.

### Named constants

`@constant` (SCREAMING_SNAKE names like `EMPTY_GUID`) shared the theme's
`Constant` cyan with `@string` **and** `@number` — all three dE2000 0.0, so an
imported constant was the same colour as a string literal. Pointed at the
`boolean` value on 2026-09-08: a named constant and a boolean are the same class
of thing, and Tokyo Night groups them together.

Set on the **captures**, not on the `Constant` base group, and the difference is
load-bearing: **`Number` links to `Constant`**, so assigning the base group would
silently recolour every numeric literal. That may be wanted — Tokyo Night does
exactly that, and it would close the `@number` == `@string` duplicate — but it is
a separate decision. The one-liner is `hl.Number = { fg = palette.boolean }`.

Measured cost of taking it: amber goes from 8.3% → 21.7% of a numeric TS file and
2.7% → 16.2% of a Helm values file, with avg run dropping to 2.7–3.4 (fragmented).
Amber was chosen bright *because* it was rare, so that is the trade. A quieter
relative such as `#c2a079` (same hue, C\* 26, dE 7.0 from amber) would carry the
dose better if numbers ever do move.

`@constant.macro` is included because it is a constant and because its default was
a defect: it linked to `Define` → `#db302d`, byte-identical to `DiagnosticError`.

`@constant.builtin` is deliberately **not** included — it carries `nil`, `None`,
`null`, `undefined` and follows `Special` (the punctuation accent) on purpose.

### grug-far

- `GrugFarResultsMatch` defaults to linking `DiffText`, which in this theme is a
  near-black green band (`green900`), so the match looks faded. Overridden with a
  vivid bg and dark fg. Cyan deliberately, so it never reads like a vim `/`
  search hit: `Search` is yellow (`#b28500`), `IncSearch` is white on the
  theme's orange500 (`#c94c16`).
- `GrugFarResultsStats` ("N matches in M files") defaults to linking `Comment`,
  which is dim against the panel, so the total is hard to read. Forced to the
  theme's lightest fg.

### Open item: snacks picker match

Still open on 2026-12-10 (`SnacksPickerMatch` links to `DiffText`, set from
`set_snacks_hl()` in `lua/plugins/snacks.lua`).

Setting `hl.SnacksPickerMatch` in `on_highlights` does **not** take effect:
something re-applies it to `DiffText` after `on_highlights` runs (snacks
registers picker hl groups lazily on its own `ColorScheme` hook). Needs setting
via a late `ColorScheme` autocmd or in the snacks plugin spec instead. Scope:
snacks picker only.

---

### Explorer sticky folders band (chosen 2026-11-23: `surface.sticky`, `#232322`)

Background for the pinned folder rows at the top of the `<leader>r` explorer
(`SnacksExplorerSticky`, `lua/config/explorer-sticky.lua`). Reference is VS Code's
sticky scroll, measured from a real screenshot: band `#1c2227` on list `#131519`
is **+6.1 L\*, dE00 4.4**, with a 1px shadow line `#35363d` under it.

Candidates are `lift(bg, a)` on `#171716`, scored by `scripts/palette/palette.py`:

| a | value | dL\* | dE00 bg | dE00 active-file `#312f2b` | dE00 cursor `#383c4a` | names `#adb7b7` | tree guide on band |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0.03 | `#1e1e1d` | 3.5 | 2.2 | 5.8 | 13.0 | 8.13:1 | 1.68:1 |
| 0.04 | `#20201f` | 4.5 | 2.8 | 5.2 | 12.6 | 7.95:1 | 1.65:1 |
| **0.05** | **`#232322`** | **6.0** | **3.8** | **4.4** | **11.9** | **7.67:1** | **1.59:1** |
| 0.06 | `#252524` | 6.9 | 4.4 | 3.9 | 11.5 | 7.48:1 | 1.55:1 |
| 0.07 | `#272726` | 7.9 | 5.0 | 3.4 | 11.1 | 7.29:1 | 1.51:1 |
| 0.09 | `#2c2c2b` | 10.3 | 6.6 | 2.3 | 10.1 | 6.81:1 | 1.41:1 |

Chosen: **0.05** (`surface.sticky` in `lua/config/ui.lua`), the same lightness
step as VS Code (+6.0 vs +6.1 L\*) while staying 4.4 dE00 from the active-file
band. 0.06 matches VS Code's dE00 exactly but drops to 3.9 from the active-file
band; 0.09 (`surface.raised`) is 2.3 from it, too close.

Checked on screen (Ghostty, 90% opacity, screenshot 2026-11-23): the band emits
`#232323` over the list's `#181916`, **+5.2 L\*, dE00 4.1** (VS Code 4.4), and
file names `#aaaeac` read **7.00:1** on it (7.87:1 on the plain list). The bottom
edge fades over about 2px with no seam. Authored vs emitted band: dE00 0.8.

Other values measured from the same two screenshots (emitted pixels, not
authored hex):

| what | VS Code | nvim |
| --- | --- | --- |
| file name | `#aaaeb4` | `#aaaeac` (authored `#adb7b7`), dE00 4.4 apart |
| folder name | `#cfc0a8`, the git "modified" colour, not a folder colour | same grey as files |
| folder icon | per-folder Material icons (`src` green, `class` red, ...) | one blue `#02affb` |
| tree lines | none shown | `#333431` (authored `surface.guide` `#434342`) |

## Builds (`variants.lua`)

| build | what it is |
| --- | --- |
| `solarized-osaka-custom-latest` | the selection we run, **default** |
| `solarized-osaka-custom-v1` | the copper build `custom-latest` replaced (2026-08-11 → 09-05) |
| `solarized-osaka-custom-v2` | `custom-v1` on the warm keyword (yellow) |
| `solarized-osaka-custom-v3` | `custom-v1` on the softer terracotta punctuation |
| `solarized-osaka-custom-v4` | `custom-latest` as it stood at the end of the 2026-09-24 session (green strings, parked) |
| `solarized-osaka-original` | upstream craftzdog, nothing of ours applied |

`custom-swap` .. `custom-swap-6` also exist in `variants.lua`: A/B builds from
2026-09-24, derived from `custom-v4`. They have no file in `colors/`, so
`:colorscheme` cannot reach them until one is added.

**`custom-latest` is a moving name and the numbered ones are not.** It always
means "whatever we run today", so `config.lua` never has to be repointed and
muscle memory never goes stale. The numbered builds are frozen snapshots of what
it used to be, newest first.

**When `custom-latest` is superseded:** give its current values the next number
(e.g. `custom-v4`) with the reasoning that justified them, **then** move the new
values into the palette. Never edit a numbered build. The whole value of one is
that it still renders what it rendered on the day it was named.

The point of `original` is a reference build to diff against, and it is a precise
thing: `original` is exactly "the same theme with our `on_highlights` switched
off", and any syntax difference between it and `custom-latest` is one we
introduced. It does **not** undo the plugin-spec options: `transparent`
(`TRANSPARENT`) and `on_colors` (background and dark ramp) stay applied, so
`original` shows upstream syntax on our background, not stock upstream. It is deliberately not a full
`config.setup({})`, which would also throw away anything the plugin spec sets for
non-syntax reasons, making a visible difference ambiguous between ours and a
side effect of the reset.

Costs nothing at startup: nothing in `variants.lua` is read until `:colorscheme`
names a build, because the only entry points are the one-line files in `colors/`.

### How a build works

Two kinds of override, applied the same way: swap, rebuild, swap back.

- **`palette`** swaps a role value in `palette.lua`. `on_highlights` is a closure
  that reads the palette when it **runs**, and `require` hands every caller the
  same cached table, so a build does not re-paint a list of highlight groups.
  Every group using the role follows automatically, including ones added later,
  so there is no group list to drift out of sync with the theme.
- **`config`** swaps an entry in the plugin's own resolved options. Only
  `original` uses it, to disable `on_highlights`. `options` is **reassigned**
  rather than mutated because the plugin's own `extend()` reassigns it too, and
  every consumer reads it through `require("solarized-osaka.config").options` at
  call time.

Restoring afterwards is load-bearing in both cases: the tables are shared, so
leaving one mutated would make a later `:colorscheme solarized-osaka` silently
keep this build's colours.

### Adding a build

1. Add an entry to `builds`. Any role in the palette works, not just `keyword`,
   and a build may change several at once.
2. Create `colors/solarized-osaka-<name>.lua` containing one line:
   `require("colorschemes.solarized-osaka.variants").load("<name>")`

Builds are for values worth **living with**, not for comparing candidates. A
candidate belongs in the palette's variant tables with its numbers; it only earns
a build once you would actually switch to it. The 2026-09-05 rebuild broke that
rule on purpose (ten builds existed at once so they could be compared in real
files) and then collapsed back to the winner. Do that again the same way: many
builds while deciding, none afterwards.

### `vim.g.colors_name` stays `"solarized-osaka"`

Deliberate. Do not "fix" it to the build name.

It is not a label, it is the key plugins look themselves up by. lualine resolves
`lualine/themes/<colors_name>` and the theme ships exactly one, so naming this
`solarized-osaka-custom-v1` orphans that lookup and lualine silently falls back to
its auto theme: a visibly duller statusline, with no error. Anything else keyed
the same way breaks the same way.

So build names are **entry points, not identities**: they are what you type, not
what the editor calls itself afterwards. A build only ever changes syntax colour,
so it **is** solarized-osaka as far as the rest of the editor is concerned.
Verified by diffing all 629 highlight groups across `custom-v1` and `custom-v2`:
only the keyword groups differ.

The trade is that `:colorscheme` reports the base name, and a plugin that reloads
via `:colorscheme <g:colors_name>` drops back to `custom-v1`. That is the safe
direction to fail, and the reason bare `solarized-osaka` must keep meaning
`custom-v1` rather than being repointed at `original`.

---

## Silent-failure traps in these files

Also listed in [`silent-failure-surfaces.md`](silent-failure-surfaces.md), and
marked in code with `-- WARN: SILENT FAILURE`.

- **`transparent` must be set explicitly.** The plugin defaults it to `true`, so
  deleting or commenting the line re-enables transparency rather than disabling
  it. Today it is `transparent = TRANSPARENT` (`not vim.g.neovide`).
- **`bg_popup` in `on_colors` is not the key it looks like.** The theme writes
  `Pmenu` from `c.base02` directly, so overriding `bg_popup` alone does not move
  the native menu. It must stay EQUAL to `base04`: since 2026-10-29 `on_colors`
  re-points `base04` and then sets `c.bg_popup = c.base04`, because the theme
  derived `bg_popup` from the old `base04` before the hook ran. The
  completion-menu family in `on_highlights` reads `bg_popup` so the menu keeps
  its own panel.
- **`bg_statusline` in `on_colors` is a no-op.** It looks like the key for the
  statusline and winbar and is not: the theme writes `StatusLine = { bg =
  c.base03 }` directly and links `WinBar` to it, so overriding it changes nothing
  visible. Measured: `WinBar` stayed `#002c38`.
- **A build role must be `false`, never `nil`.** `nil` is not a value in a Lua
  table, it is the absence of the key, so `variants.load` iterates with `pairs`,
  never sees it, and the override silently does not happen. The build renders as
  if the line were not there. Applies to every role whose "off" value is
  `false` (`delimiter`, `body`, `bracket`, `separator`, `comment`,
  `func_declaration`, `func_call`, `string`, `escape`, `import`, `field`, `go`).
  Verified for the first three.
  (The related leak, a build's colour surviving into the next `:colorscheme`
  because `pairs` skipped a nil while restoring, is closed for these roles only
  because their defaults are real values rather than `nil`. Keep it that way.)
- **A duplicate role key in the palette's `return` block is not an error.** The
  last assignment wins and the earlier line becomes a lie that reordering would
  activate. It happened on 2026-09-06 with `delimiter`. After editing a role,
  check it appears once:
  `grep -c "^  delimiter = " lua/colorschemes/solarized-osaka/palette.lua`
- **`paint` values are heterogeneous.** A group may hold a highlight table **or**
  a bare string, which is the theme's shorthand for a link (`@keyword.return` is
  the string `"@keyword"`). Merging into a string throws, and a link needs no
  help since its target is in the same list. `paint` also merges `fg` rather than
  assigning a bare table, to preserve italic on keywords, bold on markdown
  delimiters, underline on links, and the background on markdown code.

### Todo-comment tags (chosen 2026-11-27: `todo_tag.royal`, `#5a7fe0`)

Rule: no tag colour may sit on the function blue. Before, personal `todo` used
`DiagnosticInfo` `#268bd3` (dE00 11.5 from function `#61afef`), and `PERF`,
`REFACTOR` and `TEST` used `Identifier`, which IS the function blue.

Measured against the LIVE groups, on the emitted background `#141514`:

| tags | value | contrast | nearest (dE00) |
| --- | --- | --- | --- |
| `todo`, `TODO` | royal `#5a7fe0` (`todo_tag.royal`) | 4.84:1 | function 15.9, keyword 17.0 |
| `PERF`, `REFACTOR`, `TEST` | rose `#e197a3` (`member.rose_soft`) | 7.98:1 | parameter 11.7 |
| `NOTE` | theme hint teal `#29a298` | | kept by choice |

Rejected: sage `#8bcb8a` (dE00 7.9 from the green string, blended into JSX class
names). Fallback: periwinkle `#9aa5f0` (7.86:1, function 14.0, keyword 15.0).
Every candidate with its numbers: [`todo-comment-colours.md`](todo-comment-colours.md).
