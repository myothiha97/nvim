"""Real development: build a small Go HTTP API and a TS/React app from scratch, inside the real
TUI, the way a person would. Every line of source is TYPED through tmux (mini.pairs, ts-autotag,
blink, indent and format-on-save all take part), then the result has to compile and pass its tests
outside Neovim. Along the way it uses oil, LSP (completion with auto-import, diagnostics, gd, K,
gr, rename), pickers, neotest, the debugger and gitsigns, and measures how snappy it all felt.

Setup: scripts/e2e/suite_realdev.py --setup   (creates /tmp/nvim-e2e-dev, npm install)
Run:   REPEAT=3 python3 suite_realdev.py [go|ts]

How a line is typed (the closest scripted match to a person):
- The line is sent in word-sized chunks, so completion and pairs react mid-line.
- Before <CR>, if the completion menu is up, <C-e> hides it (a person would not press Enter on
  a menu they did not want). The menu must stay hidden for a few polls first, so a slow LSP
  reply cannot land on the Enter.
- Before <CR>, anything left right of the cursor is deleted. That is the closer mini.pairs or
  autotag queued (`}` `)` `</li>`); the script types its own closers on later lines, the way a
  person types over or deletes the auto-inserted ones.
- Leading indent is not typed: autoindent and the formatter own it.
"""
import json, os, re, shutil, subprocess, sys, time

from dapkit import open_nvim, wait_stopped, errors_in_messages, notif_history, clean_bp_store
from nvh import TMUX, sh, tmux_literal
from perf import PROBE
from runner import test, run_all

# Negative controls: NEG=noformat turns LazyVim's format-on-save off at runtime (the format
# checks must go red); NEG=nolsp stops the language servers from starting (LSP checks must go red).
# `lua ... = false`, not `let g:autoformat = 0`: LazyVim reads it from Lua, where 0 is TRUE.
NEG = {"noformat": ["-c", "lua vim.g.autoformat = false"],
       # Stop gopls/vtsls as they attach. `vim.lsp.enable(..., false)` from -c did nothing:
       # nvim-lspconfig loads later (LazyFile) and enables them again (control passed, 2026-12-03).
       "nolsp": ["-c", "lua vim.api.nvim_create_autocmd('LspAttach', { callback = function(a) "
                       "local c = vim.lsp.get_client_by_id(a.data.client_id) "
                       "if c and (c.name == 'gopls' or c.name == 'vtsls') then c:stop(true) end end })"]}.get(os.environ.get("NEG", ""), [])
# NVIM_APPNAME runs the suite against another config side by side (e.g. a branch worktree linked
# as ~/.config/<name>); tmux sessions do not inherit it, so it is passed explicitly.
APP_ENV = {"NVIM_APPNAME": os.environ["NVIM_APPNAME"]} if os.environ.get("NVIM_APPNAME") else None

DEV = os.environ.get("E2E_DEV", "/tmp/nvim-e2e-dev")
GO, TS = DEV + "/taskapi", DEV + "/webapp"
MASON = os.path.expanduser("~/.local/share/nvim/mason/bin")

# ---------------------------------------------------------------- setup


def setup():
    assert "e2e" in os.path.basename(DEV)
    shutil.rmtree(DEV, ignore_errors=True)
    os.makedirs(GO)
    os.makedirs(TS + "/src")
    run = lambda cmd, cwd: subprocess.run(cmd, cwd=cwd, check=True, capture_output=True)
    run(["go", "mod", "init", "example.com/taskapi"], GO)
    open(GO + "/.gitignore", "w").write("bin/\n")
    json.dump({"name": "webapp", "private": True, "type": "module",
               "scripts": {"typecheck": "tsc --noEmit", "test": "vitest run"},
               "dependencies": {"react": "^19.0.0", "react-dom": "^19.0.0"},
               "devDependencies": {"@types/react": "^19.0.0", "@types/react-dom": "^19.0.0",
                                   "typescript": "^5.9.0", "vitest": "^3.2.0"}},
              open(TS + "/package.json", "w"), indent=2)
    json.dump({"compilerOptions": {"target": "ES2022", "module": "ESNext", "moduleResolution": "Bundler",
                                   "jsx": "react-jsx", "strict": True, "noEmit": True, "skipLibCheck": True,
                                   "lib": ["ES2022", "DOM"]}, "include": ["src"]},
              open(TS + "/tsconfig.json", "w"), indent=2)
    open(TS + "/.prettierrc", "w").write('{ "semi": true, "singleQuote": true, "printWidth": 100 }\n')
    open(TS + "/.gitignore", "w").write("node_modules\n")
    run(["npm", "install", "--silent"], TS)
    for d in (GO, TS):
        for cmd in (["git", "init", "-q"], ["git", "add", "-A"],
                    ["git", "-c", "user.email=e2e@local", "-c", "user.name=e2e", "commit", "-qm", "init"]):
            run(cmd, d)
    print("projects ready in", DEV)


def fresh(cwd):
    """Back to the bare project (go.mod / package.json only)."""
    subprocess.run(["git", "-C", cwd, "checkout", "-q", "."])
    subprocess.run(["git", "-C", cwd, "clean", "-fdxq", "-e", "node_modules"])
    subprocess.run(["git", "-C", cwd, "reset", "-q", "--hard", "HEAD"])
    # drop commits made by a previous run (the gitsigns step commits)
    first = subprocess.run(["git", "-C", cwd, "rev-list", "--max-parents=0", "HEAD"], capture_output=True, text=True).stdout.strip()
    subprocess.run(["git", "-C", cwd, "reset", "-q", "--hard", first])


