# Owner 2026-12-04: the Store gets what F-Droid's client has: its repositories (on/off, priority, add, remove) and when
# to look for new apps. Works offline: an address that isn't one is refused, a new one is listed and saved (switched
# off before it is read, so the test asks nothing of the web), then removed.
ST=com.bompotis.etesian.store
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
prefs() { sh_ cat /data/data/$ST/shared_prefs/repo.xml; }   # adb runs as root on the dev phone
unlock; sh_ am force-stop $ST; sh_ am start -n $ST/.ui.MainActivity >/dev/null; sleep 2
tap_text Settings; sleep 2
d=$(dump); shot store_settings
check "settings list F-Droid" 'echo "$d" | grep -q "text=\"F-Droid\""'
check "and the well-known ones, off" 'echo "$d" | grep -q "text=\"IzzyOnDroid\""'
check "when to look for new apps" 'echo "$d" | grep -q "text=\"Every week\""'
tap_text "Add a repository"; sleep 1
sh_ input text "not-an-address"; tap_desc Add; sleep 1
check "a wrong address is refused" 'dump | grep -q "isn.t a repository address"'
sh_ input keyevent KEYCODE_MOVE_END; for _ in $(seq 1 20); do sh_ input keyevent DEL; done
sh_ input text "https://repo.example.org/fdroid/repo?fingerprint=$(printf 'AB%.0s' $(seq 1 32))"; tap_desc Add; sleep 1.5
# off at once, so nothing is fetched
tap_desc "On: repo.example.org"; sleep 1.5
check "the new repository is saved with its fingerprint" 'prefs | grep -q "repo.example.org.*ABABABAB.*enabled&quot;:false"'
tap_text "repo.example.org"; sleep 1; tap_desc Remove; sleep 1.5
check "and removed again" '! prefs | grep -q "repo.example.org"'
tap_text "Every week"; sleep 1.5
check "the choice is kept" 'prefs | grep -q "name=\"check_days\" value=\"7\""'
tap_text "Every day"; sleep 1.5; sh_ am force-stop $ST; home; lock
