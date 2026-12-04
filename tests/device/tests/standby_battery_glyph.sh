# Owner 2026-12-02: on a charger the standby screen's battery glyph showed an outlined tick in an empty battery. It is
# now filled like on battery, with the tick cut into the fill in black, and a little larger (24 x 16.5 dp, the N9's
# proportion to the clock). The phone is on USB, so it is charging; the glyph is the block's top row.
on0=$(sh_ settings get secure etesian_standby_on)
sh_ settings put secure etesian_standby_on 1
sh_ svc power stayon false   # the harness keeps the screen on; standby needs it to sleep
# full on a charger (the tick), whatever the real battery is doing; reset at the end
mark() { sh_ logcat -c; sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind standby >/dev/null; sleep 1.5
  sh_ logcat -d -s EtesianStandbyTest:I | grep -o "mark=[a-z]*" | tail -1 | cut -d= -f2; }
sh_ dumpsys battery set ac 1; sh_ dumpsys battery set status 5; sh_ dumpsys battery set level 100
for k in 1 2 3 4 5; do [ "$(mark)" = tick ] && break; done   # the launcher has seen it before the screen goes off
sh_ input keyevent HOME; sleep 1; sh_ input keyevent SLEEP; sleep 5
dens=$(sh_ wm density | grep -o "[0-9]*" | tail -1)
G=$(adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('RGB'); w,h=im.size; px=im.load()
lit=lambda x,y: max(px[x,y])>100
rows=[y for y in range(h) if any(lit(x,y) for x in range(0,w,2))]
if not rows: print('none'); sys.exit()
# the glyph: the first band of lit rows shaped like a battery (wider than tall); a Do Not Disturb icon may sit above it
bands=[]; y=0
while y < len(rows):
    a=b=rows[y]
    while y+1 < len(rows) and rows[y+1]==b+1: y+=1; b=rows[y]
    bands.append((a,b)); y+=1
for y0,y1 in bands:
    xs=[x for yy in range(y0,y1+1) for x in range(w) if lit(x,yy)]; x0,x1=min(xs),max(xs)
    if 1.2 < (x1-x0+1)/(y1-y0+1) < 1.9: break
# inside the outline (3 dp in), the share of lit pixels and whether black ones are there (the tick)
d=$dens/160; i=int(3*d)
# inside the fill only: past the outline and its black gap (5 of the glyph's 22 units), whatever sub-pixel spot the block drifted to
u=(y1-y0+1)/22; f=int(5*u+0.5)
inner=[max(px[x,y]) for y in range(y0+f,y1-f+1) for x in range(x0+f,x1-int(3*u)-f+1)]
fill=sum(1 for v in inner if v>100)/max(1,len(inner)); dark=sum(1 for v in inner if v<40)/max(1,len(inner))
# the status bar's strip (top 40 dp) above the block, which drifts against burn-in: nothing lit there (the privacy dot's pin)
top=sum(1 for y in range(0,min(int(40*d),bands[0][0]-2)) for x in range(0,w,2) if lit(x,y))
print(y1-y0+1, round(fill,2), round(dark,2), round(d,2), top)")
shot standby_battery_tick; echo "       glyph: height fill dark density, lit px in the status strip = $G"
set -- $G; gh=$1; gf=$2; gd=$3; gdn=$4; gtop=$5
check "on a charger the glyph is filled" 'python3 -c "import sys; sys.exit(0 if $gf > 0.5 else 1)"'
# as thin as the N9's: its tick covers 7% of the fill (n9-ref/billboard/user-standby.png); the first try was 0.3
check "with a thin black tick cut into the fill, as on the N9" 'python3 -c "import sys; sys.exit(0 if 0.04 < $gd < 0.13 else 1)"'
# Owner 2026-12-02 ("you get icons from the top status menu"): SystemUI's privacy dot (Lineage's location pin, the system's
# location use) showed over the standby screen; it now hides while the screen is not interactive. Only a real
# location use lights it (appops from the shell does not), so this guards whatever is lit at the time.
check "no status icons over the standby screen" '[ "$gtop" -eq 0 ]'
check "it is 16.5 dp tall" 'python3 -c "import sys; sys.exit(0 if abs($gh - 16.5*$gdn) <= 2*$gdn else 1)"'
# Owner 2026-12-04 (photo of the N9): charging and not full, a plug sits in the battery; the tick is only for full on a
# charger. The battery is set from the shell (dumpsys battery), then reset.
# the dark share inside the glyph and how it spreads: a plug's prongs reach right of the middle at two heights
glyph_dark() { adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('RGB'); w,h=im.size; px=im.load()
lit=lambda x,y: max(px[x,y])>100
rows=[y for y in range(h) if any(lit(x,y) for x in range(0,w,2))]
bands=[]; y=0
while y < len(rows):
    a=b=rows[y]
    while y+1 < len(rows) and rows[y+1]==b+1: y+=1; b=rows[y]
    bands.append((a,b)); y+=1
for y0,y1 in bands:
    xs=[x for yy in range(y0,y1+1) for x in range(w) if lit(x,yy)]; x0,x1=min(xs),max(xs)
    if 1.2 < (x1-x0+1)/(y1-y0+1) < 1.9: break
d=$dens/160; i=int(3*d)
cells=[(x,y) for y in range(y0+i,y1-i) for x in range(x0+i,x1-int(4*d))]
dark=[(x,y) for x,y in cells if max(px[x,y])<40]
# the plug's two prongs: on one column right of centre, two separate dark runs
cx=int(x0+(x1-x0)*0.62); col=[max(px[cx,y])<40 for y in range(y0+i,y1-i)]
runs=sum(1 for k in range(1,len(col)) if col[k] and not col[k-1])
print(round(len(dark)/max(1,len(cells)),2), runs)"; }
sh_ dumpsys battery set ac 1; sh_ dumpsys battery set status 2; sh_ dumpsys battery set level 90; sleep 2
for k in 1 2 3 4 5; do m=$(mark); [ "$m" = plug ] && break; done
check "charging at 90%: the mark is a plug" '[ "$m" = plug ]'
wake; sh_ input keyevent SLEEP; sleep 5   # the power key leaves standby, so the next one starts with the new battery
set -- $(glyph_dark); runs=$2; shot standby_battery_plug
check "the plug is drawn: its two prongs ($runs dark runs right of centre)" '[ "$runs" -ge 2 ]'
sh_ dumpsys battery set status 5; sh_ dumpsys battery set level 100; sleep 2
check "full on the charger: the mark is the tick" '[ "$(mark)" = tick ]'
sh_ dumpsys battery set ac 0; sh_ dumpsys battery set usb 0; sh_ dumpsys battery set status 3; sh_ dumpsys battery set level 70; sleep 2
check "on battery: no mark" '[ -z "$(mark)" ]'
sh_ dumpsys battery reset
sh_ svc power stayon true; wake; sh_ wm dismiss-keyguard
if [ "$on0" = null ]; then sh_ settings delete secure etesian_standby_on >/dev/null; else sh_ settings put secure etesian_standby_on $on0; fi