# ---------------------------------------------------------------- typing

MENU = "return require('blink.cmp').is_menu_visible()"
ITEMS = r"""
local ok, list = pcall(require, 'blink.cmp.completion.list')
if not ok then return {} end
local out = {}
for i, it in ipairs(list.items or {}) do
  if i > 15 then break end
  out[#out + 1] = { label = it.label, source = it.source_id }
end
return { items = out, sel = list.selected_item_idx }
"""


def lit(n, s):
    sh(TMUX + ["send-keys", "-t", n.name, "-l", "--", tmux_literal(s)])


def menu(n):
    try:
        return bool(n.lua("local ok,b=pcall(require,'blink.cmp') return ok and b.is_menu_visible()"))
    except Exception:
        return False


CMD_PAIRS = []  # searches that got an auto-inserted closer in the cmdline
EOL_MENU = []  # lines that ended with the menu open: an <CR> there accepts an item instead


def leave_insert(n):
    """<Esc> until Normal mode. While the completion menu is up, <Esc> is blink `cancel` and stays
    in insert mode (blink-cmp.lua, by design), and the menu can pop up for the word just typed
    (`title` from the buffer). A single <Esc> then left `o}` typed as text: the 2026-12-03
    `TrimSpace(titleo})` glitch, 1 in 12 normal Go runs and every negative-control run."""
    for _ in range(4):
        n.keys("<Esc>", settle=0.1)
        if n.lua("return vim.api.nvim_get_mode().mode") == "n":
            return
    raise AssertionError("still in insert mode after 4 <Esc>")


def settle_menu_hidden(n, line=""):
    """Hide the menu if it is up, then require it to stay hidden for 3 polls (~180 ms).
    The keymap preset is "none", so <C-e> is NOT blink's hide (it is Vim's copy-from-below);
    <Esc> is blink `cancel` while the menu is open and stays in insert mode."""
    quiet, counted = 0, False
    t0 = time.time()
    while quiet < 3 and time.time() - t0 < 4:
        if menu(n):
            if not counted:
                top = (n.lua(ITEMS) or {}).get("items") or [{}]
                EOL_MENU.append((line, top[0].get("label")))
                counted = True
            n.keys("<Esc>", settle=0.05)
            quiet = 0
        else:
            quiet += 1
        time.sleep(0.06)


def kill_rest(n):
    """Delete what pairs/autotag queued right of the cursor (insert mode)."""
    rest = n.lua("local c=vim.api.nvim_win_get_cursor(0)[2] return vim.api.nvim_get_current_line():sub(c+1)")
    if rest and rest.strip():
        # Not `<C-o>"_D`: which-key's `"` registers trigger drops a <C-o> command back to
        # insert and the keys are typed as text (finding F-WK in the 2026-12-03 report).
        n.keys("<C-o>", settle=0.03)
        lit(n, "D")
        time.sleep(0.05)


def type_line(n, text):
    for chunk in re.findall(r"\S+\s*|\s+", text):
        lit(n, chunk)
        time.sleep(0.03)


def type_code(n, code):
    """Insert mode must already be active, on an empty line."""
    lines = code.strip("\n").split("\n")
    for i, raw in enumerate(lines):
        line = raw.strip()
        if line:
            type_line(n, line)
        time.sleep(0.08)
        settle_menu_hidden(n, line)
        kill_rest(n)
        if i < len(lines) - 1:
            n.keys("<CR>", settle=0.03)
    n.keys("<Esc>")


def complete(c, n, prefix, want, tag):
    """Type a prefix, wait for `want` in the menu, select it with <C-n>, accept with <CR>.
    Returns ms from the last keystroke to `want` showing up."""
    type_line(n, prefix)
    t0 = time.time()
    got, st = None, {}
    while time.time() - t0 < 10:
        st = n.lua(ITEMS) or {}
        labels = [i["label"].rstrip("?") for i in st.get("items", [])]
        if menu(n) and want in labels:
            got = (time.time() - t0) * 1000
            break
        time.sleep(0.05)
    c.check(got is not None, f"{tag}: {prefix!r} offers {want!r}", st)
    if got is None:
        settle_menu_hidden(n)
        return None
    for _ in range(15):
        st = n.lua(ITEMS)
        sel = st.get("sel")
        if sel and st["items"][sel - 1]["label"].rstrip("?") == want:
            break
        n.keys("<C-n>", settle=0.08)
    n.keys("<CR>", settle=0.4)
    line = n.lua("return vim.api.nvim_get_current_line()")
    c.check(want in line, f"{tag}: accepting inserts {want!r}", line)
    c.note(f"completion {prefix!r} -> {want}: {got:.0f} ms to menu")
    return got


# ---------------------------------------------------------------- probes


def probe_on(n):
    n.lua(PROBE)
    n.lua("_G.__perf.start()")


