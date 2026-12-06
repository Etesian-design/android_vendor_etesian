# 2026-12-06: every labelled button on the phone, whichever library made it, has the N9 look (frameworks/base
# EtesianButtonLook, hooked in android.widget.Button). Settings' network reset page: its main button comes from the
# setup wizard's library (setupcompat), drawn by the app in its accent colour, so it must be the Etesian accent pill.
unlock; sh_ am start -W -n com.android.settings/.SubSettings -e :settings:show_fragment com.android.settings.ResetNetwork >/dev/null; sleep 3
shot button_look
sh_ uiautomator dump /sdcard/u.xml >/dev/null
B=$(sh_ cat /sdcard/u.xml | grep -o 'text="Reset settings"[^>]*bounds="[^"]*"' | grep -o 'bounds="[^"]*"' | grep -o '[0-9]*' | tr '\n' ' ')
read x1 y1 x2 y2 <<< "$B"
check "the button is there" '[ -n "$x2" ]'
A exec-out screencap -p > /tmp/button_look.png
px() { python3 -I -c "
import sys,zlib,struct
d=open('/tmp/button_look.png','rb').read(); i=8; w=h=0; raw=b''
while i<len(d):
    n,t=struct.unpack('>I4s',d[i:i+8]); c=d[i+8:i+8+n]; i+=12+n
    if t==b'IHDR': w,h=struct.unpack('>II',c[:8]); bpp=4 if c[9]==6 else 3
    if t==b'IDAT': raw+=c
raw=zlib.decompress(raw); st=w*bpp+1; img=bytearray(); prev=bytearray(st-1)
for y in range(h):
    f=raw[y*st]; line=bytearray(raw[y*st+1:(y+1)*st])
    for x in range(len(line)):
        a=line[x-bpp] if x>=bpp else 0; b=prev[x]; c=prev[x-bpp] if x>=bpp else 0
        if f==1: line[x]=(line[x]+a)&255
        elif f==2: line[x]=(line[x]+b)&255
        elif f==3: line[x]=(line[x]+(a+b)//2)&255
        elif f==4:
            p=a+b-c; pa,pb,pc=abs(p-a),abs(p-b),abs(p-c)
            line[x]=(line[x]+(a if pa<=pb and pa<=pc else b if pb<=pc else c))&255
    img+=line; prev=line
x,y=int(sys.argv[1]),int(sys.argv[2]); o=(y*w+x)*bpp; print(img[o],img[o+1],img[o+2])" "$1" "$2"; }
# the middle of the rounded start, clear of the label, halfway down: the accent (#4591FF) give or take the lighting
read r g b <<< "$(px $((x1 + (y2-y1)/3)) $(((y1+y2)/2)))"
check "filled with the Etesian accent ($r,$g,$b)" '[ $b -gt 200 ] && [ $r -lt 110 ] && [ $g -gt 110 ] && [ $g -lt 180 ]'
# squircle-half ends: the button's own top-left corner is not filled
read r g b <<< "$(px $((x1 + 8)) $((y1 + 6)))"
check "round ends, not square corners ($r,$g,$b)" '[ $b -lt 120 ]'
home; lock
