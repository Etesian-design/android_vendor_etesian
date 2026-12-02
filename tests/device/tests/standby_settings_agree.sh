# Owner 2026-12-01: on a fresh install the standby screen's switch said off, yet the standby screen showed on the first lock.
# The switch also needed Android's always-on display (doze_always_on, off on a fresh install); the framework reads only
# etesian_standby_on (on when unset). Now both read the same key. Also: the standby screen listens to proximity (covered:
# screen off) and light (dims in the dark), and no status icons or bottom bar show through it.
on0=$(sh_ settings get secure etesian_standby_on); aod0=$(sh_ settings get secure doze_always_on)
put() { if [ "$2" = null ]; then sh_ settings delete secure $1 >/dev/null; else sh_ settings put secure $1 $2; fi; }
switch_on() { sh_ am start -W --activity-clear-task -n $LAUNCHER/.standby.StandbySettingsActivity >/dev/null; sleep 2
  sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o 'checkable="true" checked="[a-z]*"' | head -1 | grep -q 'checked="true"'; }
# fresh install: neither key set
put etesian_standby_on null; put doze_always_on null
check "fresh install: the switch says on" 'switch_on'
sh_ input keyevent HOME; lock; sleep 3
check "fresh install: the standby screen runs" 'sh_ dumpsys dreams | grep -q "mCurrentDream=.*StandbyDream.*isDozing=true"'
check "it listens to proximity and light" '[ "$(sh_ dumpsys sensorservice | grep -c "StandbyDream)")" -ge 2 ]'
check "no status or navigation bar over it" '! sh_ dumpsys window windows | grep -A30 "Window{.*StatusBar}" | grep -q "isVisible=true"'
unlock
# off: the switch says off and the framework hands the doze screen back to SystemUI
put etesian_standby_on 0
check "off: the switch says off" '! switch_on'
check "off: the doze screen is not the standby screen" '! sh_ dumpsys dreams | grep -q "getDozeComponent()=.*StandbyDream"'
put etesian_standby_on $on0; put doze_always_on $aod0
check "left the user's settings as they were" '[ "$(sh_ settings get secure etesian_standby_on)" = "$on0" ] && [ "$(sh_ settings get secure doze_always_on)" = "$aod0" ]'
home