def probe_take(c, n, label):
    r = n.lua("local r=_G.__perf.stop() _G.__perf.start() return r")
    lat = sorted(r["lat"])
    if not lat:
        return {}
    pct = lambda p: lat[min(len(lat) - 1, int(p * len(lat)))]
    stalls = sorted(r["stalls"])
    out = {"keys": len(lat), "p50": round(pct(.5), 1), "p95": round(pct(.95), 1), "max": round(lat[-1], 1),
           "stalls>50ms": sum(1 for s in stalls if s > 50), "worst_stall": round(stalls[-1], 1) if stalls else 0}
    c.note(f"latency[{label}] " + json.dumps(out))
    c.perf = getattr(c, "perf", {})
    c.perf[label] = out
    return out


def wait_client(n, name, timeout=90):
    t0 = time.time()
    n.wait(f"for _,cl in ipairs(vim.lsp.get_clients({{bufnr=0}})) do if cl.name=='{name}' and cl.initialized then return true end end", timeout, name)
    return (time.time() - t0) * 1000


def errs(n, sev=1):
    return n.lua(f"local o={{}} for _,d in ipairs(vim.diagnostic.get(0,{{severity={sev}}})) do o[#o+1]=(d.lnum+1)..': '..d.message end return o") or []


def wait_diag(n, present, timeout=30):
    cond = "#vim.diagnostic.get(0,{severity=1}) > 0" if present else "#vim.diagnostic.get(0,{severity=1}) == 0"
    n.wait("return " + cond, timeout, f"errors {'appear' if present else 'clear'}")


def save(c, n, label):
    """:w with format-on-save timing (BufWritePre -> BufWritePost)."""
    n.lua("_G.__wt={} vim.api.nvim_create_autocmd('BufWritePre',{once=true,callback=function() _G.__wt.pre=vim.uv.hrtime() end})"
          " vim.api.nvim_create_autocmd('BufWritePost',{once=true,callback=function() _G.__wt.post=vim.uv.hrtime() end})")
    n.keys(":w<CR>", settle=0.2)
    n.wait("return _G.__wt.post ~= nil and not vim.bo.modified", 20, "saved " + label)
    ms = n.lua("return (_G.__wt.post-_G.__wt.pre)/1e6")
    c.note(f"save+format {label}: {ms:.0f} ms")
    c.saves = getattr(c, "saves", []) + [round(ms)]


def new_file(n, path):
    n.keys(f":e {path}<CR>", settle=0.3)
    n.wait(f"return vim.fn.expand('%:p'):find('{path}',1,true) ~= nil", 10, "opened " + path)
    n.keys("i", settle=0.1)


def goto(n, pattern):
    """Search like a person: /pattern<CR>, cursor lands on the match."""
    n.keys("<Esc>")
    lit(n, "/" + pattern)
    time.sleep(0.1)
    # mini.pairs is on in the cmdline (LazyVim `modes.command = true`): `(` `[` `{` and quotes
    # get a closer, so `/Add(` would search `Add()`. Delete it like a person (finding F-PAIRS).
    extra = n.lua("return #vim.fn.getcmdline() - vim.fn.getcmdpos() + 1")
    if extra > 0:
        CMD_PAIRS.append(pattern)
        for _ in range(extra):
            sh(TMUX + ["send-keys", "-t", n.name, "DC"])
            time.sleep(0.03)
    n.keys("<CR>", settle=0.15)
    n.keys(":noh<CR>", settle=0.1)
    found = n.lua("return vim.fn.getline('.')")
    assert pattern.replace("\\", "") in found, f"search /{pattern} did not land on it: {found!r}"


def run(cmd, cwd, env=None):
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=300,
                       env={**os.environ, **(env or {})})
    return r.returncode, (r.stdout + r.stderr)[-1500:]


def finish(c, n):
    c.note(f"menu open at end of line: {len(EOL_MENU)} lines; first 15: {EOL_MENU[:15]}")
    EOL_MENU.clear()
    c.note(f"cmdline searches that needed a pairs closer deleted: {len(CMD_PAIRS)} {CMD_PAIRS}")
    CMD_PAIRS.clear()
    # Regression check for plugins/mini-pairs.lua: nothing auto-closes in the cmdline.
    n.keys("<Esc>")
    lit(n, "/x([{")
    time.sleep(0.2)
    cmd = n.lua("return vim.fn.getcmdline()")
    n.keys("<Esc>", settle=0.1)
    c.check(cmd == "x([{", "mini.pairs is off in the cmdline: `/x([{` stays as typed", cmd)
    bad, _ = errors_in_messages(n)
    c.check(not bad, "no Lua errors in :messages", "\n".join(bad))
    hist = notif_history(n)
    loud = [h for h in hist if (h.get("level") in (4, "error", "ERROR"))]
    c.check(not loud, "no error notifications", json.dumps(loud)[:800])
    warns = [h for h in hist if h.get("level") in (3, "warn", "WARN")]
    if warns:
        c.note("warnings: " + json.dumps(warns)[:800])
    mem = n.lua("return collectgarbage('count')/1024")
    c.note(f"lua heap {mem:.1f} MB")


def neotest_counts(n):
    return n.lua("local nt=require('neotest') for _,id in ipairs(nt.state.adapter_ids()) do "
                 "local c=nt.state.status_counts(id,{buffer=vim.api.nvim_get_current_buf()}) if c then return c end end return {}") or {}


