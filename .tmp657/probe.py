import subprocess, os, time, sys, json, base64, hashlib, threading, winreg, ctypes
D="Ubuntu-24.04"
def run(args, env=None, inp=None, t=60):
    e=dict(os.environ); e.update(env or {})
    s=time.time()
    try: r=subprocess.run(args, env=e, input=inp, capture_output=True, timeout=t)
    except subprocess.TimeoutExpired as x: return None, x.stdout or b"", x.stderr or b"", t
    return r.returncode, r.stdout, r.stderr, time.time()-s
def show(name,*a,**k):
    r=run(*a,**k); print(f"## {name}: code={r[0]} {r[3]:.2f}s\n   out={r[1][:600]!r}\n   err={r[2][:400]!r}", flush=True); return r
def running():
    r=run(["wsl.exe","--list","--running","--quiet"],{"WSL_UTF8":"1"}); return r[0], r[1].decode("utf8","replace").split()
env0={k:v for k,v in os.environ.items()}
print("WSL_UTF8 in env:", os.environ.get("WSL_UTF8"))
os.environ.pop("WSL_UTF8",None)
show("list quiet plain",["wsl.exe","--list","--quiet"])
show("list quiet utf8",["wsl.exe","--list","--quiet"],{"WSL_UTF8":"1"})
show("running plain",["wsl.exe","--list","--running","--quiet"])
show("running utf8",["wsl.exe","--list","--running","--quiet"],{"WSL_UTF8":"1"})
show("list verbose",["wsl.exe","--list","--verbose"],{"WSL_UTF8":"1"})
# registry
def lxss():
    k=winreg.OpenKey(winreg.HKEY_CURRENT_USER,r"Software\Microsoft\Windows\CurrentVersion\Lxss")
    print("default", winreg.QueryValueEx(k,"DefaultDistribution"))
    i=0
    while True:
        try: n=winreg.EnumKey(k,i)
        except OSError: break
        i+=1; s=winreg.OpenKey(k,n); vals={}; j=0
        while True:
            try: a,b,_=winreg.EnumValue(s,j)
            except OSError: break
            vals[a]=b if len(str(b))<200 else "..."; j+=1
        print(n,json.dumps(vals,default=str))
lxss()
LOADER='IFS= read -r s; eval "$(printf %s "$s" | base64 -d)"'
script=b'echo "HOME=$HOME USER=$USER LANG=$LANG a=$1"; id -un; while IFS= read -r l; do echo "got:$l"; done; echo end'
b=base64.b64encode(script)+b"\n"
show("loader exec",["wsl.exe","-d",D,"--exec","sh","-c",LOADER],inp=b+b"one two\n\xc4\x85 $x `y` \"q\"\n")
# raw command line as Rust builds it
import ctypes
cl='wsl.exe -d '+D+' --exec sh -c "IFS= read -r s; eval \\"$(printf %s \\"$s\\" | base64 -d)\\""'
print(cl); r=subprocess.run(cl,input=b+b"x\n",capture_output=True); print("rust-style:",r)
# bytes through
blob=os.urandom(3_000_000)+bytes(range(256))*64
r=run(["wsl.exe","-d",D,"--exec","cat"],inp=blob); print("## bytes intact both ways:", r[1]==blob, len(r[1]), f"{r[3]:.2f}s")
r=run(["wsl.exe","-d",D,"--exec","sha256sum"],inp=blob); print("## sha", r[1].split()[0].decode()==hashlib.sha256(blob).hexdigest())
# a link's start and round trip
ts=[]
for _ in range(5):
    s=time.time(); p=subprocess.Popen(["wsl.exe","-d",D,"--exec","cat"],stdin=-1,stdout=-1); p.stdin.write(b"a\n"); p.stdin.flush(); p.stdout.readline(); t1=time.time()-s
    s=time.time(); p.stdin.write(b"b\n"); p.stdin.flush(); p.stdout.readline(); ts.append((round(t1,3),round(time.time()-s,4))); p.stdin.close(); p.wait()
