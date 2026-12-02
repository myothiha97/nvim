"""blink.cmp completion scenarios (Go, TS, TSX), typed like a human in the real TUI.

What it checks: the auto-popup while typing, which items survive a typo, what ranks
first (LSP symbol vs custom snippet vs keyword), snippets after a `.`, and that <CR>
accepts the selected item. Each case records blink's top 10 (label, source, kind,
score), so a failure shows *why* the list looked the way it did.

Expectations are what JetBrains/VS Code users expect (see the report). Cases tagged
[known B1] fail on purpose: it is a finding in
docs/advance-features/testing/e2e-report-2026-12-02-blink.md.

Setup: python3 suite_blink.py --setup   (copies fixtures to /tmp/blink-e2e-fx, npm ci)
Run:   REPEAT=3 python3 suite_blink.py [name-filter]
"""
import os, shutil, subprocess, sys, time

from dapkit import open_nvim
from runner import test, run_all

FX = os.environ.get("BLINK_E2E_FX", "/tmp/blink-e2e-fx")
HERE = os.path.dirname(os.path.abspath(__file__))
FRECENCY = os.path.expanduser("~/.local/state/nvim/blink/cmp/frecency.dat")


def setup():
    assert "e2e" in os.path.basename(FX), "refusing to wipe a folder without 'e2e' in its name"
    shutil.rmtree(FX, ignore_errors=True)
    for app in ("blinkgo", "blinkts"):
        shutil.copytree(os.path.join(HERE, "fixtures", app), os.path.join(FX, app))
    subprocess.run(["npm", "ci", "--silent"], cwd=FX + "/blinkts", check=True)
    for app, ignore in (("blinkgo", ""), ("blinkts", "node_modules\n")):
        d = os.path.join(FX, app)
        open(os.path.join(d, ".gitignore"), "w").write(ignore)
        for cmd in (["git", "init", "-q"], ["git", "add", "-A"],
                    ["git", "-c", "user.email=e2e@local", "-c", "user.name=e2e", "commit", "-qm", "fixture"]):
            subprocess.run(cmd, cwd=d, check=True)
    print("fixtures ready in", FX)


ITEMS_LUA = r"""
local ok, list = pcall(require, 'blink.cmp.completion.list')
if not ok then return { visible = false, items = {} } end
local kinds = require('blink.cmp.types').CompletionItemKind
local out = {}
for i, it in ipairs(list.items or {}) do
  if i > 10 then break end
  out[#out + 1] = { label = it.label, source = it.source_id, kind = kinds[it.kind] or tostring(it.kind), score = it.score }
end
return { visible = require('blink.cmp').is_menu_visible(), items = out,
         line = vim.api.nvim_get_current_line(), mode = vim.api.nvim_get_mode().mode }
"""


def session(c, app, file, server):
    # Frecency learns from accepted items; start each session from the same state so
    # repeat runs measure the config, not what earlier runs accepted (sandbox file only).
    if os.path.exists(FRECENCY):
        os.remove(FRECENCY)
    n = c.n = open_nvim(f"{FX}/{app}", [file])
    n.ctx = c
    n.wait(f"for _,cl in ipairs(vim.lsp.get_clients({{bufnr=0}})) do if cl.name=='{server}' and cl.initialized then return true end end", 90, server)
    warm(n, WARM[server])
    return n


# `initialized` is not "ready": a cold gopls answers completion with nothing while it
# still loads packages (one first-run failure on 2026-12-02). Ask the server directly
# until it returns items, so every scenario starts from a server that is ready.
WARM = {"gopls": "context.", "vtsls": "userService."}


def warm(n, needle, timeout=90):
    """One request at a time with a long wait: a cold tsserver can take >3 s for its
    first completion, and short timeouts only pile up requests behind it."""
    code = f"""
      local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
      for i, l in ipairs(lines) do
        local s = l:find({needle!r}, 1, true)
        if s then
          local p = vim.lsp.util.make_position_params(0, 'utf-16')
          p.position = {{ line = i - 1, character = s - 1 + #{needle!r} }}
          for _, r in pairs(vim.lsp.buf_request_sync(0, 'textDocument/completion', p, 20000) or {{}}) do
            local it = r.result and (r.result.items or r.result)
            if it and #it > 0 then return true end
          end
          return false
        end
      end
      return true
    """
    t0 = time.time()
    while time.time() - t0 < timeout:
        if n.lua(code, timeout=25):
            return
        time.sleep(0.5)
    raise AssertionError(f"server never answered completion at {needle!r}")


ERR_LUA = r"""
local out = {}
for _, l in ipairs(vim.split(vim.api.nvim_exec2('messages', { output = true }).output, '\n')) do
  if l:find('E%d%d%d%d?:') or l:find('[Ee]rror') or l:find('stack traceback') then
    if not l:find('mason') then out[#out + 1] = l end
  end
end
return out
"""


