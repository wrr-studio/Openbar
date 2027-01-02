"""con.py <pid> title | settitle <t> | type <json>: in the console of a process, as Openbar's helper does."""
import ctypes, sys, json
from ctypes import wintypes as w
k=ctypes.WinDLL("kernel32",use_last_error=True); u=ctypes.WinDLL("user32")
pid=int(sys.argv[1]); k.FreeConsole()
if not k.AttachConsole(pid): open(sys.argv[-1],"w").write(json.dumps({"error":ctypes.get_last_error()})); sys.exit(1)
b=ctypes.create_unicode_buffer(1024); k.GetConsoleTitleW(b,1024); r={"title":b.value}
if sys.argv[2]=="settitle": k.SetConsoleTitleW(sys.argv[3])
if sys.argv[2]=="type":
    class KE(ctypes.Structure): _fields_=[("down",w.BOOL),("n",w.WORD),("vk",w.WORD),("sc",w.WORD),("ch",w.WCHAR),("st",w.DWORD)]
    class IR(ctypes.Structure): _fields_=[("t",w.WORD),("k",KE)]
    k.CreateFileW.restype=w.HANDLE
    h=k.CreateFileW("CONIN$",0xC0000000,3,None,3,0,None)
    text=json.loads(sys.argv[3]); recs=[]
    units=text.encode("utf-16-le"); units=[chr(units[i]|units[i+1]<<8) for i in range(0,len(units),2)]
    for c in units:
        for d in (1,0): recs.append(IR(1,KE(d,1,13 if c=="\r" else 0,0,c,0)))
    a=(IR*len(recs))(*recs); n=w.DWORD(); off=0
    while off<len(recs):
        ok=k.WriteConsoleInputW(w.HANDLE(h),ctypes.byref(a,off*ctypes.sizeof(IR)),len(recs)-off,ctypes.byref(n)); off+=n.value
        if not ok or not n.value: break
    r["typed"]=off
open(sys.argv[-1],"w").write(json.dumps(r))
