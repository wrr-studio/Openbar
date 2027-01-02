"""live.py <openbar.exe> <flow|sleep|codex|before>: the real app, WSL, Claude Code and Codex, on a stand-in model."""
import signal, ctypes, json, os, pathlib, subprocess as sp, sys, time, urllib.request, websocket
exe, part = str(pathlib.Path(sys.argv[1]).resolve()), sys.argv[2]
here = pathlib.Path(__file__).parent; out = pathlib.Path("out").resolve(); out.mkdir(exist_ok=True)
D = "Ubuntu-24.04"; A = f"wsl::{D}"; T0 = time.time(); results = []; shots = [0]
def say(*x): print(f"[{time.time()-T0:6.1f}]", *x, flush=True)
def tell(x):
    try: sp.run(["gh", "api", "-X", "POST", f"repos/{os.environ['GITHUB_REPOSITORY']}/statuses/{os.environ['GITHUB_SHA']}", "-f", "state=pending", "-f", f"context=live-{part}", "-f", f"description={time.time()-T0:.0f}s {x}"[:130]], capture_output=True, timeout=20)
    except Exception: pass
def check(what, ok, more=""): results.append((what, bool(ok))); say("ok  " if ok else "FAIL", what, f"[{more}]" if more != "" else "")
def run(a, inp=None, t=300): r = sp.run(a, capture_output=True, input=inp, timeout=t, env=dict(os.environ, WSL_UTF8="1")); return (r.stdout + r.stderr).decode("utf8", "replace").strip()
def inside(c, user="ada"): return run(["wsl.exe", "-d", D, "-u", user, "--exec", "bash", "-c", c])
def running(): return D in run(["wsl.exe", "--list", "--running", "--quiet"])
def shot(n):
    shots[0] += 1; f = str(out / f"{shots[0]:02d}-{n}.png")
    sp.run(["powershell", "-NoProfile", "-Command", "Add-Type -AssemblyName System.Windows.Forms,System.Drawing;$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;$i=New-Object System.Drawing.Bitmap $b.Width,$b.Height;[System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$i.Save('" + f + "')"], capture_output=True)
def until(what, f, t=30):
    end = time.time() + t
    while time.time() < end:
        try: r = f()
        except (KeyError, TypeError, IndexError): r = None
        if r: return r
        time.sleep(.2)
    shot("never"); say("NEVER", what, "| rows", json.dumps(rows())[:1800] if page else "", "| island", (island.js("document.body.innerText") or "")[:600] if page else ""); raise RuntimeError("never: " + what)
u32 = ctypes.windll.user32
def front(): b = ctypes.create_unicode_buffer(300); u32.GetWindowTextW(u32.GetForegroundWindow(), b, 300); return b.value

class Page:
    def __init__(s, word):
        def find():
            try: l = json.load(urllib.request.urlopen("http://127.0.0.1:9333/json", timeout=2))
            except OSError: return None
            return next((t["webSocketDebuggerUrl"] for t in l if word in t["url"]), None)
        end = time.time() + 60; url = None
        while not url and time.time() < end: url = find(); time.sleep(.3)
        if not url: shot("no-page"); raise SystemExit("no page " + word)
        s.ws = websocket.create_connection(url, timeout=30, suppress_origin=True); s.n = 0
    def js(s, code):
        s.n += 1; s.ws.send(json.dumps({"id": s.n, "method": "Runtime.evaluate", "params": {"expression": f"(async()=>JSON.stringify(await ({code})))()", "returnByValue": True, "awaitPromise": True}}))
        while True:
            r = json.loads(s.ws.recv())
            if r.get("id") == s.n:
                x = r.get("result", {})
                if "exceptionDetails" in x: return "ERR " + json.dumps(x["exceptionDetails"])[:300]
                v = x.get("result", {}).get("value"); return json.loads(v) if isinstance(v, str) else None
    def click(s, sel, text="", t=20):
        until(f"click {sel} {text}", lambda: s.js(f"(()=>{{const e=[...document.querySelectorAll({json.dumps(sel)})].find(e=>e.getBoundingClientRect().height>0&&!e.disabled&&(!{json.dumps(text)}||(e.innerText+'|'+(e.getAttribute('aria-label')||'')).includes({json.dumps(text)})));if(!e)return false;e.click();return true}})()") is True, t); time.sleep(.6)
    def text(s): return s.js("document.body.innerText") or ""