def wait_tests(n, total, timeout=120):
    n.wait("local ok,nt=pcall(require,'neotest') if not ok then return false end "
           "for _,id in ipairs(nt.state.adapter_ids()) do local c=nt.state.status_counts(id,{buffer=vim.api.nvim_get_current_buf()}) "
           f"if c and c.running==0 and (c.passed+c.failed+c.skipped)>={total} then return true end end return false",
           timeout, "tests finished")
    time.sleep(0.5)
    return neotest_counts(n)


def picker_items(n):
    return n.lua("local p=Snacks.picker.get()[1] if not p then return -1 end return #p:items()")


def picker_open(n):
    return n.lua("return #Snacks.picker.get() > 0")


# ---------------------------------------------------------------- Go source (typed)

GO_STORE = r'''
package store

var ErrNotFound = errors.New("task not found")

type Task struct {
ID int `json:"id"`
Title string `json:"title"`
Done bool `json:"done"`
CreatedAt time.Time `json:"created_at"`
}

type Store struct {
mu sync.Mutex
next int
tasks map[int]Task
}

func New() *Store {
return &Store{next: 1, tasks: make(map[int]Task)}
}

func (s *Store) Add(title string) Task {
s.mu.Lock()
defer s.mu.Unlock()
t := Task{ID: s.next, Title: Normalize(title), CreatedAt: time.Now()}
s.tasks[t.ID] = t
s.next++
return t
}

func (s *Store) Get(id int) (Task, error) {
s.mu.Lock()
defer s.mu.Unlock()
t, ok := s.tasks[id]
if !ok {
return Task{}, ErrNotFound
}
return t, nil
}

func (s *Store) Complete(id int) (Task, error) {
s.mu.Lock()
defer s.mu.Unlock()
t, ok := s.tasks[id]
if !ok {
return Task{}, ErrNotFound
}
t.Done = true
s.tasks[id] = t
return t, nil
}

func (s *Store) List() []Task {
s.mu.Lock()
defer s.mu.Unlock()
out := make([]Task, 0, len(s.tasks))
for _, t := range s.tasks {
out = append(out, t)
}
sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
return out
}

func Normalize(title string) string {
'''

GO_STORE_TEST = r'''
package store

import "testing"

func TestAddAndGet(t *testing.T) {
s := New()
created := s.Add("  write tests  ")
got, err := s.Get(created.ID)
if err != nil {
t.Fatalf("Get: %v", err)
}
if got.Title != "write tests" {
t.Errorf("title = %q", got.Title)
}
}

func TestCompleteMissing(t *testing.T) {
s := New()
if _, err := s.Complete(42); err != ErrNotFound {
t.Fatalf("want ErrNotFound, got %v", err)
}
}
'''

GO_HANDLER = r'''
package api

import (
"encoding/json"
"net/http"
"strconv"

"example.com/taskapi/internal/store"
)

type Handler struct {
store *store.Store
}

func NewHandler(s *store.Store) *Handler {
return &Handler{store: s}
}

func (h *Handler) Routes() http.Handler {
mux := http.NewServeMux()
mux.HandleFunc("GET /tasks", h.list)
mux.HandleFunc("POST /tasks", h.create)
mux.HandleFunc("POST /tasks/{id}/done", h.complete)
return mux
}

func (h *Handler) list(w http.ResponseWriter, r *http.Request) {
writeJSON(w, http.StatusOK, h.store.List())
}

func (h *Handler) create(w http.ResponseWriter, r *http.Request) {
var body struct {
Title string `json:"title"`
}
if err := json.NewDecoder(r.Body).Decode(&body); err != nil || body.Title == "" {
http.Error(w, "title required", http.StatusBadRequest)
return
}
writeJSON(w, http.StatusCreated, h.store.Add(body.Title))
}

func (h *Handler) complete(w http.ResponseWriter, r *http.Request) {
id, err := strconv.Atoi(r.PathValue("id"))
if err != nil {
http.Error(w, "bad id", http.StatusBadRequest)
return
}
t, err := h.store.Complete(id)
if err != nil {
http.Error(w, err.Error(), http.StatusNotFound)
return
}
writeJSON(w, http.StatusOK, t)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
w.Header().Set("Content-Type", "application/json")
w.WriteHeader(status)
_ = json.NewEncoder(w).Encode(v)
}
'''

GO_HANDLER_TEST = r'''
package api

import (
"net/http"
"net/http/httptest"
"strings"
"testing"

"example.com/taskapi/internal/store"
)

func TestCreateAndList(t *testing.T) {
srv := httptest.NewServer(NewHandler(store.New()).Routes())
defer srv.Close()
res, err := http.Post(srv.URL+"/tasks", "application/json", strings.NewReader(`{"title":"ship it"}`))
if err != nil {
t.Fatal(err)
}
if res.StatusCode != http.StatusCreated {
t.Fatalf("status = %d", res.StatusCode)
}
}
'''

GO_MAIN = r'''
package main

import (
"log"
"net/http"

"example.com/taskapi/internal/api"
"example.com/taskapi/internal/store"
)

func main() {
h := api.NewHandler(store.New())
log.Println("listening on :8080")
log.Fatal(http.ListenAndServe(":8080", h.Routes()))
}
'''


