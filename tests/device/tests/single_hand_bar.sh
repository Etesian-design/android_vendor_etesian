# Owner 2026-11-27: the bottom toolbar misbehaved in single hand mode. It stays outside the small screen's area (so
# (uiautomator bounds come back in the tests' 1080x2160 space)
# full-screen applications keep it, with their space above it), and while single hand is on it shrinks to the small
# screen's width and sits under it. The user's size and height are put back at the end.
unlock
s0=$(sh_ settings get secure etesian_single_hand_size); h0=$(sh_ settings get secure etesian_single_hand_height)
put() { if [ "$2" = null ]; then sh_ settings delete secure $1 >/dev/null; else sh_ settings put secure $1 $2; fi; }
W=$(raw_sh wm size | grep -o '[0-9]*x[0-9]*' | tail -1 | cut -dx -f1); H=$(raw_sh wm size | grep -o '[0-9]*x[0-9]*' | tail -1 | cut -dx -f2)
bar() { sh_ settings get secure etesian_single_hand_bar; }
# the page's own toolbar (drawn in its window): Back's bounds "l t r b", in the phone's pixels
back_box() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | tr '>' '\n' | grep 'content-desc="Back"' | head -1 | grep -o 'bounds="[^"]*"' | grep -o '[0-9]*' | tr '\n' ' '; }
sh_ am start -W -a android.settings.WIFI_SETTINGS >/dev/null; sleep 2
check "full screen: the toolbar is at the bottom ($(back_box))" '[ $(back_box | cut -d" " -f4) -ge 2050 ]'
sh_ settings put secure etesian_single_hand_size 70; sh_ settings put secure etesian_single_hand_height 100
sh_ settings put secure etesian_single_hand 1; sleep 2.5
check "on: the toolbar follows the small screen ($(bar))" 'until_ok "[ \"\$(bar)\" != null ]" 5'
w=$(bar | cut -d, -f2); l=$(bar | cut -d, -f1)
check "at 70%: the toolbar is the small screen's width ($w of $W), at its left edge ($l)" '[ $(( w * 100 / W )) -ge 68 ] && [ $(( w * 100 / W )) -le 72 ] && [ $(( l + w )) -le $W ]'
# (the page's own toolbar moves with the small screen as a surface transform, which uiautomator does not see: look at the shot)
# the small screen is the whole screen drawn smaller, its toolbar's band included: it reaches the bottom edge, with no
# dark strip under it (2026-11-27, owner)
area_bottom() { sh_ dumpsys activity service SystemUIService WMShell 2>/dev/null | grep -m1 EtesianSingleHand | grep -o 'bounds=\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]' | tr -cs '0-9' ' ' | awk '{print $4}'; }
check "the small screen reaches the bottom edge ($(area_bottom) of $H)" '[ $(( H - $(area_bottom) )) -le 2 ]'
look single_hand_bar_70
sh_ settings put secure etesian_single_hand_size 50; sleep 2
check "smaller: the toolbar shrinks with it ($(bar))" 'until_ok "[ \$(( \$(bar | cut -d, -f2) * 100 / W )) -le 52 ]" 5'
sh_ settings put secure etesian_single_hand 0; sleep 2
check "off: the toolbar is full width again ($(bar))" 'until_ok "[ \"\$(bar)\" = null ]" 5'
check "off: the toolbar is at the bottom again ($(back_box))" 'until_ok "[ \$(back_box | cut -d\" \" -f4) -ge 2050 ]" 5'
put etesian_single_hand_size $s0; put etesian_single_hand_height $h0
home
check "SystemUI did not crash" '! crashed com.android.systemui'
