"""Which end of a wsl.exe leaves a distribution awake? No Openbar."""
import subprocess as sp, sys, time, pathlib, base64
D = "Ubuntu-24.04"; part = sys.argv[1]
W = lambda *a: sp.run(["wsl.exe", *a], capture_output=True).stdout.decode("utf8", "replace")
def sleeps(what, secs=70):
    t = time.time()
    while D in W("--list", "--running", "--quiet") and time.time() - t < secs: time.sleep(2)
    up = D in W("--list", "--running", "--quiet"); print(f"{what}: {'STILL UP' if up else 'asleep'} after {time.time()-t:.0f} s", flush=True)
    if up: print(W("-d", D, "-u", "root", "--exec", "bash", "-c", "ps -eo pid,ppid,sid,etimes,wchan:20,tty,user,args --forest | grep -v systemd"), flush=True); W("--terminate", D); time.sleep(3)
LOADER = 'IFS= read -r s; eval "$(printf %s "$s" | base64 -d)"'
code = base64.b64encode(pathlib.Path("Resources/remote-agent.sh").read_bytes().replace(b"\r", b"")) + b"\n"
def link(mode):
    c = sp.Popen(["wsl.exe", "-d", D, "--exec", "sh", "-c", LOADER], stdin=sp.PIPE, stdout=sp.PIPE); c.stdin.write(code + mode.encode() + b"\n"); c.stdin.flush(); return c
def cold(): W("--terminate", D); time.sleep(3)
def tab(): return sp.Popen(["wsl.exe", "-d", D, "--cd", "/home/ada/shop", "--", "bash", "-lc", "claude 'Run the checkout tests'"], creationflags=sp.CREATE_NEW_CONSOLE)
nomodel = lambda: W("-d", D, "--exec", "pkill", "-f", "rig/[m]odel.py")
for turn in range(2):
    cold()
    if part in ("agent wsl", "relay app"):
        c = link(part); time.sleep(12); c.stdin.close(); c.kill(); sleeps(part + " ended as Openbar does")
    if part == "both":
        c = [link("agent wsl"), link("relay app")]; time.sleep(12)
        for x in c: x.stdin.close(); x.kill()
        sleeps("both")
    if part == "tab-killed":
        c = tab(); time.sleep(20); nomodel(); c.kill(); sleeps("a claude tab killed")
    if part == "tab-exit":
        c = tab(); time.sleep(20); nomodel(); W("-d", D, "--exec", "pkill", "-x", "claude"); c.wait(20); sleeps("a claude tab that ended")