@test("go/build-task-api")
def _(c):
    fresh(GO)
    clean_bp_store()
    n = c.n = open_nvim(GO, NEG + ["."], env=APP_ENV)
    probe_on(n)

    # --- oil: `nvim .` lands in the oil popup; create the first file from it
    n.wait("return vim.bo.filetype == 'oil'", 15, "oil on nvim .")
    c.check(n.lua("return vim.api.nvim_win_get_config(0).relative ~= ''"), "oil opens as a float on `nvim .`")
    c.shot("oil_start")
    n.keys("o", settle=0.1)
    lit(n, "internal/store/store.go")
    n.keys("<Esc>:w<CR>", settle=0.3)
    n.wait(f"return vim.uv.fs_stat('{GO}/internal/store/store.go') ~= nil", 15, "oil created store.go")
    c.check(os.path.exists(GO + "/internal/store/store.go"), "oil creates nested dirs + file on :w")
    goto(n, "internal")
    n.keys("<CR>", settle=0.4)
    goto(n, "store")
    n.keys("<CR>", settle=0.4)
    goto(n, "store.go")
    n.keys("<CR>", settle=0.6)
    n.wait("return vim.fn.expand('%:t') == 'store.go' and vim.bo.filetype == 'go'", 10, "store.go opened from oil")
    c.check(n.lua("return vim.api.nvim_win_get_config(0).relative == ''"), "file opens in a normal window, popup gone")

    # --- type the store; imports are NOT typed: goimports adds them on save
    lsp_ms = wait_client(n, "gopls")
    c.note(f"gopls ready {lsp_ms:.0f} ms after opening store.go")
    probe_take(c, n, "idle")
    n.keys("i")
    type_code(n, GO_STORE)
    # Normalize: body typed with completion (gopls: auto-import + `name()` with cursor inside)
    n.keys("o", settle=0.1)
    complete(c, n, "return strings.TrimSp", "TrimSpace", "go completion (unimported pkg)")
    lit(n, "title")
    leave_insert(n)
    n.keys("o", settle=0.05)
    lit(n, "}")
    n.keys("<Esc>")
    probe_take(c, n, "go typing")
    c.check('"strings"' in n.lua("return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),'\\n')"),
            "accepting strings.TrimSpace auto-imports \"strings\"")
    save(c, n, "store.go")
    body = open(GO + "/internal/store/store.go").read()
    c.check(all(f'"{p}"' in body for p in ("errors", "sort", "sync", "time")), "goimports adds missing imports on save", body[:400])
    code, out = run([MASON + "/gofumpt", "-l", "."], GO)
    c.check(code == 0 and not out.strip(), "gofumpt-clean after save (indent typed loosely)", out)
    wait_diag(n, False, 30)
    c.shot("store_go")

    # --- diagnostics: break a line, see the error, undo, see it clear
    goto(n, "return t, nil")
    n.keys("wciw", settle=0.05)  # change `t` (Task) to `id` (int)
    lit(n, "id")
    leave_insert(n)
    t0 = time.time()
    wait_diag(n, True, 30)
    c.note(f"type error diagnostic after {(time.time()-t0)*1000:.0f} ms")
    c.check(any("cannot use" in e or "mismatch" in e.lower() for e in errs(n)), "gopls reports the type error", errs(n))
    n.keys("u")
    wait_diag(n, False, 30)
    save(c, n, "store.go (undo)")

    # --- tests, typed, then neotest
    new_file(n, "internal/store/store_test.go")
    type_code(n, GO_STORE_TEST)
    save(c, n, "store_test.go")
    goto(n, "created := s.Add")
    n.keys("<leader>tr")
    cnt = wait_tests(n, 1)
    c.check(cnt.get("passed") == 1 and not cnt.get("failed"), "neotest: run nearest -> TestAddAndGet passes", cnt)
    n.keys("<leader>tt")
    cnt = wait_tests(n, 2)
    c.check(cnt.get("passed") == 2 and not cnt.get("failed"), "neotest: run file -> 2 passed", cnt)
    # break the test on purpose, see it fail inline, fix it
    goto(n, 'write tests" {')
    n.keys("ciw", settle=0.05)  # "write tests" -> "wrong tests"
    lit(n, "wrong")
    leave_insert(n)
    n.keys(":w<CR>", settle=0.3)
    goto(n, "created := s.Add")
    n.keys("<leader>tr")
    cnt = wait_tests(n, 1)
    c.check(cnt.get("failed", 0) >= 1, "neotest: broken test reported failed", cnt)
    c.shot("test_failed")
    n.keys("u:w<CR>", settle=0.3)
    n.keys("<leader>tr")
    time.sleep(1)
    cnt = wait_tests(n, 1)
    c.check(cnt.get("failed", 0) == 0, "neotest: fixed test passes again", cnt)

    # --- debugger on the test
    goto(n, "got, err := s.Get")
    line = n.lua("return vim.fn.line('.')")
    n.keys("<BP>", settle=0.2)
    n.keys("<leader>td")
    s = wait_stopped(n, 60, line=line)
    c.check(s["frame"] and s["frame"]["line"] == line, "debug nearest test stops at the breakpoint", s.get("frame"))
    c.shot("debug_stopped")
    n.keys("<leader>dt")
    n.wait("return require('dap').session() == nil", 20, "debug session ends")
    n.keys("<leader>du", settle=0.3)  # README: panels stay after the session; <leader>du closes them
    n.wait("for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype:find('^dap') then return false end end return true", 10, "debug panels closed")
    c.check(n.lua("return #vim.api.nvim_tabpage_list_wins(0)") == 1, "after closing the debug layout only the editor window remains",
            n.lua("return #vim.api.nvim_tabpage_list_wins(0)"))
    n.keys("<BP>", settle=0.2)

    # --- handler + its test + main, with gd / K / gr / rename across files
    probe_take(c, n, "tests+debug")
    new_file(n, "internal/api/handler.go")
    type_code(n, GO_HANDLER)
    save(c, n, "handler.go")  # internal/api/ did not exist: LazyVim's auto-create-dir
    c.check(os.path.exists(GO + "/internal/api/handler.go"), ":w creates the missing directory")
    new_file(n, "internal/api/handler_test.go")
    type_code(n, GO_HANDLER_TEST)
    save(c, n, "handler_test.go")
    new_file(n, "main.go")
    type_code(n, GO_MAIN)
    save(c, n, "main.go")
    probe_take(c, n, "go typing 2")
    wait_diag(n, False, 30)

    goto(n, "New()")  # lands on New in store.New()
    n.keys("K", settle=0.2)
    n.wait("for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative~='' then return true end end", 10, "hover float")
    c.check(True, "K opens hover on store.New")
    c.shot("hover")
    n.keys("<Esc>")
    t0 = time.time()
    n.keys("gd", settle=0.2)
    n.wait("return vim.fn.expand('%:t') == 'store.go'", 10, "gd -> store.go")
    c.note(f"gd across packages {(time.time()-t0)*1000:.0f} ms")
    c.check(n.lua("return vim.api.nvim_get_current_line()").startswith("func New"), "gd lands on func New")

    goto(n, ") Add(")
    n.keys("w", settle=0.05)
    t0 = time.time()
    n.keys("gr", settle=0)
    n.wait("return #Snacks.picker.get() > 0 and #Snacks.picker.get()[1]:items() >= 2", 15, "references picker")
    c.note(f"gr to first results {(time.time()-t0)*1000:.0f} ms")
    time.sleep(0.3)
    # declaration excluded on purpose (usages only, like JetBrains): test + handler
    c.check(picker_items(n) == 2, "gr lists Add's 2 usages (test + handler)", picker_items(n))
    c.shot("references")
    n.keys("<Esc>", settle=0.1)
    n.keys("<Esc>", settle=0.1)
    n.keys("<leader>cr", settle=0.4)
    n.keys("<C-u>", settle=0.05)
    lit(n, "Create")
    n.keys("<CR>", settle=0.8)
    n.keys(":wa<CR>", settle=0.5)
    n.wait("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].modified then return false end end return true", 15, "all saved")
    files = {f: open(GO + f).read() for f in ("/internal/store/store.go", "/internal/store/store_test.go", "/internal/api/handler.go")}
    c.check(all(".Create(" in v or ") Create(" in v for v in files.values()) and not any(".Add(" in v for v in files.values()),
            "<leader>cr renames Add -> Create across 3 files", {k: ".Add(" in v for k, v in files.items()})

    # --- pickers
    n.keys("<leader>ff", settle=0.4)
    lit(n, "handler_test")
    n.wait("local p=Snacks.picker.get()[1] return p and #p:items() >= 1", 10, "file picker match")
    n.keys("<CR>", settle=0.5)
    n.wait("return vim.fn.expand('%:t') == 'handler_test.go'", 10, "picked file opens")
    n.keys("<leader>/", settle=0.4)
    lit(n, "ErrNotFound")
    n.wait("local p=Snacks.picker.get()[1] return p and #p:items() >= 3", 15, "grep results")
    c.check(picker_items(n) >= 3, "<leader>/ grep finds ErrNotFound uses", picker_items(n))
    n.keys("<Esc>", settle=0.1)
    n.keys("<Esc>", settle=0.1)

    # --- gitsigns on a committed file
    run(["git", "add", "-A"], GO)
    run(["git", "-c", "user.email=e2e@local", "-c", "user.name=e2e", "commit", "-qm", "api"], GO)
    n.keys(":e internal/store/store.go<CR>", settle=0.3)
    n.keys("gg", settle=0.05)
    goto(n, "func New")
    n.keys("O", settle=0.05)
    lit(n, "// New returns an empty store.")
    n.keys("<Esc>")
    hunk = "local d=vim.b.gitsigns_status_dict return d and (d.added or 0) >= 1"
    try:
        n.wait(hunk, 6, "gitsigns hunk")
        seen = True
    except Exception:
        seen = False
    # store.go was opened while untracked. With attach_to_untracked = false gitsigns never
    # looked at it again after a commit made outside Neovim (finding F-GS); fixed 2026-12-03 by
    # setting it to true in git.lua. This check fails on the old setting.
    c.check(seen, "gitsigns shows the hunk in a buffer opened before its first commit (F-GS)")
    # Reopening must still work too (the old workaround; :e! was never enough).
    n.keys("u:w<CR>:bd<CR>", settle=0.4)
    n.keys(":e internal/store/store.go<CR>", settle=0.8)
    goto(n, "func New")
    n.keys("O", settle=0.05)
    lit(n, "// New returns an empty store.")
    n.keys("<Esc>")
    n.wait(hunk, 10, "gitsigns hunk after reopen")
    c.check(True, "after :bd + reopen gitsigns marks the new line as added")
    n.keys("u")
    probe_take(c, n, "navigation")

    # --- outside Neovim: it builds, vets and passes
    for cmd in (["go", "build", "./..."], ["go", "vet", "./..."], ["go", "test", "./..."]):
        code, out = run(cmd, GO)
        c.check(code == 0, f"`{' '.join(cmd)}` passes", out)
    c.check(getattr(c, "saves", []) and max(c.saves) < 1500, "every save+format under 1.5 s", getattr(c, "saves", []))
    finish(c, n)