def no_errors(c, n):
    errs = n.lua(ERR_LUA)
    c.check(not errs, "no Lua/Vim errors in :messages", errs)


def check_impl(c, n):
    """blink loads on InsertEnter, so ask after the first keystrokes. The Lua fallback
    ignores max_typos, frecency and proximity, so every typo result depends on this."""
    if getattr(c, "impl_checked", False):
        return
    c.impl_checked = True
    impl = n.lua("return require('blink.cmp.fuzzy').implementation_type")
    c.check(impl == "rust", "blink uses the Rust matcher (typo matching needs it)", impl)


def stable_items(n, timeout=6.0):
    """Poll until blink's list stops changing (LSP re-requests settle), like a person pausing."""
    last, same, t0 = None, 0, time.time()
    while time.time() - t0 < timeout:
        st = n.lua(ITEMS_LUA)
        key = (st["visible"], tuple(i["label"] for i in st["items"]))
        same = same + 1 if key == last else 0
        last = key
        if same >= 4 and (st["visible"] or time.time() - t0 > 2.5):
            return st
        time.sleep(0.12)
    return st


def type_at(n, marker, text, pre="S"):
    """Jump to the marker line, replace it (`S` keeps indent), type text one char at a time."""
    n.keys(f":/{marker}<CR>")
    n.keys(pre)
    for ch in text:
        n.keys(ch, settle=0.06)
    st = stable_items(n)
    check_impl(n.ctx, n)
    return st


def reset(n):
    n.keys("<Esc>")
    n.keys("<Esc>")
    n.keys(":e!<CR>", settle=0.2)


def fmt(st):
    return " | ".join(f"{i['label']}[{i['source']}/{i['kind']}]{i['score']}" for i in st["items"])


def norm(label):
    # vtsls marks optional props as `onClick?`; the inserted text has no `?`
    return label[:-1] if label.endswith("?") else label


def case(c, n, marker, text, want=None, top=None, tag="", shot=None, pre="S", accept=None):
    """want: label that must be listed FROM LSP (a buffer word with the same spelling is
    not the symbol: no type, no docs, no import). top: label, or (label, source), that
    must be first. accept: press <CR> and check the line contains this text."""
    st = type_at(n, marker, text, pre)
    items = [(norm(i["label"]), i["source"]) for i in st["items"]]
    c.note(f"{text!r}: {fmt(st) or '(no menu)'}")
    if shot:
        c.shot(shot)
    t = f" {tag}" if tag else ""
    if want is not None:
        c.check((want, "lsp") in items, f"{text!r} lists LSP item {want!r}{t}", fmt(st) or "(no menu)")
    if top is not None:
        label, src = top if isinstance(top, tuple) else (top, None)
        ok = bool(items) and (label is None or items[0][0] == label) and (src is None or items[0][1] == src)
        what = "an LSP item" if label is None else repr(label)
        c.check(ok, f"{text!r} ranks {what}{' from ' + src if src and label else ''} first{t}", fmt(st) or "(no menu)")
    if accept is not None:
        n.keys("<CR>", settle=0.4)
        line = n.lua("return vim.api.nvim_get_current_line()")
        c.note(f"{text!r} + <CR> -> {line.strip()!r}")
        c.check(accept in line, f"{text!r} + <CR> inserts {accept!r}{t}", line.strip())
    reset(n)
    return st


_test = test


def test(name):
    """Every scenario also ends with the :messages error check."""
    def deco(fn):
        def wrapped(c):
            fn(c)
            if c.n:
                no_errors(c, c.n)
        return _test(name)(wrapped)
    return deco


# ------------------------------------------------------------------------- Go
@test("go/clean-prefix-and-accept")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    st = type_at(n, "E2E", "userS")
    c.shot("menu")
    c.check(st["visible"], "menu opens by itself while typing (no manual trigger)", st)
    c.check(st["items"] and st["items"][0]["label"] == "userService", "'userS' ranks local var userService first", fmt(st))
    n.keys("<CR>", settle=0.3)
    st = n.lua(ITEMS_LUA)
    c.check(st["line"].strip() == "userService" and st["mode"].startswith("i"), "<CR> accepts it and stays in insert mode", st)
    reset(n)
    case(c, n, "E2E", "strings.Conta", top="Contains")
    case(c, n, "E2E", "retu", top="return")


@test("go/typos")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    case(c, n, "E2E", "usrService", want="userService")                  # missing letter
    case(c, n, "E2E", "userSrevice", want="userService", tag="[known B1]", shot="transposed")  # swapped letters
    case(c, n, "E2E", "requestCoumt", want="requestCount", tag="[known B1]")  # wrong letter
    case(c, n, "E2E", "strings.Contians", want="Contains", tag="[known B1]")
    case(c, n, "E2E", "ctz", want="ctx", tag="[known B1]")               # short word