print("## start, round trip:",ts)
def inside(c): return run(["wsl.exe","-d",D,"--exec","sh","-c",c])[1].decode()
# the Linux side ends with the Windows side: stdin closed, and killed
for how in ("close","kill"):
    p=subprocess.Popen(["wsl.exe","-d",D,"--exec","sh","-c","echo up; exec sleep 98765" if how=="x" else "echo up; while read l; do :; done; echo bye > /tmp/ended-"+how],stdin=-1,stdout=-1,creationflags=0x08000000)
    print(p.stdout.readline()); 
    if how=="close": p.stdin.close()
    else: subprocess.run(["taskkill","/F","/PID",str(p.pid)],capture_output=True)
    time.sleep(3); print("##",how,"ps:",inside("ls /tmp/ended-* 2>&1; ps -eo pid,args | grep 'read l' | grep -v grep"), "rc", p.poll())
# tree under wsl.exe
p=subprocess.Popen(["wsl.exe","-d",D,"--exec","cat"],stdin=-1,stdout=-1,creationflags=0x08000000); time.sleep(1)
print(subprocess.run(["powershell","-NoProfile","-Command","Get-CimInstance Win32_Process | ? Name -match 'wsl|vmmem' | select ProcessId,ParentProcessId,Name,ExecutablePath,CommandLine | fl | Out-String -Width 400"],capture_output=True,text=True).stdout)
# a name that isn't there, a stopped one
show("unknown name",["wsl.exe","-d","Nope","--exec","true"],{"WSL_UTF8":"1"})
# names with spaces and non-Latin letters
run(["wsl.exe","--export",D,"u.tar"],t=300)
for n in ("My Box","Żółw","-odd"):
    r=show("import "+n,["wsl.exe","--import",n,os.path.abspath("d"+str(abs(hash(n)))),"u.tar"],{"WSL_UTF8":"1"},t=300)
    show("run in "+n,["wsl.exe","-d",n,"--exec","id","-un"],{"WSL_UTF8":"1"})
r=show("import v1",["wsl.exe","--import","One",os.path.abspath("done"),"u.tar","--version","1"],{"WSL_UTF8":"1"},t=300)
show("run v1",["wsl.exe","-d","One","--exec","sh","-c","uname -r; grep drvfs /proc/mounts; cat /proc/self/stat"],{"WSL_UTF8":"1"})
show("list verbose",["wsl.exe","--list","--verbose"],{"WSL_UTF8":"1"})
show("running utf16",["wsl.exe","--list","--running","--quiet"])
# idle: link open keeps it, link gone lets go
p.stdin.close(); p.wait()
for how in ("no link","link"):
    inside("true"); q=None
    if how=="link": q=subprocess.Popen(["wsl.exe","-d",D,"--exec","cat"],stdin=-1,stdout=-1)
    s=time.time(); log=[]
    while time.time()-s<100:
        on=D in running()[1]
        if not log or log[-1][1]!=on: log.append((round(time.time()-s),on))
        time.sleep(3)
    print("## idle with",how,log, flush=True)
    if q: q.stdin.close(); q.wait()
run(["wsl.exe","--shutdown"])
show("running after shutdown utf8",["wsl.exe","--list","--running","--quiet"],{"WSL_UTF8":"1"})
show("running after shutdown utf16",["wsl.exe","--list","--running","--quiet"])
time.sleep(2); print("still stopped:", running())
p=subprocess.Popen(["wsl.exe","-d",D,"--exec","cat"],stdin=-1,stdout=-1,stderr=-1); time.sleep(4)
s=time.time(); threading.Thread(target=lambda: run(["wsl.exe","--terminate",D])).start(); p.wait(); print("link ends after terminate in",round(time.time()-s,2),"rc",p.returncode,p.stderr.read(), running())