# ---------------------------------------------------------------- TS / TSX source (typed)

TS_TASKS = r'''
export const APP_NAME = "tasks";

export type Priority = 'low' | 'medium' | 'high';

export interface Task {
id: number;
title: string;
priority: Priority;
done: boolean;
}

export function createTask(id: number, title: string, priority: Priority = 'medium'): Task {
return { id, title: title.trim(), priority, done: false };
}

export function toggleTask(task: Task): Task {
return { ...task, done: !task.done };
}

export function sortByPriority(tasks: Task[]): Task[] {
const rank: Record<Priority, number> = { high: 0, medium: 1, low: 2 };
return [...tasks].sort((a, b) => rank[a.priority] - rank[b.priority]);
}
'''

TS_TEST = r'''
import { describe, expect, it } from 'vitest';
import { createTask, sortByPriority, toggleTask } from './tasks';

describe('tasks', () => {
it('trims the title', () => {
expect(createTask(1, '  hi  ').title).toBe('hi');
});

it('toggles done', () => {
expect(toggleTask(createTask(1, 'a')).done).toBe(true);
});

it('sorts by priority', () => {
const tasks = [createTask(1, 'a', 'low'), createTask(2, 'b', 'high')];
expect(sortByPriority(tasks).map((t) => t.id)).toEqual([2, 1]);
});
});
'''

