"""After a link like Openbar's ends, which wsl.exe / wslhost.exe stay, whose children, and for how long?"""
import psutil, subprocess as sp, sys, time
D = "Ubuntu-24.04"; T0 = time.time()
def look():
    r = []
    for p in psutil.process_iter(["pid", "ppid", "name"]):
        if p.info["name"].lower() in ("wsl.exe", "wslhost.exe"):
            try: line = " ".join(p.cmdline())
            except Exception as e: line = type(e).__name__
            try: parent = psutil.Process(p.info["ppid"]).name()
            except Exception: parent = "GONE"
            r.append(f"{p.info['name']}({p.info['pid']}<-{p.info['ppid']}:{parent}) {line[-130:]}")
    return sorted(r)
def watch(secs):
    last = None; end = time.time() + secs
    while time.time() < end:
        now = look()
        if now != last: print(f"[{time.time()-T0:6.2f}]", *now, sep="\n   ", flush=True); last = now
        time.sleep(.02)
for how in ("kill", "close", "tab"):
    print("=====", how, flush=True)
    cmd = ["wsl.exe", "-d", D, "--exec", "sh", "-c", "cat; : base64"] if how != "tab" else ["wsl.exe", "-d", D, "--", "sleep", "300"]
    c = sp.Popen(cmd, stdin=sp.PIPE, stdout=sp.PIPE); watch(6)
    print(f"[{time.time()-T0:6.2f}] ends", flush=True)
    if how == "close": c.stdin.close()
    else: c.kill()
    c.wait(); watch(12)
