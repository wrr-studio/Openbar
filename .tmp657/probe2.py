import subprocess as sp, os, time, sys, json, pathlib, tempfile
D="Ubuntu-24.04"; part=sys.argv[1]; here=pathlib.Path(__file__).parent; out=pathlib.Path("out"); out.mkdir(exist_ok=True)
def run(a,**k): s=time.time(); r=sp.run(a,capture_output=True,timeout=120,**k); return r.returncode,r.stdout.decode("utf8","replace"),r.stderr.decode("utf8","replace"),round(time.time()-s,2)
def running(): return run(["wsl.exe","--list","--running","--quiet"])
def inside(c,user=None): return run(["wsl.exe","-d",D]+(["-u",user] if user else [])+["--exec","sh","-c",c])[1]
def watch(t,every,ask):
    s=time.time(); log=[]
    while time.time()-s<t:
        on=D in ask(); 
        if not log or log[-1][1]!=on: log.append((round(time.time()-s),on))
        time.sleep(every)
    return log
if part.startswith("idle"):
    print("wslconfig:",run(["cmd","/c","type %USERPROFILE%\\.wslconfig"])[1])
    inside("true"); q=None
    if part=="idle-link": q=sp.Popen(["wsl.exe","-d",D,"--exec","cat"],stdin=-1,stdout=-1)
    every=60 if part=="idle-none" else 2
    if part=="idle-none": time.sleep(70); print("after 70 s unwatched:",running())
    else: print(part,watch(75,every,lambda:running()[1]))
    if q:
        s=time.time(); q.stdin.close(); q.wait(); print("let go; then",watch(60,2,lambda:running()[1]))
    run(["wsl.exe","--shutdown"]); print("after shutdown:",running()); time.sleep(3); print("still:",running())
    q=sp.Popen(["wsl.exe","-d",D,"--exec","cat"],stdin=-1,stdout=-1,stderr=-1); time.sleep(5)
    s=time.time(); sp.Popen(["wsl.exe","--terminate",D]); 
    for _ in range(20): print(round(time.time()-s,2),q.poll(),repr(running()[1])); time.sleep(.15)
    print("said:",q.stdout.read(),q.stderr.read())
if part=="names":
    run(["wsl.exe","--export",D,"u.tar"])
    for n in ("My Box","Żółw","-odd","a.b_c-1","One"):
        r=run(["wsl.exe","--import",n,os.path.abspath("d%d"%len(os.listdir("."))),"u.tar"]+(["--version","1"] if n=="One" else [])); print("import",n,r)
        print(" run",run(["wsl.exe","-d",n,"--exec","sh","-c","id -un; uname -r; grep drvfs /proc/mounts; cut -d' ' -f1-22 /proc/self/stat; mkfifo /tmp/f && echo fifo; tr '\\0' '\\n' < /proc/self/environ | head -30"]))
    # names the registry may hold from older installers
    import winreg
    k=winreg.OpenKey(winreg.HKEY_CURRENT_USER,r"Software\Microsoft\Windows\CurrentVersion\Lxss"); ids=[winreg.EnumKey(k,i) for i in range(winreg.QueryInfoKey(k)[0])]
    for i in ids:
        s=winreg.OpenKey(k,i,0,winreg.KEY_ALL_ACCESS)
        try: name=winreg.QueryValueEx(s,"DistributionName")[0]
        except OSError: print("no name",i); continue
        if name=="a.b_c-1":
            for new in ("My Box","Żółw 中"):
                winreg.SetValueEx(s,"DistributionName",0,winreg.REG_SZ,new); print("renamed",new,run(["wsl.exe","-d",new,"--exec","id","-un"]),running())
    print(run(["wsl.exe","--list","--verbose"]))
    print("plain bytes:",sp.run(["wsl.exe","--list","--running","--quiet"],capture_output=True,env={a:b for a,b in os.environ.items() if a!="WSL_UTF8"}).stdout)
if part=="tabs":
    def con(pid,*a):
        f=str(out/("c%d.json"%time.time_ns())); sp.run([sys.executable,str(here/"console_probe.py"),str(pid),*a,f],creationflags=0x08000000); return json.loads(open(f).read())
    def shot(n): sp.run(["powershell","-NoProfile","-Command","Add-Type -AssemblyName System.Windows.Forms,System.Drawing;$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;$i=New-Object System.Drawing.Bitmap $b.Width,$b.Height;[System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$i.Save('"+str((out/(n+".png")).resolve())+"')"])
    for f in ("raw.py",): sp.run(["wsl.exe","-d",D,"--exec","sh","-c","cat > /tmp/"+f],input=(here/f).read_bytes().replace(b"\r\n",b"\n"))
    print("wt:",run(["where","wt"])[1:3],run(["powershell","-NoProfile","-Command","Get-AppxPackage *WindowsTerminal* | select -Expand PackageFullName; (Get-Command wt -ea 0).Source"])[1:3])
    for n in ("one","two"): sp.Popen(["cmd","/c","wt","-w","ob","nt","wsl.exe","-d",D,"--exec","python3","/tmp/raw.py",n]); time.sleep(3)
    sp.Popen(["wsl.exe","-d",D,"--exec","python3","/tmp/raw.py","three"],creationflags=0x10)
    time.sleep(4); shot("tabs")
    print(inside("ps -eo pid,tty,args | grep raw.py; for p in $(pgrep -f raw.py); do echo $p $(readlink /proc/$p/fd/0) $(tr '\\0' '\\n' < /proc/$p/environ | grep -e WT_ -e WSLENV -e TERM | tr '\\n' ' '); done"))
    ps=json.loads(run(["powershell","-NoProfile","-Command","Get-CimInstance Win32_Process | ? Name -match 'wsl.exe|WindowsTerminal|OpenConsole|conhost' | select ProcessId,ParentProcessId,Name,CommandLine | ConvertTo-Json"])[1])
    for p in ps:
        if p["Name"]=="wsl.exe": p["title"]=con(p["ProcessId"],"title")
        print(p)
    pts={}
    for l in inside("for p in $(pgrep -x python3); do echo $(readlink /proc/$p/fd/0) $(tr '\\0' ' ' < /proc/$p/cmdline); done").splitlines():
        w=l.split()
        if len(w)>2 and "raw.py" in l: pts[w[-1]]=w[0]
    print("pts",pts)
    wsls=[p["ProcessId"] for p in ps if p["Name"]=="wsl.exe"]
    for name,tty in pts.items():
        s=time.time(); inside("printf '\\033]0;%%s\\007' mark-%s > %s"%(name,tty)); t1=time.time()-s
        hits=[]
        for _ in range(10):
            hits=[p for p in wsls if con(p,"title").get("title")=="mark-"+name]
            if hits: break
        print("mark",name,tty,"wrote in",round(t1,2),"found",hits,round(time.time()-s,2))
        for h in hits[:1]:
            print(" typed",con(h,"type",json.dumps("\x1b[200~ż two\nlines 😀\x1b[201~"))); time.sleep(.3); print(" typed",con(h,"type",json.dumps("\r"))); con(h,"settitle","back "+name)
            time.sleep(.5); print(" got",inside("od -c /tmp/raw-"+name)); print(" title",con(h,"title"))
    shot("typed")
