# Bug 2026-10-25 #8: the Store drew its own Home / Categories / Search / Updates row. They must be
# the system toolbar's tabs (icons, through the API), and work.
unlock; home
sh_ am start -S -n com.bompotis.etesian.store/.ui.MainActivity >/dev/null; sleep 3
sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
check "no own tab row in the Store" '! sh_ cat /sdcard/u.xml | grep -q "text=\"Categories\""'
check "Home view shows" 'sh_ cat /sdcard/u.xml | grep -q "text=\"Featured\""'
# the bar's buttons (SystemUI's window too)
# (as in the N9's Store, Back has its place there but is greyed out)
bar_back() { sh_ uiautomator dump --windows /sdcard/w.xml >/dev/null 2>&1; sh_ cat /sdcard/w.xml | tr '>' '\n' | grep 'content-desc="Back"' | grep -q 'enabled="true"'; }
check "on Home: Back is off" '! bar_back'
sh_ input tap 405 2090; sleep 1.5   # second of four tab cells: Categories
sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
check "toolbar Categories tab switches the view" '! sh_ cat /sdcard/u.xml | grep -q "text=\"Featured\""'
# N9: tabs are the top level; no Back between them, Back leaves the Store (2026-11-27, owner)
check "another tab: Back is still off" '! bar_back'
sh_ input keyevent BACK; sleep 1.5
check "Back from a tab leaves the Store" '! top_activity | grep -q etesian.store'
home
