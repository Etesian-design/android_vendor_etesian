# Owner 2026-11-27: single hand mode's Height makes the screen shorter without shrinking it: the application lays out to
# that share of the screen's height (its window really is shorter), the empty part on top, and Size still scales it.
# Height 100 is the old single hand mode. The user's settings are put back at the end.
unlock
h0=$(sh_ settings get secure etesian_single_hand_height); s0=$(sh_ settings get secure etesian_single_hand_size)
H=$(raw_sh wm size | grep -o '[0-9]*x[0-9]*' | tail -1 | cut -dx -f2)
put() { if [ "$2" = null ]; then sh_ settings delete secure $1 >/dev/null; else sh_ settings put secure $1 $2; fi; }
shell_line() { sh_ dumpsys activity service SystemUIService WMShell 2>/dev/null | grep -m1 EtesianSingleHand; }
# the Settings window's frame height, in the phone's pixels
app_h() { raw_sh dumpsys window windows | grep -A40 'SettingsHomepageActivity' | grep -m1 -o 'frame=\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]' | tr -cs '0-9' ' ' | awk '{print $4 - $2}'; }
sh_ am start -W -a android.settings.SETTINGS >/dev/null; sleep 2
sh_ settings put secure etesian_single_hand_size 70; sh_ settings put secure etesian_single_hand_height 60
sh_ settings put secure etesian_single_hand 1; sleep 2.5
check "on at 60% height: the shell says so ($(shell_line | grep -o 'height=[0-9]*'))" 'shell_line | grep -q "height=60"'
check "the application lays out to 60% of the screen's height ($(app_h) of $H)" '[ $(( $(app_h) * 100 / H )) -ge 58 ] && [ $(( $(app_h) * 100 / H )) -le 62 ]'
look single_hand_height_60
sh_ settings put secure etesian_single_hand_height 100; sleep 2
check "back to 100%, still on: the full height again ($(app_h) of $H)" 'until_ok "[ \$(app_h) -ge \$(( H * 98 / 100 )) ]" 5'
sh_ settings put secure etesian_single_hand 0; sleep 1.5
check "off: full screen" '[ $(app_h) -ge $(( H * 98 / 100 )) ] && shell_line | grep -q "active=false"'
put etesian_single_hand_height $h0; put etesian_single_hand_size $s0
home
check "SystemUI did not crash" '! crashed com.android.systemui'
