"""How often does each way of ending a wsl.exe leave an orphan /init and a wslhost.exe?"""
import subprocess as sp, sys, time, pathlib, base64, psutil
D = "Ubuntu-24.04"
W = lambda *a: sp.run(["wsl.exe", *a], capture_output=True).stdout.decode("utf8", "replace")
LOADER = 'IFS= read -r s; eval "$(printf %s "$s" | base64 -d)"'
code = base64.b64encode(pathlib.Path("Resources/remote-agent.sh").read_bytes().replace(b"\r", b"")) + b"\n"
def link(mode):
    c = sp.Popen(["wsl.exe", "-d", D, "--exec", "sh", "-c", LOADER], stdin=sp.PIPE, stdout=sp.PIPE); c.stdin.write(code + mode.encode() + b"\n"); c.stdin.flush(); return c
def orphans(): return int(W("-d", D, "-u", "root", "--exec", "bash", "-c", "ps -eo ppid,args | grep -c '^ *1 /init$'").strip() or 0)
def hosts():
    n = 0
    for p in psutil.process_iter(["ppid", "name"]):
        if p.info["name"].lower() == "wslhost.exe" and not psutil.pid_exists(p.info["ppid"]): n += 1
    return n
def close(c):
    try: c.stdin.close()
    except OSError: pass
def wait(c, s):
    t = time.time()
    try: c.wait(s); return time.time() - t
    except sp.TimeoutExpired: return None
def now(c): close(c); c.kill(); c.wait()
def killed(c): c.kill(); c.wait(); close(c)
took = []
def gentle(c): close(c); took.append(wait(c, 5)); c.kill(); c.wait()
keeper = sp.Popen(["wsl.exe", "-d", D, "--exec", "sleep", "3000"]); time.sleep(4)
part = sys.argv[1]; end = {"now": now, "killed": killed, "gentle": gentle}[part]
was = (orphans(), hosts()); print("start", was, flush=True)
for mode in ("agent wsl", "relay app"):
    for delay in (.3, 3):
        for _ in range(3):
            c = [link(mode) for _ in range(6)]; time.sleep(delay)
            for x in c: end(x)
        time.sleep(2); got = (orphans(), hosts()); print(f"{part}: {mode}, {delay} s old, 18 ended: orphan init +{got[0]-was[0]}, orphan wslhost +{got[1]-was[1]}", flush=True); was = got
if took: print("took", sorted(round(t, 2) if t is not None else 99 for t in took))
print(W("-d", D, "-u", "root", "--exec", "bash", "-c", "ps -eo pid,ppid,sid,wchan:24,args | grep '/init$' | head -20"))
keeper.kill(); t = time.time()
while D in W("--list", "--running", "--quiet") and time.time() - t < 60: time.sleep(2)
print(part, "then the distribution is", "STILL UP" if D in W("--list", "--running", "--quiet") else "asleep", f"after {time.time()-t:.0f} s")