@test("go/snippets-vs-lsp")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    case(c, n, "E2E", "ctx", top=("ctx", "lsp"), shot="ctx")
    case(c, n, "E2E", "err", top=("err", "lsp"))
    case(c, n, "E2E", "fmt.pf", top=(None, "lsp"), shot="fmt_pf")
    case(c, n, "E2E", "fmt.pf", accept="fmt.Printf(")  # snippet gives fmt.fmt.Printf
    case(c, n, "E2E", "fmt.Pri", want="Print", accept="fmt.Print")  # control: clean member prefix


ACCEPT_LUA = "return {line=vim.trim(vim.api.nvim_get_current_line()), mode=vim.api.nvim_get_mode().mode, after=vim.api.nvim_get_current_line():sub(vim.fn.col('.'))}"


def accept_plain(c, n, marker, text, line, after):
    """No placeholder text after accepting: the exact line, insert mode (not SELECT on a
    prefilled argument), cursor right before `after`."""
    type_at(n, marker, text)
    n.keys("<CR>", settle=0.5)
    st = n.lua(ACCEPT_LUA)
    c.note(f"{text!r} + <CR> -> {st}")
    c.check(st["line"] == line and st["mode"] == "i" and st["after"].startswith(after),
            f"{text!r} + <CR> -> {line!r}, insert mode, cursor before {after!r}", st)
    reset(n)


@test("go/accept-no-placeholders")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    # Typing inside the accepted call: snippet session on, but no fill painted.
    type_at(n, "E2E", "printl")
    n.keys("<CR>", settle=0.5)
    n.keys('"typed', settle=0.3)
    st = n.lua("""local hl = {} for _, g in ipairs({'SnippetTabstop','SnippetTabstopActive'}) do
      hl[g] = vim.api.nvim_get_hl(0, {name=g, link=false}).bg or 'none' end
      return {active = vim.snippet.active(), hl = hl}""")
    c.shot("typing_in_call")
    c.check(st["active"], "snippet session is on while typing in println(|)", st)
    c.check(all(v == "none" for v in st["hl"].values()), "snippet fields paint no background", st)
    # <Tab> is the cursortab/NES/indent key in keymaps.lua, not a snippet jump, so
    # leaving insert mode is what ends the session (autocmds.lua ModeChanged).
    n.keys("<Esc>")
    n.keys("<Esc>", settle=0.3)
    c.check(not n.lua("return vim.snippet.active()"), "leaving insert mode ends the snippet", None)
    reset(n)
    accept_plain(c, n, "E2E", "printl", "println()", ")")
    accept_plain(c, n, "E2E", "fmt.Printl", "fmt.Println()", ")")
    accept_plain(c, n, "E2E", "handleReq", "handleRequest()", ")")
    accept_plain(c, n, "E2E", "fn", "func ()  {", "()")  # custom snippet: was `func name() returnType {`


@test("ts/accept-no-placeholders")
def _(c):
    n = session(c, "blinkts", "src/service.ts", "vtsls")
    accept_plain(c, n, "E2E", "clg", "console.log();", ");")
    accept_plain(c, n, "E2E", "fil", ".filter(() => {", ".filter")


# ------------------------------------------------------------------------- TS
@test("ts/clean-prefix-and-accept")
def _(c):
    n = session(c, "blinkts", "src/service.ts", "vtsls")
    st = type_at(n, "E2E", "userSer")
    c.shot("menu")
    c.check(st["visible"], "menu opens by itself while typing", st)
    c.check(st["items"] and st["items"][0]["label"] == "userService", "'userSer' ranks param userService first", fmt(st))
    n.keys("<CR>", settle=0.3)
    st = n.lua(ITEMS_LUA)
    c.check(st["line"].strip() == "userService" and st["mode"].startswith("i"), "<CR> accepts it and stays in insert mode", st)
    reset(n)
    case(c, n, "E2E", "console.wa", top="warn")
    case(c, n, "E2E", "retu", top="return")


@test("ts/typos")
def _(c):
    n = session(c, "blinkts", "src/service.ts", "vtsls")
    case(c, n, "E2E", "usreService", want="userService", shot="transposed")
    case(c, n, "E2E", "requestCoumt", want="requestCount")
    case(c, n, "E2E", "console.wran", want="warn")
    case(c, n, "E2E", "ctz", want="ctx")
    case(c, n, "E2E", "console.lgo", want="log", shot="lgo")


