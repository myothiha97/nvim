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
    for app in ("blinkgo", "blinkts", "blinklua"):
        shutil.copytree(os.path.join(HERE, "fixtures", app), os.path.join(FX, app))
    subprocess.run(["npm", "ci", "--silent"], cwd=FX + "/blinkts", check=True)
    for app, ignore in (("blinkgo", ""), ("blinkts", "node_modules\n"), ("blinklua", "")):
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
    return n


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
    # blink auto_brackets: a function or method gets `()`, cursor inside, insert mode.
    accept_plain(c, n, "E2E", "handleReq", "handleRequest()", ")")
    accept_plain(c, n, "E2E", "userService.repository.findUs", "userService.repository.findUserByEmail()", ")")


@test("lua/accept-function-brackets")
def _(c):
    n = session(c, "blinklua", "main.lua", "lua_ls")
    # lua_ls callSnippet = "Disable": no `name(arg, opts?)` placeholders; blink adds `()`.
    accept_plain(c, n, "E2E", "format_us", "format_user()", ")")
    accept_plain(c, n, "E2E", "M.handle_req", "M.handle_request()", ")")
    accept_plain(c, n, "E2E", "string.form", "string.format()", ")")
    # Not a function: no brackets.
    accept_plain(c, n, "E2E", "request_co", "request_count", "")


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


if __name__ == "__main__":
    if "--setup" in sys.argv:
        setup()
        sys.exit(0)
    only = [a for a in sys.argv[1:] if not a.startswith("-")] or None
    run_all(int(os.environ.get("REPEAT", "1")), only, out="results_blink.json")