page = island = settings = None
def invoke(cmd, **a): r = island.js(f"window.__TAURI_INTERNALS__.invoke({json.dumps(cmd)},{json.dumps(a)}).catch(e=>'ERR '+JSON.stringify(e))"); say("invoke", cmd, json.dumps(a)[:110], "->", json.dumps(r)[:260]); return r
def rows(): return island.js("(window.__snap?window.__snap.sessions:[]).filter(s=>!s.ended)") or []
def row(folder): return next((r for r in rows() if (r.get("cwd") or "").endswith("/" + folder)), None)
def status():
    r = island.js(f"window.__TAURI_INTERNALS__.invoke('sessions_remote_hosts_status',{{hosts:['{A}']}})"); return r[0] if isinstance(r, list) and r else {}
def state(): return (status().get("state") or {}).get("state")
def toggle(): island.js("window.__TAURI_INTERNALS__.invoke('plugin:event|emit_to',{target:{kind:'WebviewWindow',label:'island'},event:'island://toggle',payload:null})"); time.sleep(1.3)
def show(folder=None):
    """The island open on its sessions, or on one of them."""
    if not island.js("[...document.querySelectorAll('.s-row,.s-detail-page,.s-empty,.s-list')].some(e=>e.getBoundingClientRect().height>0)"):
        toggle(); island.js("(()=>{const e=[...document.querySelectorAll('button')].find(e=>(e.getAttribute('aria-label')||e.innerText||'').includes('Sessions'));e&&e.click()})()"); time.sleep(1)
    if folder:
        island.js("(()=>{const e=document.querySelector('.s-back');e&&e.click()})()"); time.sleep(.8)
        name = row(folder)["name"]; island.js(f"(()=>{{const e=[...document.querySelectorAll('.s-queue-row button,.s-row')].find(e=>e.innerText.includes({json.dumps(name)}));e&&e.click()}})()"); time.sleep(1.2)
def start(prefs):
    global page, island
    d = pathlib.Path(os.environ["APPDATA"]) / "com.openbar.island"; d.mkdir(parents=True, exist_ok=True); (pathlib.Path.home() / ".claude/sessions").mkdir(parents=True, exist_ok=True)
    (d / "settings.json").write_text(json.dumps({"onboarded": True, "island": {"festive": "never"}, "sessions": dict({"previews": True}, **prefs)}))
    for h in ("HKLM", "HKCU"): run(["reg", "add", h + r"\Software\Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments", "/v", pathlib.Path(exe).name, "/t", "REG_SZ", "/d", "--remote-debugging-port=9333 --remote-allow-origins=*", "/f"])
    os.environ.update(OPENBAR_STATS_URL="http://127.0.0.1:9", OPENBAR_UPDATE_SERVER="http://127.0.0.1:9", DO_NOT_TRACK="1", RUST_BACKTRACE="1")
    os.startfile(exe); time.sleep(4); island = Page("island.html"); page = True
    island.js("window.__TAURI_INTERNALS__.invoke('plugin:event|listen',{event:'sessions://snapshot',target:{kind:'Any'},handler:window.__TAURI_INTERNALS__.transformCallback(e=>{window.__snap=e.payload})})")
def tab(folder, command, bare=False, window="ob"):
    path = folder if folder.startswith("/") else "/home/ada/" + folder
    sp.Popen(["cmd", "/c", "wt", "-w", window, "nt", "wsl.exe", *([] if bare else ["-d", D]), "--cd", path, "--", "bash", "-lc", command]); time.sleep(.5)
