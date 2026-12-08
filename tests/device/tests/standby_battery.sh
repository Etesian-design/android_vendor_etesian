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

if [ "$cfg0" = null ]; then sh_ settings delete secure etesian_standby >/dev/null; else sh_ "settings put secure etesian_standby '$cfg0'"; fi
sh_ settings put secure etesian_standby_on "$on0"
home; lock