@test("ts/snippets-vs-lsp")
def _(c):
    n = session(c, "blinkts", "src/service.ts", "vtsls")
    case(c, n, "E2E", "items.fil", top=(None, "lsp"), shot="items_fil")
    case(c, n, "E2E", "items.fil", accept="items.fil")  # snippet gives items.array.filter
    case(c, n, "E2E", "items.red", top=(None, "lsp"))
    case(c, n, "E2E", "console.cl", top="clear")
    case(c, n, "E2E", "clg", top=("clg", "snippets"), accept="console.log(")  # snippet on an empty line: expected


# ------------------------------------------------------------------------ TSX
@test("tsx/jsx-and-hooks")
def _(c):
    n = session(c, "blinkts", "src/Counter.tsx", "vtsls")
    case(c, n, "E2E", "{cou", top="count", shot="jsx_expr")
    case(c, n, "E2E", "{hadnleClick", want="handleClick")
    case(c, n, "E2E", "<button onCli", want="onClick", shot="jsx_attr")
    case(c, n, "E2E", "<button onClcik", want="onClick")
    case(c, n, "HOOK", "useEf", top="useEffect")
    case(c, n, "HOOK", "uef", top=("uef", "snippets"))  # exact snippet prefix: expected first

# ----------------------------------------------------------- real typing (human pace)
import random

RNG = random.Random(7)  # same jitter every run, so a failure can be replayed
SPECIAL_EXTRA = {"<C-i>": "C-i", "<C-f>": "C-f", "<C-b>": "C-b", "<End>": "End", "<Home>": "Home"}


def human(n, text):
    """One character at a time, 50-140 ms apart, like real typing (not a paste)."""
    for ch in text:
        n.keys(ch, settle=RNG.uniform(0.05, 0.14))


def key(n, k, settle=0.15):
    import nvh
    nvh.SPECIAL.update(SPECIAL_EXTRA)
    n.keys(k, settle=settle)


def csi_u(n, codepoint, mod=5, settle=0.6):
    """What Ghostty sends for ctrl+<key> (docs/CLAUDE.md: ctrl+i is mapped to CSI-u so
    <C-i> stays distinct from <Tab>). Plain `send-keys C-i` is the Tab byte instead."""
    import nvh
    seq = f"\x1b[{codepoint};{mod}u"
    nvh.sh(nvh.TMUX + ["send-keys", "-t", n.name, "-H"] + [f"{ord(ch):02x}" for ch in seq])
    time.sleep(settle)


def pick(c, n, label, top=True):
    """Wait for the menu like a person reading it, move to `label` (LSP item) with
    <C-n>, accept with <CR>. `top`: it must already be first."""
    st = stable_items(n)
    items = [(norm(i["label"]), i["source"]) for i in st["items"]]
    c.note(f"pick {label!r}: {fmt(st) or '(no menu)'}")
    idx = next((i for i, it in enumerate(items) if it == (label, "lsp")), None)
    if not c.check(st["visible"] and idx is not None, f"menu offers LSP {label!r} while typing", fmt(st) or "(no menu)"):
        raise AssertionError(f"cannot continue: {label!r} not offered")
    if top:
        c.check(idx == 0, f"{label!r} is first", fmt(st))
    for _ in range(idx):
        key(n, "<C-n>", 0.12)
    key(n, "<CR>", 0.35)


def newline(c, n):
    """Enter at the end of a line. With the menu open, <CR> accepts first (like
    JetBrains/VS Code); a person then presses Enter again. The accept must not
    change the word that was typed."""
    st = n.lua(ITEMS_LUA)
    if st["visible"]:
        before = st["line"]
        top = st["items"][0]["label"] if st["items"] else None
        key(n, "<CR>", 0.3)
        after = n.lua("return vim.api.nvim_get_current_line()")
        c.note(f"Enter with menu open (top {top!r}): {before.strip()!r} -> {after.strip()!r}")
        c.check(after.rstrip() == before.rstrip() or after.strip().startswith(before.strip()),
                "Enter on a fully typed word keeps the word", (before, after))
    key(n, "<CR>", 0.3)


def bs(n, k):
    import nvh
    for _ in range(k):
        nvh.sh(nvh.TMUX + ["send-keys", "-t", n.name, "BSpace"])
        time.sleep(RNG.uniform(0.06, 0.12))


def save_and_read(n, path):
    key(n, "<Esc>")
    key(n, "<Esc>", 0.2)
    n.ex("silent write")
    time.sleep(0.5)  # conform's format-on-save may rewrite the buffer
    n.ex("silent write")
    return [l.strip() for l in open(path).read().splitlines()]


def has_in_order(lines, want):
    i = 0
    for l in lines:
        if i < len(want) and l == want[i]:
            i += 1
    return i == len(want), (want[i] if i < len(want) else None)


