# The Phone app as on the N9: its menu is on the bottom bar and rises as a sheet, nothing on top does the same, and Back
# is only on the bar.
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
top_of() { dump | tr '>' '\n' | grep -m1 "$1" | grep -o 'bounds="\[[0-9]*,[0-9]*\]' | grep -o '[0-9]*\]' | tr -d ']'; }
unlock; sh_ am force-stop com.android.dialer
sh_ am start -a android.intent.action.DIAL >/dev/null; sleep 2.5
H=$(sh_ wm size | grep -o '[0-9]*$' | tail -1)
menu=$(top_of 'content-desc="More options"')
check "the menu is on the bar at the bottom (at ${menu:-none} of $H)" '[ -n "$menu" ] && [ "$menu" -gt $(( H * 8 / 10 )) ]'
tap_desc "More options"; sleep 1.5; shot phone_menu
first=$(top_of 'text="Call history"')
check "it rises from the bottom (first row at ${first:-none})" '[ -n "$first" ] && [ "$first" -gt $(( H / 2 )) ]'
tap_text "Settings"; sleep 2; shot phone_settings
check "Phone's settings open" 'dump | grep -q "text=\"Spam calls\""'
check "with no Back on top of the one on the bar" '! dump | grep -q "content-desc=\"Navigate up\""'
sh_ input keyevent BACK; sleep 1; sh_ am force-stop com.android.dialer
