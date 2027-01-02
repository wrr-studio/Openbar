"""What keeps a distribution up after its last wsl.exe, Openbar not there at all?"""
import subprocess as sp, sys, time
D = "Ubuntu-24.04"; part = sys.argv[1]
W = lambda *a: sp.run(["wsl.exe", *a], capture_output=True).stdout.decode("utf8", "replace")
def sleeps(what, secs=100):
    t = time.time()
    while D in W("--list", "--running", "--quiet") and time.time() - t < secs: time.sleep(2)
    up = D in W("--list", "--running", "--quiet"); print(f"{what}: {'STILL UP' if up else 'asleep'} after {time.time()-t:.0f} s", flush=True)
    if up: print(W("-d", D, "-u", "root", "--exec", "ps", "-eo", "pid,ppid,sid,etimes,tty,user,args", "--forest"), flush=True); W("--terminate", D)
if part == "plain": W("-d", D, "--exec", "true"); sleeps("nothing")
if part == "login": W("-d", D, "--", "bash", "-lc", "true"); sleeps("a login shell (starts the stand-in model)")
if part == "nomodel": W("-d", D, "--", "bash", "-lc", "true"); W("-d", D, "--exec", "pkill", "-f", "rig/[m]odel.py"); sleeps("the model killed")
if part == "claude":
    c = sp.Popen(["wsl.exe", "-d", D, "--cd", "/home/ada/shop", "--", "bash", "-lc", "claude -p 'Say hello'"]); time.sleep(25); W("-d", D, "--exec", "pkill", "-f", "rig/[m]odel.py"); c.kill(); sleeps("claude ran")
