# Owner 2026-12-04: the weather location in Etesian Settings uses a place page laid out like Glance's (search, the
# phone's location, places with flags), and Glance built into the ROM offers that place as "Etesian location", one
# card that follows it. The place search is on the web, so the test picks from the phone's own location and checks the
# launcher's shared row instead of searching.
GL=com.bompotis.etesian.glance
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
unlock; sh_ am start -n $LAUNCHER/.WeatherPlaceActivity >/dev/null; sleep 2
d=$(dump)
check "the place page has its title" 'echo "$d" | grep -q "text=\"Weather location\""'
check "a search field" 'echo "$d" | grep -q "Search for a town or city"'
check "the phone's location first" 'echo "$d" | grep -q "content-desc=\"Your location\""'
shot weather_place_page
sh_ input keyevent BACK; sleep 1
# Settings: the row opens that page
sh_ am start -n $LAUNCHER/.SettingsActivity --es section events >/dev/null; sleep 2
for _ in 1 2 3 4; do dump | grep -q 'text="Weather location"' && break; sh_ input swipe 540 1700 540 900 300; sleep 1; done
tap_text "Weather location"; sleep 2
check "Settings → Weather location opens the place page" 'dump | grep -q "Search for a town or city"'
sh_ input keyevent BACK; sleep 1
# Glance (built in, Etesian-signed) is granted the place and reads it
check "Glance may read the Etesian place" 'sh_ dumpsys package $GL | grep -q "launcher.permission.WEATHER_PLACE: granted=true"'
sh_ am force-stop $GL; sh_ am start -n $GL/.SettingsActivity --es page weather >/dev/null; sleep 2.5
d=$(dump); shot weather_place_glance
check "Glance offers the Etesian location" 'echo "$d" | grep -q "text=\"Etesian location\""'
home; lock