# The first line of the component body is typed with completion (useState auto-import).
TS_LIST_HEAD = r'''
import type { Task } from './tasks';
import { toggleTask } from './tasks';

type Props = {
initial: Task[];
};

export function TaskList({ initial }: Props) {
'''

TS_LIST_BODY = r'''
const open = tasks.filter((t) => !t.done).length;

return (
<section className="task-list">
<h2>Tasks ({open} open)</h2>
<ul>
{tasks.map((task) => (
<li key={task.id} onClick={() => setTasks(tasks.map((t) => (t.id === task.id ? toggleTask(t) : t)))}>
{task.done ? <s>{task.title}</s> : task.title}
</li>
))}
</ul>
</section>
);
}
'''

TS_APP_HEAD = r'''
import { createTask } from './tasks';

const seed = [createTask(1, 'Plan sprint', 'high'), createTask(2, 'Write docs', 'low')];

export default function App() {
return (
<main>
<h1>Task board</h1>
'''

TS_APP_TAIL = r'''
</main>
);
}
'''


@test("ts/build-react-app")
def _(c):
    fresh(TS)
    n = c.n = open_nvim(TS, NEG + ["package.json"], env=APP_ENV)
    probe_on(n)

    new_file(n, "src/tasks.ts")
    lsp_ms = wait_client(n, "vtsls")
    c.note(f"vtsls ready {lsp_ms:.0f} ms after opening tasks.ts")
    probe_take(c, n, "idle")
    type_code(n, TS_TASKS)
    probe_take(c, n, "ts typing")
    save(c, n, "tasks.ts")
    body = open(TS + "/src/tasks.ts").read()
    c.check("APP_NAME = 'tasks'" in body, "prettierd applies .prettierrc (double -> single quotes) on save", body[:120])

    # diagnostics
    goto(n, "title.trim()")
    n.keys("ciw", settle=0.05)
    lit(n, "42")
    n.keys("<Esc>")
    t0 = time.time()
    wait_diag(n, True, 30)
    c.note(f"type error diagnostic after {(time.time()-t0)*1000:.0f} ms")
    c.check(len(errs(n)) >= 1, "vtsls reports the type error", errs(n))
    n.keys("u")
    wait_diag(n, False, 30)
    save(c, n, "tasks.ts (undo)")

    # vitest via neotest
    new_file(n, "src/tasks.test.ts")
    type_code(n, TS_TEST)
    save(c, n, "tasks.test.ts")
    goto(n, "toggles done")
    n.keys("<leader>tr")
    cnt = wait_tests(n, 1)
    c.check(cnt.get("passed", 0) >= 1 and not cnt.get("failed"), "neotest-vitest: run nearest passes", cnt)
    n.keys("<leader>tt")
    cnt = wait_tests(n, 3)
    c.check(cnt.get("passed") == 3 and not cnt.get("failed"), "neotest-vitest: run file -> 3 passed", cnt)

    # TSX component: useState via completion (auto-import from react), autotag while typing JSX
    new_file(n, "src/TaskList.tsx")
    type_code(n, TS_LIST_HEAD)
    n.keys("o", settle=0.1)
    lit(n, "const [tasks, setTasks] = ")
    complete(c, n, "useSta", "useState", "tsx completion (auto-import)")
    type_line(n, "<Task[]>(initial);")
    settle_menu_hidden(n)
    kill_rest(n)
    n.keys("<CR>", settle=0.05)
    type_code(n, TS_LIST_BODY)
    probe_take(c, n, "tsx typing")
    buf = n.lua("return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),'\\n')")
    c.check("from 'react'" in buf or 'from "react"' in buf, "accepting useState auto-imports it from react", buf[:300])
    c.check("</Task[]>" not in buf, "autotag does not close a TS generic `<Task[]>` as a tag", buf)
    emmet = n.lua("return #vim.lsp.get_clients({bufnr=0, name='emmet_ls'})")
    c.check(emmet == 0, "emmet_ls is not attached in TSX (docs: HTML only)", emmet)
    save(c, n, "TaskList.tsx")
    c.shot("tasklist_tsx")

    new_file(n, "src/App.tsx")
    type_code(n, TS_APP_HEAD)
    # A never-saved buffer sits in tsserver's inferred project, which cannot see the other
    # files in src/, so project auto-imports are missing until the first :w (finding F-TSNEW).
    n.keys("o", settle=0.1)
    lit(n, "<TaskLi")
    t0, offered = time.time(), False
    while time.time() - t0 < 4 and not offered:
        offered = "TaskList" in [i["label"] for i in (n.lua(ITEMS) or {}).get("items", [])]
        time.sleep(0.1)
    c.check(offered, "[known F-TSNEW] project component offered in a never-saved new file")
    n.keys("<Esc>", settle=0.05)
    n.keys("<Esc>dd:w<CR>", settle=0.8)  # workaround: save once
    n.keys("o", settle=0.1)
    lit(n, "<")
    complete(c, n, "TaskLi", "TaskList", "tsx component completion (auto-import)")
    type_line(n, " initial={seed} />")
    settle_menu_hidden(n)
    kill_rest(n)
    n.keys("<CR>", settle=0.05)
    type_code(n, TS_APP_TAIL)
    save(c, n, "App.tsx")
    buf = open(TS + "/src/App.tsx").read()
    c.check("from './TaskList'" in buf, "component completion adds the ./TaskList import", buf[:300])
    wait_diag(n, False, 40)

    # gd / K / rename across files
    goto(n, "<TaskList")
    n.keys("l", settle=0.05)
    n.keys("gd", settle=0.3)
    n.wait("return vim.fn.expand('%:t') == 'TaskList.tsx'", 10, "gd -> TaskList.tsx")
    c.check(True, "gd on <TaskList> jumps to the component")
    goto(n, "toggleTask(t)")
    n.keys("K", settle=0.2)
    n.wait("for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative~='' then return true end end", 10, "hover float")
    c.shot("hover_ts")
    n.keys("<Esc>")
    def rename_to(name):
        n.keys("<leader>cr", settle=0.4)
        n.keys("<C-u>", settle=0.05)
        lit(n, name)
        n.keys("<CR>", settle=1.0)
        n.keys(":wa<CR>", settle=0.6)
        n.wait("for _,b in ipairs(vim.api.nvim_list_bufs()) do if vim.bo[b].modified then return false end end return true", 15, "all saved")
        return {f: open(TS + "/src/" + f).read() for f in ("tasks.ts", "tasks.test.ts", "TaskList.tsx")}

    # from the definition: must reach every file
    n.keys(":e src/tasks.ts<CR>", settle=0.4)
    goto(n, "function toggleTask")
    n.keys("w", settle=0.05)
    srcs = rename_to("flipTask")
    c.check(all("flipTask" in v and "toggleTask" not in v for v in srcs.values()),
            "<leader>cr on the definition renames toggleTask -> flipTask across 3 files", {k: "toggleTask" in v for k, v in srcs.items()})
    # from a usage in another file: tsserver's useAliasesForRenames (default on) only aliases the
    # import there and leaves the definition alone (finding F-TSALIAS)
    n.keys(":e src/TaskList.tsx<CR>", settle=0.4)
    goto(n, "flipTask(t)")
    srcs = rename_to("swapTask")
    c.check("swapTask" in srcs["tasks.ts"],
            "[known F-TSALIAS] <leader>cr on a usage renames the definition too (not just an import alias)",
            srcs["TaskList.tsx"].splitlines()[2])
    probe_take(c, n, "navigation")

    # outside Neovim: prettier-clean, typechecks, tests pass
    for f in ("tasks.ts", "tasks.test.ts", "TaskList.tsx", "App.tsx"):
        p = f"{TS}/src/{f}"
        r = subprocess.run([MASON + "/prettierd", p], input=open(p).read(), capture_output=True, text=True, cwd=TS)
        c.check(r.stdout == open(p).read(), f"{f} is already prettier-formatted (format on save ran)", r.stderr[-300:])
    for cmd in (["npx", "tsc", "--noEmit"], ["npx", "vitest", "run"]):
        code, out = run(cmd, TS)
        c.check(code == 0, f"`{' '.join(cmd)}` passes", out)
    c.check(getattr(c, "saves", []) and max(c.saves) < 1500, "every save+format under 1.5 s", getattr(c, "saves", []))
    finish(c, n)


if __name__ == "__main__":
    if "--setup" in sys.argv:
        setup()
        sys.exit(0)
    only = [a for a in sys.argv[1:] if not a.startswith("-")] or None
    run_all(int(os.environ.get("REPEAT", "1")), only, out="results_realdev.json")