def asks(folder, t=45): return until(f"{folder} asks", lambda: (row(folder) or {}).get("permission"), t)
def log(): return inside("cat ~/rig/model.jsonl")
def wrote(f): return "12 passed" in inside(f"cat ~/{f}/test-output.txt 2>&1")
def sha(): return inside("sha256sum ~/.claude/settings.json; stat -c %a ~/.claude/settings.json")
def step(name, f):
    say("=====", name)
    try: f()
    except Exception as e: check(name, False, repr(e)[:300])
ON = {"wslEnabled": True, "wslDistributions": [{"name": D}]}

def set_up_by_hand():
    global settings
    before = sha(); say("settings before", before); run(["wsl.exe", "--terminate", D]); time.sleep(2)
    invoke("open_settings", page="sessions", section="wsl"); settings = Page("settings.html"); time.sleep(2); u32.MoveWindow(u32.FindWindowW(None, "Openbar \u2014 Settings"), 420, 40, 1100, 960, True); time.sleep(1); shot("settings-off")
    check("the section shows, off", "WSL" in settings.text() and not running())
    settings.js("(()=>{const e=[...document.querySelectorAll('[role=switch]')].find(e=>e.getAttribute('aria-label')==='WSL');e.scrollIntoView({block:'start'});e.click()})()"); time.sleep(1.5)
    settings.click("button", "Add"); until("added", lambda: "Set up" in settings.text(), 20); time.sleep(1); shot("settings-added")
    check("a stopped one says so and stays stopped", "Not running" in settings.text() and not running(), state())
    settings.click("button", "Set up"); time.sleep(.5); shot("settings-confirm"); check("Set up asks first and says it starts it", "starts it for a moment" in settings.text())
    settings.click("button", "Set up"); until("hooks are in", lambda: "openbar-wsl-hook" in inside("cat ~/.claude/settings.json"), 40)
    until("the button turns", lambda: "Remove hooks" in settings.text(), 20); time.sleep(1); shot("settings-set-up"); say("backup:", inside("ls -la ~/.claude ~/.openbar")); return before
