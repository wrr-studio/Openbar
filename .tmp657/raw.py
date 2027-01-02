import sys,tty,os,time
tty.setraw(0); f=open("/tmp/raw-"+sys.argv[1],"ab",0); os.write(1,b"\x1b[?2004h\x1b]0;tab "+sys.argv[1].encode()+b"\x07ready "+sys.argv[1].encode())
while True: f.write(os.read(0,65536))
