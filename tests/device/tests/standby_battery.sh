# Owner 2026-12-08: the standby screen cost too much battery. It wakes the phone once a minute for its clock, and only
# when it has to: at night with the screen off it sleeps until the night ends (it used to wake every minute all night),
# and while covered it doesn't wake at all (proximity brings it back). Read from the alarm it schedules while locked.
cfg0=$(sh_ settings get secure etesian_standby); on0=$(sh_ settings get secure etesian_standby_on)
t0=$(sh_ date +%s)
sh_ settings put secure etesian_standby_on 1
now_min=$(( 10#$(sh_ date +%H) * 60 + 10#$(sh_ date +%M) ))
next() { # lock; minutes until the standby screen's next wake-up (-1: none)
  sh_ svc power stayon false; sh_ input keyevent HOME; sleep 1; sh_ input keyevent SLEEP; sleep 6
  local w; w=$(sh_ dumpsys alarm | grep -A1 "tag=\*walarm\*:etesian:standby" | grep -o "origWhen=[0-9-]* [0-9:]*" | head -1 | cut -d= -f2)
  [ -z "$w" ] && { echo -1; return; }
  echo $(( ( $(date -d "$w" +%s) - $(sh_ date +%s) ) / 60 ))
}
up() { sh_ svc power stayon true; wake; sh_ wm dismiss-keyguard; sleep 1; }
base='"lines":[{"parts":[]}],"icons":false,"battery":false,"alerts":false'

sh_ "settings put secure etesian_standby '{$base}'"; m=$(next); up
check "by day it wakes for the next minute (in $m min)" '[ "$m" = 0 ] || [ "$m" = 1 ]'
to=$(( (now_min + 90) % 1440 ))
sh_ "settings put secure etesian_standby '{$base,\"night\":true,\"nightOff\":true,\"nightFrom\":$(( (now_min + 1380) % 1440 )),\"nightTo\":$to}'"
m=$(next); up
check "at night with the screen off it sleeps until the night ends (in $m min, ends in 90)" '[ "$m" -ge 85 ] && [ "$m" -le 90 ]'

# Owner 2026-12-08: the standby screen's brightness is the user's (0 = by the room's light)
sh_ "settings put secure etesian_standby '{$base,\"brightness\":5}'"; m=$(next)
b=$(sh_ dumpsys power | grep -o "mDozeScreenBrightnessOverrideFromDreamManager=[0-9.]*" | cut -d= -f2); up
check "the brightness set is the standby screen's ($b)" '[ "$b" = 0.05 ]'

# Owner 2026-12-08: no GPS (no location at all) unless the user picks "Your location": weather refreshes only read the
# weather for the place known. A launcher restart and its widgets' update must not touch the location.
gps() { # when the launcher last used GPS or watched the location, as seconds since the phone started (0: never)
  sh_ "appops get com.bompotis.etesian.launcher; cat /proc/uptime" | python3 -I -c "
import sys,re
t=sys.stdin.read(); up=float(t.strip().split()[-2]); last=0
for op in ('GPS','MONITOR_LOCATION','MONITOR_HIGH_POWER_LOCATION'):
    m=re.search(op+r': [a-z]+; time=\+([^ ;]+) ago',t)
    if m:
        s=sum(float(v)*{'d':86400,'h':3600,'m':60,'s':1,'ms':.001}[u] for v,u in re.findall(r'(\d+)(ms|d|h|m|s)',m.group(1)))
        last=max(last,round(up-s))
print(last)"; }
g0=$(gps)
sh_ am force-stop com.bompotis.etesian.launcher; home; sleep 5
sh_ am broadcast -a android.appwidget.action.APPWIDGET_UPDATE -p com.bompotis.etesian.launcher >/dev/null; sleep 25
g1=$(gps)
check "weather refreshes use no GPS ($g0, then $g1)" '[ $(( g1 - g0 )) -le 1 ]'

if [ "$cfg0" = null ]; then sh_ settings delete secure etesian_standby >/dev/null; else sh_ "settings put secure etesian_standby '$cfg0'"; fi
sh_ settings put secure etesian_standby_on "$on0"
home; lock