@test("real/go-typing")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    n.keys(":/E2E<CR>")
    n.keys("S")
    human(n, "total := requestC"); pick(c, n, "requestCount")
    human(n, " + len(resp"); pick(c, n, "response")
    human(n, ")"); newline(c, n)
    human(n, "if err != nil {"); newline(c, n)
    human(n, "fmt.Printl"); pick(c, n, "Println")
    human(n, '"failed:", err)')
    newline(c, n)
    human(n, "return")
    key(n, "<Down>"); key(n, "<End>"); newline(c, n)
    human(n, "upper := strings.ToUp"); pick(c, n, "ToUpper")
    human(n, "resp"); pick(c, n, "response")
    human(n, ")"); newline(c, n)
    # a typo, noticed and fixed like a person would: gopls drops the item (B1), so
    # only buffer words show; backspace past the typo and the LSP item returns
    human(n, "fmt.Println(upper, requstC")
    st = stable_items(n)
    c.note(f"typo 'requstC': {fmt(st) or '(no menu)'}")
    bs(n, 4)
    human(n, "uestC"); pick(c, n, "requestCount")
    human(n, ", total)")
    c.shot("typed")
    lines = save_and_read(n, f"{FX}/blinkgo/main.go")
    ok, miss = has_in_order(lines, [
        "total := requestCount + len(response)", "if err != nil {", 'fmt.Println("failed:", err)',
        "return", "}", "upper := strings.ToUpper(response)", "fmt.Println(upper, requestCount, total)"])
    c.check(ok, "typed code is exactly what was meant", f"missing {miss!r} in:\n" + "\n".join(lines[-14:]))
    r = subprocess.run(["go", "build", "./..."], cwd=f"{FX}/blinkgo", capture_output=True, text=True)
    c.check(r.returncode == 0, "go build passes on the typed code", r.stderr[-800:])


@test("real/ts-typing")
def _(c):
    n = session(c, "blinkts", "src/service.ts", "vtsls")
    n.keys(":/E2E<CR>")
    n.keys("S")
    human(n, "const found = userService.repository.findU"); pick(c, n, "findUserByEmail")
    human(n, '("x@y.z");'); newline(c, n)
    human(n, "if (found) {"); newline(c, n)
    human(n, "console.lo"); pick(c, n, "log")
    human(n, "(found.em"); pick(c, n, "email")
    human(n, ");")
    key(n, "<Down>"); key(n, "<End>"); newline(c, n)
    human(n, "items.fil"); pick(c, n, "filter", top=False)
    human(n, "(Boolean);")
    c.shot("typed")
    lines = save_and_read(n, f"{FX}/blinkts/src/service.ts")
    ok, miss = has_in_order(lines, [
        'const found = userService.repository.findUserByEmail("x@y.z");', "if (found) {",
        "console.log(found.email);", "}", "items.filter(Boolean);"])
    c.check(ok, "typed code is exactly what was meant", f"missing {miss!r} in:\n" + "\n".join(lines[-14:]))
    r = subprocess.run(["npx", "tsc", "--noEmit", "-p", "."], cwd=f"{FX}/blinkts", capture_output=True, text=True)
    c.check(r.returncode == 0, "tsc --noEmit passes on the typed code", (r.stdout + r.stderr)[-800:])


@test("real/tsx-typing")
def _(c):
    n = session(c, "blinkts", "src/Counter.tsx", "vtsls")
    n.keys(":/E2E<CR>")
    n.keys("S")
    human(n, "<p>{cou"); pick(c, n, "count")
    human(n, "}")
    key(n, "<End>"); newline(c, n)
    human(n, "<button onCl"); pick(c, n, "onClick")
    line = n.lua("return vim.api.nvim_get_current_line()")
    c.note(f"after accepting onClick: {line.strip()!r}")
    if "={" not in line:
        human(n, "={")  # what a person types when the attribute came without braces
    human(n, "handleCl"); pick(c, n, "handleClick")
    key(n, "<End>")
    human(n, ">Add")
    c.shot("typed")
    lines = save_and_read(n, f"{FX}/blinkts/src/Counter.tsx")
    ok, miss = has_in_order(lines, ["<p>{count}</p>", "<button onClick={handleClick}>Add</button>"])
    c.check(ok, "typed JSX is exactly what was meant", f"missing {miss!r} in:\n" + "\n".join(lines[-14:]))
    r = subprocess.run(["npx", "tsc", "--noEmit", "-p", "."], cwd=f"{FX}/blinkts", capture_output=True, text=True)
    c.check(r.returncode == 0, "tsc --noEmit passes on the typed JSX", (r.stdout + r.stderr)[-800:])