def flow():
    start({}); kept = {}
    def one(): kept["sha"] = set_up_by_hand()
    step("set up", one)
    if state() is None: return
    def allow():
        t = time.time(); tab("shop", "claude 'Run the checkout tests'"); r = until("shop is listed", lambda: row("shop"), 60); say("listed after", round(time.time() - t, 1), "s:", json.dumps({k: r.get(k) for k in ("remote", "phase", "acceptsReplies", "model", "host", "hostName", "cwd")}))
        asks("shop"); show(); shot("allow-row"); show("shop"); shot("allow-card"); check("the distribution's name is on it", D in island.text())
        island.click(".s-button.is-allow"); until("the command ran", lambda: wrote("shop"), 20); check("Allow", True)
        until("the turn ends", lambda: row("shop")["phase"] in ("finished", "idle"), 20); r = row("shop"); say("model, tokens:", r.get("model"), r.get("tokens"), r.get("usage"), r.get("cost")); shot("allowed")
    step("Allow", allow)
    def deny():
        tab("docs", "claude 'Run the checkout tests'", bare=True); asks("docs"); show("docs"); island.click(".s-button.is-deny"); until("the turn goes on", lambda: not row("docs").get("permission"), 20); time.sleep(3); check("Deny", not wrote("docs"))
    step("Deny, from a bare wsl tab", deny)
    def reply():
        for folder in ("shop", "docs"):
            said = f"zażółć {folder}\nsecond line 😀"; r = invoke("sessions_reply", sessionId=row(folder)["id"], text=said, images=[]); time.sleep(3)
            check("reply reaches the plain tab of " + folder, json.dumps("Noted: " + said)[1:-1] in json.dumps(inside("cat ~/.claude/projects/-home-ada-" + folder + "/*.jsonl | tail -n 40 | python3 -c 'import sys,json;[print(json.dumps(json.loads(l),ensure_ascii=False)) for l in sys.stdin]'")) or said.split("\n")[0] in inside(f"cat ~/.claude/projects/-home-ada-{folder}/*.jsonl"), r)
        show("shop"); shot("replied")
    step("reply in a plain tab", reply)
    def picture():
        f = str(out / "01-settings-off.png"); r = invoke("sessions_reply", sessionId=row("shop")["id"], text="What is in this picture?", images=[f]); until("the picture arrives", lambda: '"type": "image"' in log() , 20); check("picture in a reply", True, r)
    step("picture", picture)
    def question():
        invoke("sessions_reply", sessionId=row("shop")["id"], text="Which currency?", images=[]); until("the question", lambda: (row("shop") or {}).get("permission"), 20); show("shop"); shot("question")
        island.click(".s-options button,.s-option", "Euro"); until("the answer", lambda: "Euro" in json.dumps([m for m in log().splitlines() if "tool_result" in m][-1:]), 20); check("question answered", True)
    step("question", question)
    def plan():
        tab("/mnt/c/code/app", "claude --permission-mode plan 'Plan gift cards for the shop'"); time.sleep(12); say("tools:", inside("cut -c1-900 ~/rig/tools.txt | tail -2")); asks("app"); r = row("app"); check("a folder on C: is known by its Windows name", r.get("windowsFolder") == r"C:\code\app", r.get("windowsFolder")); show("app"); shot("plan")
        say("tools:", inside("cut -c1-900 ~/rig/tools.txt | tail -3")); island.click(".s-button.is-allow"); until("the plan is taken", lambda: not (row("app") or {}).get("permission"), 20); time.sleep(2); check("plan approved", "approved" in log().splitlines()[-1].lower() or "approved" in log().lower()); shot("plan-after")
    step("plan", plan)
    def tmux():
        tab("api", "bash /home/ada/rig/tmux.sh"); asks("api"); show("api"); island.click(".s-button.is-allow"); until("it ran", lambda: wrote("api"), 20); until("ends", lambda: row("api")["phase"] in ("finished", "idle"), 20)
        r = invoke("sessions_reply", sessionId=row("api")["id"], text="hello tmux ż\nline two", images=[]); until("the reply", lambda: "hello tmux ż" in inside("cat ~/.claude/projects/-home-ada-api/*.jsonl"), 15); check("reply in tmux", True, r)
    step("tmux", tmux)
    def opens():
        show(); shot("all-sessions"); toggle()
        for folder in ("shop", "docs", "api", "app"):
            invoke("open_settings", page="about"); time.sleep(1); was = front(); r = invoke("sessions_open", sessionId=row(folder)["id"]); time.sleep(1.5); shot("open-" + folder)
            tty = inside(f"for p in $(pgrep -x claude); do [ \"$(readlink /proc/$p/cwd | sed 's,.*/,,')\" = {folder} ] && readlink /proc/$p/fd/0; done | head -1"); dev = inside("tmux list-clients -F '#{client_tty}' | head -1") if folder == "api" else tty
            inside(f"printf '\\033]0;tab of {folder}\\007' > {dev}"); time.sleep(.3); got = front(); check("Open " + folder, r == "opened" and got == "tab of " + folder, f"{was!r} -> {got!r} {tty}")
        inside("tmux detach-client -s api"); time.sleep(2); invoke("open_settings", page="about"); time.sleep(1); r = invoke("sessions_open", sessionId=row("api")["id"]); time.sleep(3); check("Open a detached tmux", inside("tmux list-clients | wc -l") == "1", r); shot("open-detached")
    step("Open", opens)
    def removed():
        settings.js("document.querySelector('[data-section=wsl]')&&document.querySelector('[data-section=wsl]').scrollIntoView()"); invoke("open_settings", page="sessions", section="wsl"); time.sleep(1); shot("settings-connected"); settings.click("button", "Remove hooks"); time.sleep(.5); shot("settings-remove"); settings.click("button", "Remove hooks")
        until("hooks are out", lambda: "openbar" not in inside("cat ~/.claude/settings.json"), 20); check("Remove leaves the file as it was", sha() == kept["sha"], sha())
    step("Remove", removed)
