# 2026-11-25 (owner): settings switches the N9 way, as beside Flight mode: title, the N9 i button, the switch. The
# explanation is off the page; the i button shows it under the title and hides it again. The switch is untouched.
unlock
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
tapd() { local b; b=$(dump | tr '>' '\n' | grep "content-desc=\"$1\"" | head -1 | grep -o 'bounds="\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]"' | grep -o '[0-9]*' | tr '\n' ' ')
  set -- $b; [ -n "$4" ] && sh_ input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); }
sh_ am start -S -W -n $LAUNCHER/.SettingsActivity --es section apps >/dev/null; sleep 2.5
T="Light every icon from above"
check "N9 lighting has an i button" 'dump | grep -q "content-desc=\"About N9 lighting\""'
check "and no explanation on the page" '! dump | grep -q "$T"'
was=$(dump | tr '>' '\n' | grep -A30 'text="N9 lighting"' | grep -m1 -o 'checked="[a-z]*"')
shot settings_info_closed
tapd "About N9 lighting"; sleep 1
check "the i button shows it" 'dump | grep -q "$T"'
check "without touching the switch" '[ "$(dump | tr ">" "\n" | grep -A30 "text=\"N9 lighting\"" | grep -m1 -o "checked=\"[a-z]*\"")" = "$was" ]'
shot settings_info_open
tapd "About N9 lighting"; sleep 1
check "and hides it again" '! dump | grep -q "$T"'
sh_ input keyevent BACK; home
check "launcher did not crash" '! crashed $LAUNCHER'