# ------------------------------------------------------------------- keys and situations
SEL_LUA = "local l=require('blink.cmp.completion.list') return {idx=l.selected_item_idx, line=vim.api.nvim_get_current_line(), mode=vim.api.nvim_get_mode().mode, visible=require('blink.cmp').is_menu_visible(), docs=require('blink.cmp').is_documentation_visible(), enabled=vim.b.completion}"


@test("keys/navigate-accept-cancel")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    st = type_at(n, "E2E", "user")
    labels = [i["label"] for i in st["items"]]
    s = n.lua(SEL_LUA)
    c.check(s["idx"] == 1, "first item is preselected", s)
    key(n, "<C-n>")
    s = n.lua(SEL_LUA)
    c.check(s["idx"] == 2 and s["line"].strip() == "user", "<C-n> selects the next item without inserting it", s)
    key(n, "<C-p>")
    c.check(n.lua(SEL_LUA)["idx"] == 1, "<C-p> goes back", None)
    key(n, "<C-n>"); key(n, "<C-l>", 0.4)
    s = n.lua(SEL_LUA)
    c.check(s["line"].strip() == labels[1] and s["mode"] == "i" and not s["visible"],
            f"<C-l> accepts the selected item ({labels[1]!r})", s)
    reset(n)
    type_at(n, "E2E", "user")
    key(n, "<Esc>", 0.3)
    s = n.lua(SEL_LUA)
    c.check(not s["visible"] and s["mode"] == "i" and s["line"].strip() == "user", "first <Esc> closes the menu, stays in insert, keeps the text", s)
    key(n, "<Esc>", 0.3)
    c.check(n.lua(SEL_LUA)["mode"] == "n", "second <Esc> leaves insert mode", None)
    reset(n)


@test("keys/manual-docs-toggle")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    type_at(n, "E2E", "user")
    key(n, "<C-f>", 0.6)
    c.check(n.lua(SEL_LUA)["docs"], "<C-f> opens the docs window", n.lua(SEL_LUA))
    c.shot("docs")
    key(n, "<C-f>", 0.3)
    c.check(not n.lua(SEL_LUA)["docs"], "<C-f> again closes it", None)
    key(n, "<Esc>", 0.3)
    csi_u(n, 105)  # <C-i>
    s = n.lua(SEL_LUA)
    c.check(s["visible"] and s["line"].strip() == "user", "<C-i> opens the menu by hand (no tab inserted)", s)
    csi_u(n, 105, settle=0.3)
    c.check(not n.lua(SEL_LUA)["visible"], "<C-i> again hides it", n.lua(SEL_LUA))
    key(n, "<C-b>", 0.3)
    human(n, "Se")
    time.sleep(0.8)
    s = n.lua(SEL_LUA)
    c.check(s["enabled"] is False and not s["visible"], "<C-b> turns the menu off for this buffer", s)
    key(n, "<C-b>", 0.3)
    human(n, "r")
    st = stable_items(n)
    c.check(st["visible"], "<C-b> again turns it back on", fmt(st))
    reset(n)


@test("go/trigger-undo-strings")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    st = type_at(n, "E2E", "userService.")
    labels = [i["label"] for i in st["items"]]
    c.check(st["visible"] and {"cacheClient", "repository"} <= set(labels), "typing `.` opens the members by itself", fmt(st))
    reset(n)
    type_at(n, "E2E", "userS")
    key(n, "<CR>", 0.4); key(n, "<Esc>"); key(n, "<Esc>", 0.2)
    n.keys("u", settle=0.4)
    line = n.lua("return vim.trim(vim.api.nvim_get_current_line())")
    c.check(line == "// E2E", "one `u` undoes the whole typed + accepted edit", line)
    reset(n)
    for text in ('fmt.Println("use', "// use"):
        st = type_at(n, "E2E", text)
        c.note(f"inside {'string' if '\"' in text else 'comment'} {text!r}: {fmt(st) or '(no menu)'}")
        reset(n)


@test("ts/path-and-members")
def _(c):
    n = session(c, "blinkts", "src/service.ts", "vtsls")
    st = type_at(n, "E2E", 'import x from "./')
    labels = [norm(i["label"]) for i in st["items"]]
    c.check(any(l.startswith("Counter") for l in labels) and st["visible"], "`./` in an import lists the folder", fmt(st))
    reset(n)
    st = type_at(n, "E2E", "items.")
    srcs = {i["source"] for i in st["items"]}
    c.check(st["visible"] and srcs == {"lsp"}, "`items.` lists only the array's members (no snippets)", fmt(st))
    reset(n)
    for text in ('const s = "use', "// use"):
        st = type_at(n, "E2E", text)
        c.note(f"TS inside {'string' if 'const' in text else 'comment'} {text!r}: {fmt(st) or '(no menu)'}")
        reset(n)