def sleep():
    start(ON); until("set up", lambda: state() in ("notRunning", "resting", "connected"), 30); invoke("sessions_remote_hosts_change", alias=A, install=True); run(["wsl.exe", "--terminate", D])
    def stopped():
        seen = []
        for _ in range(45): seen.append(running()); time.sleep(1)
        check("a stopped one stays stopped", not any(seen[3:]), f"{seen.count(True)} of {len(seen)}"); check("and says so", state() == "notRunning", status())
    step("stopped", stopped)
    def shutdown():
        t = time.time(); tab("shop", "claude 'Run the checkout tests'"); until("listed", lambda: row("shop"), 60); listed = time.time() - t; asks("shop"); say("listed", round(listed, 1)); show("shop"); shot("before-shutdown")
        tell("before --shutdown"); sp.run(["wsl.exe", "--shutdown"]); tell("after --shutdown"); t = time.time(); until("its session leaves", lambda: not row("shop"), 30); gone = time.time() - t; until("not running", lambda: state() == "notRunning", 10); shot("after-shutdown")
        check("wsl --shutdown with a request waiting", status().get("failure") is None, f"gone after {gone:.1f} s, {status()}"); seen = []
        for _ in range(25): seen.append(running()); time.sleep(1)
        check("it isn't started again", not any(seen), seen.count(True))
    step("shutdown", shutdown)
    def idle():
        tell("idle: a tab")
        tab("shop", "claude 'Run the checkout tests'", window="idle"); time.sleep(6); say("model:", inside("tail -5 ~/rig/model.err")); asks("shop"); say("before:\n" + inside("ps -eo pid,ppid,pgid,sid,etimes,tty,user,args --forest | grep -v systemd | cut -c1-170", "root")); say("windows:", run(["powershell", "-NoProfile", "-Command", "Get-CimInstance Win32_Process | ? { $_.Name -match 'wsl|ubuntu' } | % { \"$($_.ProcessId)<-$($_.ParentProcessId) $($_.Name) $($_.CreationDate) $($_.CommandLine)\" }"])); inside("pkill -f rig/[m]odel.py"); tell("closing the tab"); say("closed:", run(["powershell", "-NoProfile", "-Command", "$t = (Get-Process WindowsTerminal).Id; Get-CimInstance Win32_Process -Filter \"Name='wsl.exe'\" | Where-Object { $t -contains $_.ParentProcessId } | ForEach-Object { $_.CommandLine; Stop-Process -Force $_.ProcessId }"])); t = time.time(); until("the session leaves", lambda: not row("shop"), 30); say("left after", round(time.time() - t, 1)); last = None
        tell("tab closed")
        while running() and time.time() - t < 280:
            if state() != last: last = state(); say("state", last, round(time.time() - t))
            time.sleep(2)
        tell(f"over, running: {running()}")
        if running(): say("inside:\n" + inside("ps -eo pid,ppid,pgid,sid,etimes,tty,user,args --forest | cut -c1-200", "root"))
        check("an idle one sleeps with Openbar running", not running(), f"{time.time()-t:.0f} s after its last session, {state()}")
    step("idle", idle)
def codex():
    start(ON); until("looked at", lambda: state() in ("notRunning", "resting", "connected"), 30); invoke("sessions_remote_hosts_change", alias=A, install=True)
    def one():
        tab("web", "codex 'Run the checkout tests'"); until("the thread is listed", lambda: row("web"), 60); say(json.dumps({k: row("web").get(k) for k in ("id", "remote", "provider", "hostName", "phase", "acceptsReplies")})); asks("web"); show("web"); shot("codex-card"); check("Codex carries the distribution's name", D in island.text())
        island.click(".s-button.is-allow"); until("it ran", lambda: wrote("web"), 25); check("Codex Allow", True); until("ends", lambda: row("web")["phase"] in ("finished", "idle"), 20)
        r = invoke("sessions_reply", sessionId=row("web")["id"], text="hello codex ż", images=[]); until("the reply", lambda: "hello codex ż" in json.dumps([json.loads(l) for l in log().splitlines()], ensure_ascii=False), 15); check("Codex reply", True, r); time.sleep(2); shot("codex-replied")
        tab("docs", "sleep 300"); time.sleep(2); invoke("open_settings", page="about"); time.sleep(1); r = invoke("sessions_open", sessionId=row("web")["id"]); time.sleep(1.5); dev = inside("for p in $(pgrep -x codex); do readlink /proc/$p/fd/0; done | grep pts | head -1"); inside(f"printf '\\033]0;tab of web\\007' > {dev}"); time.sleep(.3); check("Codex Open", r == "opened" and front() == "tab of web", f"{front()!r} {dev}"); shot("codex-open")
    step("codex", one)
    say("processes:", inside("ps -eo pid,ppid,tty,user,args | grep -v ' ps ' | cut -c1-150"))
