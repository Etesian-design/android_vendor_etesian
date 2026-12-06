# 2026-12-06: v0.9.0 shipped System updates as LineageOS (the Updater patch was skipped on a conflict). Etesian's name and
# version lead the header whenever ro.etesian.version is set (a dev build has none: the test sets it until reboot).
[ -n "$(sh_ getprop ro.etesian.version)" ] || sh_ setprop ro.etesian.version 0.0.0-test
V=$(sh_ getprop ro.etesian.version)
unlock; sh_ am start -S -W -n org.lineageos.updater/.UpdatesActivity >/dev/null; sleep 3
shot updater_brand
sh_ uiautomator dump /sdcard/u.xml >/dev/null; X=$(sh_ cat /sdcard/u.xml)
check "the header names Etesian" 'grep -q "text=\"Etesian\"" <<< "$X"'
check "with its version ($V)" 'grep -qF "text=\"$V\"" <<< "$X"'
check "the ROM's Updater runs, not an older copy in /data" 'sh_ pm path org.lineageos.updater | grep -q /system_ext/'
home; lock