@test("cmdline/ex-and-search")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    # first `:` of the session: blink is not loaded yet (lazy), it loads on this entry
    n.keys(":")
    human(n, "Laz")
    time.sleep(0.8)
    st = n.lua(ITEMS_LUA)
    c.note(f"first `:Laz` of the session: {fmt(st) or '(no menu)'}")
    c.check(any(i["label"] == "Lazy" for i in st["items"]), "`:Laz` lists the Lazy command (first cmdline of the session)", fmt(st))
    c.shot("cmdline")
    key(n, "<Tab>", 0.5)
    cmd = n.lua("return vim.fn.getcmdline()")
    c.check(cmd == "Lazy", "<Tab> completes it to `Lazy`", cmd)
    key(n, "<Esc>", 0.3)
    n.keys("/userS", settle=0.8)
    st = n.lua(ITEMS_LUA)
    c.check(any(i["label"] == "userService" for i in st["items"]), "`/userS` completes words from the buffer", fmt(st))
    key(n, "<Esc>", 0.3)


def enter_keeps_comment(c, n, text, tag=""):
    """A person ending a comment/string line with Enter wants a new line, not the
    word under the menu (VS Code: no auto-suggestions in comments/strings by default)."""
    n.keys(":/E2E<CR>"); n.keys("S"); human(n, text); stable_items(n)
    key(n, "<CR>", 0.4)
    prev = n.lua("local r=vim.api.nvim_win_get_cursor(0)[1] return vim.trim(vim.api.nvim_buf_get_lines(0, r-2, r-1, false)[1] or '')")
    c.check(prev == text.strip(), f"{text!r} + Enter keeps the text and starts a new line {tag}", prev)
    reset(n)


@test("go/enter-in-comment-and-string")
def _(c):
    n = session(c, "blinkgo", "main.go", "gopls")
    enter_keeps_comment(c, n, "// TODO: use")
    enter_keeps_comment(c, n, 'fmt.Println("use')


@test("ts/enter-in-comment-and-string")
def _(c):
    n = session(c, "blinkts", "src/service.ts", "vtsls")
    enter_keeps_comment(c, n, "// TODO: use")
    enter_keeps_comment(c, n, 'const s = "use')


# ------------------------------------------------------------------------------ perf
def big_files():
    """~3500-line Go and TS files. Go gets its own module (a second `main` in blinkgo
    broke real/go-typing's build); both are removed again after the test."""
    os.makedirs(f"{FX}/biggo", exist_ok=True)
    open(f"{FX}/biggo/go.mod", "w").write("module example.com/biggo\n\ngo 1.24\n")
    go = ["package main", "", 'import "fmt"', ""]
    for i in range(700):
        go += [f"func helper{i}(value{i} int) int {{", f"\tresult{i} := value{i} * {i}", f"\treturn result{i}", "}", ""]
    go += ["func main() {", "\tfmt.Println(helper1(1))", "\t// E2E", "}"]
    open(f"{FX}/biggo/main.go", "w").write("\n".join(go) + "\n")
    ts = []
    for i in range(700):
        ts += [f"export function helper{i}(value{i}: number): number {{", f"  const result{i} = value{i} * {i};", f"  return result{i};", "}", ""]
    ts += ["export function run(): void {", "  console.log(helper1(1));", "  // E2E", "}"]
    open(f"{FX}/blinkts/src/big.ts", "w").write("\n".join(ts) + "\n")


def proc_cpu_ms(pid):
    try:
        f = open(f"/proc/{pid}/stat").read().rsplit(")", 1)[1].split()
        return (int(f[11]) + int(f[12])) * 1000 / os.sysconf("SC_CLK_TCK")
    except FileNotFoundError:
        return 0.0


def children(pid):
    out = subprocess.run(["ps", "-eo", "pid=,ppid="], capture_output=True, text=True).stdout.split()
    pairs = list(zip(map(int, out[0::2]), map(int, out[1::2])))
    kids, changed = {pid}, True
    while changed:
        changed = False
        for p, pp in pairs:
            if pp in kids and p not in kids:
                kids.add(p); changed = True
    return kids - {pid}


