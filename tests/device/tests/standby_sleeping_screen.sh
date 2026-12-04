# Owner 2026-12-02: the standby screen gets Symbian's Sleeping Screen (and Lumia Glance Background) features: clock styles
# (round dot-matrix pixels, a ring of dots), night hours (a red clock, or the screen off), a big animated alert for new
# messages and missed calls, and pictures made of dots behind the clock. Each is set in the standby settings JSON, the
# phone locked, and the standby screen read from a screenshot: lit pixels counted in separate blobs (dots) and colours.
cfg0=$(sh_ settings get secure etesian_standby); on0=$(sh_ settings get secure etesian_standby_on)
t0=$(sh_ date +%s)
sh_ settings put secure etesian_standby_on 1
cfg() { sh_ "settings put secure etesian_standby '$1'"; }
now_min=$(( $(sh_ date +%H | sed 's/^0//') * 60 + $(sh_ date +%M | sed 's/^0//') ))
look() { # lock, wait, screenshot: "<blobs> <lit px> <red share> <doze state>"
  sh_ svc power stayon false; sh_ input keyevent HOME; sleep 1; sh_ input keyevent SLEEP; sleep ${1:-5}
  local st; st=$(sh_ dumpsys dreams | grep -o "dozeScreenState=[0-9]*" | head -1 | cut -d= -f2)
  adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('RGB').resize((540,1080)); w,h=im.size; px=im.load()
lit=[[max(px[x,y])>90 for x in range(w)] for y in range(h)]
seen=[[False]*w for _ in range(h)]; blobs=0; n=0; red=0
for y in range(h):
  for x in range(w):
    if lit[y][x]:
      n+=1; r,g,b=px[x,y]; red+= r>2*max(g,b)
      if not seen[y][x]:
        blobs+=1; st=[(x,y)]; seen[y][x]=True
        while st:
          a,c=st.pop()
          for dx,dy in ((1,0),(-1,0),(0,1),(0,-1)):
            u,v=a+dx,c+dy
            if 0<=u<w and 0<=v<h and lit[v][u] and not seen[v][u]: seen[v][u]=True; st.append((u,v))
print(blobs, n, round(red/max(1,n),2), '$st')"
}
up() { sh_ svc power stayon true; wake; sh_ wm dismiss-keyguard; sleep 1; }
base='"lines":[{"parts":[]}],"icons":false,"battery":false,"alerts":false'

cfg "{$base,\"clockStyle\":\"N9\"}"; R=($(look)); n9=${R[0]}; up
cfg "{$base,\"clockStyle\":\"DOTS\"}"; R=($(look)); echo "       blobs: N9 clock $n9, dot clock ${R[0]}"
check "the dot clock is drawn in round pixels" '[ "${R[0]}" -ge 25 ] && [ "${R[0]}" -gt $(( n9 * 4 )) ]'; up
cfg "{$base,\"clockStyle\":\"RING\"}"; R=($(look)); echo "       blobs: ring clock ${R[0]}"
check "the ring clock sits in a ring of dots" '[ "${R[0]}" -ge 55 ]'; up

f=$(( (now_min + 1440 - 60) % 1440 )); t=$(( (now_min + 60) % 1440 ))
cfg "{\"night\":true,\"nightFrom\":$f,\"nightTo\":$t,\"nightOff\":false,\"color\":-1}"; R=($(look)); echo "       night: lit ${R[1]}, red share ${R[2]}"
check "at night only a red clock shows" '[ "${R[1]}" -gt 50 ] && python3 -c "import sys; sys.exit(0 if ${R[2]} > 0.8 else 1)"'; up
cfg "{\"night\":true,\"nightFrom\":$f,\"nightTo\":$t,\"nightOff\":true}"; R=($(look)); echo "       night off: doze state ${R[3]}"
check "or the screen is off at night" '[ "${R[3]}" = 1 ]'; up

cfg "{$base,\"alerts\":true,\"alertApps\":[\"$LAUNCHER\"]}"
sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind cancel >/dev/null
R=($(look 3)); before=${R[0]}
sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind message >/dev/null; sleep 1.5   # the test message, from the launcher (counted as a messages app)
a=$(adb exec-out screencap -p | md5sum); sleep 0.4; b=$(adb exec-out screencap -p | md5sum)
check "a new message plays the rings' animation" '[ "$a" != "$b" ]'
sleep 7; R=($(look 2)); echo "       blobs: before the message $before, after ${R[0]}"
check "then shows big, in dots, with rings" '[ "${R[0]}" -ge $(( before + 60 )) ]'
# Owner 2026-12-04: Symbian's dotted icons moved now and then to catch the eye. While unread, each minute's update
# pulses the rings for two seconds (logged, and seen as the screen changing during it); off, it rests.
pulse() { sh_ logcat -c; for _ in $(seq 1 75); do sh_ logcat -d -s EtesianStandby:I | grep -q "alert pulse 2000ms" && return 0; sleep 1; done; return 1; }
pulse; p=$?; a=$(adb exec-out screencap -p | md5sum); sleep 0.4; b=$(adb exec-out screencap -p | md5sum)
check "unread: the rings pulse again within the minute" '[ $p = 0 ] && [ "$a" != "$b" ]'
cfg "{$base,\"alerts\":true,\"alertRemind\":false,\"alertApps\":[\"$LAUNCHER\"]}"; sleep 1
pulse; p=$?
check "with the reminder off, no pulse" '[ $p = 1 ]'
sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind cancel >/dev/null; up

# a picture of dots: added in the settings, as a user would (Add a pattern, Stars)
cfg "{$base}"
sh_ am start -W --activity-clear-task -n $LAUNCHER/.standby.StandbySettingsActivity >/dev/null; sleep 2
for _ in 1 2 3 4 5 6; do sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -q 'content-desc="Add a pattern"' && break; sh_ input swipe 540 1700 540 600 300; sleep 1; done
tap_desc "Add a pattern"; sleep 1.5; tap_text Stars; sleep 2
check "the settings add the picture" '[ "$(sh_ settings get secure etesian_standby | grep -o "pic-[0-9]*.png" | wc -l)" -ge 1 ]'
R=($(look)); echo "       blobs with stars behind: ${R[0]}"
check "the picture of dots shows behind the clock" '[ "${R[0]}" -ge 100 ]'
up

# restore
if [ "$cfg0" = null ]; then sh_ settings delete secure etesian_standby >/dev/null; else sh_ "settings put secure etesian_standby '$cfg0'"; fi
if [ "$on0" = null ]; then sh_ settings delete secure etesian_standby_on >/dev/null; else sh_ settings put secure etesian_standby_on $on0; fi
sh_ "find /data/data/$LAUNCHER/files/standby -name 'pic-*.png' -newermt @$t0 -delete" 2>/dev/null
check "launcher did not crash" '! crashed $LAUNCHER'
home