def noapp():
    run(["wsl.exe", "--terminate", D]); time.sleep(5)
    tab("shop", "claude 'Run the checkout tests'"); time.sleep(20); tell("before --shutdown"); sp.run(["wsl.exe", "--shutdown"]); tell("after --shutdown"); seen = []
    for _ in range(25): seen.append(running()); time.sleep(1)
    tell("idle: a tab"); tab("shop", "claude 'Run the checkout tests'", window="idle"); time.sleep(15); inside("pkill -f rig/[m]odel.py"); tell("closing the tab")
    say("closed:", run(["powershell", "-NoProfile", "-Command", "$t = (Get-Process WindowsTerminal).Id; Get-CimInstance Win32_Process -Filter \"Name='wsl.exe'\" | Where-Object { $t -contains $_.ParentProcessId } | ForEach-Object { $_.CommandLine; Stop-Process -Force $_.ProcessId }"])); tell("tab closed"); t = time.time()
    while running() and time.time() - t < 280: time.sleep(2)
    tell(f"over, running: {running()}"); check("asleep without Openbar", not running(), f"{time.time()-t:.0f} s")
def before():
    start({}); tab("shop", "claude 'Run the checkout tests'"); time.sleep(20); show(); shot("before"); say(json.dumps(rows())[:400]); say(island.text()[:500]); invoke("open_settings", page="sessions", section="containers"); time.sleep(3); shot("before-settings")

say(run(["wsl.exe", "-d", D, "--exec", "id", "-un"]), run(["wsl.exe", "--list", "--verbose"]), "|", inside("bash -lc 'claude --version; codex --version; tmux -V'")); run(["taskkill", "/IM", "wslsettings.exe", "/F"]); run(["powershell", "-NoProfile", "-Command", "Set-DisplayResolution -Width 1920 -Height 1080 -Force; (New-Object -ComObject Shell.Application).MinimizeAll()"])
import faulthandler, threading
def stuck():
    say("STUCK"); faulthandler.dump_traceback(open(out / "stuck.txt", "w"), all_threads=True); say(open(out / "stuck.txt").read()[:6000]); (out / "tasks.txt").write_bytes(sp.run(["powershell", "-NoProfile", "-Command", "Get-CimInstance Win32_Process | Select ProcessId,ParentProcessId,CommandLine | Format-Table -Wrap | Out-String -Width 300"], stdout=sp.PIPE, timeout=40).stdout); os._exit(3)
w = threading.Timer(540, stuck); w.daemon = True; w.start()
signal.signal(signal.SIGINT, signal.SIG_IGN); signal.signal(signal.SIGBREAK, signal.SIG_IGN)
try: {"flow": flow, "sleep": sleep, **{f"sleep{i}": sleep for i in range(1, 9)}, **{f"noapp{i}": noapp for i in range(1, 9)}, "codex": codex, "before": before}[part]()
except BaseException as e: check("the run", False, repr(e)[:400]); shot("error")
logs = pathlib.Path(os.environ["LOCALAPPDATA"]) / "com.openbar.island/logs"
for f in logs.glob("*"): (out / ("app-" + f.name + ".txt")).write_bytes(f.read_bytes())
try: (out / "model.jsonl").write_text("\n".join(l[-6000:] for l in log().splitlines()), "utf8")
except Exception: pass
bad = [w for w, ok in results if not ok]; say(f"{len(results)-len(bad)} of {len(results)} ok; failed: {bad}"); sp.run(["taskkill", "/IM", pathlib.Path(exe).name, "/F"], capture_output=True); os._exit(1 if bad else 0)