# Times blink's own work: the completion response handler (blink converts, filters,
# transforms) and the fuzzy matcher. Everything else in the CPU delta is Nvim drawing
# the menu and decoding the server's JSON, which any completion client pays.
INSTR = r"""
_G.__perf = { fuzzy = 0, n_resp = 0, items = 0, handler = 0 }
local fz = require('blink.cmp.fuzzy')
if not fz.__wrapped then
  local orig = fz.fuzzy
  fz.fuzzy = function(...) local t = vim.uv.hrtime(); local r = { orig(...) }
    __perf.fuzzy = __perf.fuzzy + (vim.uv.hrtime() - t); return unpack(r) end
  fz.__wrapped = true
end
for _, cl in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
  if not cl.__wrapped then
    local orig = cl.request
    cl.request = function(self, method, params, handler, bufnr)
      if method == 'textDocument/completion' and handler then
        local h = handler
        handler = function(err, res, ctx, cfg)
          __perf.n_resp = __perf.n_resp + 1
          __perf.items = __perf.items + #((res and (res.items or res)) or {})
          local t = vim.uv.hrtime(); h(err, res, ctx, cfg); __perf.handler = __perf.handler + (vim.uv.hrtime() - t)
        end
      end
      return orig(self, method, params, handler, bufnr)
    end
    cl.__wrapped = true
  end
end
"""
BURST = "helper12(result) + helper345(value) + helper6(result) + helper99(value) "


def fresh_line(n):
    key(n, "<Esc>"); key(n, "<Esc>", 0.2)
    n.keys(":e!<CR>"); n.keys(":/E2E<CR>"); n.keys("S")


def burst(n, enabled):
    fresh_line(n)
    human(n, "x"); bs(n, 1); time.sleep(0.3)  # blink loaded, line empty again
    n.lua(INSTR)
    n.lua(f"vim.b.completion = {'true' if enabled else 'false'}")
    pid = n.lua("return vim.fn.getpid()")
    kids = children(pid)
    a, b = proc_cpu_ms(pid), sum(proc_cpu_ms(k) for k in kids)
    human(n, BURST)
    time.sleep(1.2)
    k = len(BURST)
    p = n.lua("return __perf")
    return {"nvim": (proc_cpu_ms(pid) - a) / k, "server": (sum(proc_cpu_ms(k_) for k_ in kids) - b) / k,
            "blink": (p["handler"] + p["fuzzy"]) / 1e6 / k, "resp": p["n_resp"] / k,
            "items": p["items"] / max(p["n_resp"], 1)}


def menu_latency(n, prefix, label, samples=8):
    out = []
    for _ in range(samples):
        fresh_line(n)
        human(n, prefix[:-1])
        time.sleep(0.4)
        t0 = time.time()
        n.keys(prefix[-1], settle=0)
        while time.time() - t0 < 3:
            st = n.lua("local l=require('blink.cmp.completion.list') return {v=require('blink.cmp').is_menu_visible(), top=l.items[1] and l.items[1].label}")
            if st["v"] and st["top"] == label:
                out.append((time.time() - t0) * 1000)
                break
            time.sleep(0.01)
    out.sort()
    return (out[len(out) // 2] if out else None), out


@test("perf/lazy-load-keystroke-latency")
def _(c):
    big_files()
    try:
        for d, file, server, needle in (("biggo", "main.go", "gopls", "fmt."), ("blinkts", "src/big.ts", "vtsls", "console.")):
            if os.path.exists(FRECENCY):
                os.remove(FRECENCY)
            n = c.n = open_nvim(f"{FX}/{d}", [file])
            n.ctx = c
            c.check(not n.lua("return package.loaded['blink.cmp'] ~= nil"), f"{file}: blink not loaded before insert mode (lazy)", None)
            n.wait(f"for _,cl in ipairs(vim.lsp.get_clients({{bufnr=0}})) do if cl.name=='{server}' and cl.initialized then return true end end", 90, server)
            warm(n, needle)
            on, off = burst(n, True), burst(n, False)
            n.lua("vim.b.completion = true")
            med, all_ = menu_latency(n, "helper12", "helper12")
            fresh_line(n); key(n, "<Esc>")
            c.note(f"{d}/{file}: nvim CPU/key on {on['nvim']:.1f} off {off['nvim']:.1f} ms; server +{on['server'] - off['server']:.1f} ms; "
                   f"blink's own work {on['blink']:.2f} ms/key; {on['resp']:.2f} responses/key of ~{on['items']:.0f} items; "
                   f"menu latency median {med and round(med)} ms {[round(x) for x in all_]}")
            c.check(on["blink"] < 5, f"{file}: blink's own work < 5 ms per keystroke", on)
            c.check(med is not None and med < 150, f"{file}: menu shows the right item < 150 ms after the key", all_)
            no_errors(c, n)
            n.close()
            c.n = None
    finally:
        shutil.rmtree(f"{FX}/biggo", ignore_errors=True)
        if os.path.exists(f"{FX}/blinkts/src/big.ts"):
            os.remove(f"{FX}/blinkts/src/big.ts")

if __name__ == "__main__":
    if "--setup" in sys.argv:
        setup()
        sys.exit(0)
    only = [a for a in sys.argv[1:] if not a.startswith("-")] or None
    run_all(int(os.environ.get("REPEAT", "1")), only, out="results_blink.json")
