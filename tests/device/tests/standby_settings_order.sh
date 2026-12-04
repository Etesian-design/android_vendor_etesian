# Owner 2026-12-04 ("standby settings are a mess"): the page is grouped. Clock (style, battery, icons, live icons),
# Lines, Appearance with labelled Colour and Alignment, Messages and missed calls, Pictures, Night, Updates; the
# descriptions sit in their rows instead of loose under them.
unlock; sh_ am start -n $LAUNCHER/.standby.StandbySettingsActivity >/dev/null; sleep 2
seen=""
for k in 1 2 3 4 5 6 7; do
  sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
  seen="$seen $(sh_ cat /sdcard/u.xml | grep -o 'text="[^"]*"' | cut -d'"' -f2 | tr ' ' '_' | tr '\n' ' ')"
  sh_ input swipe 540 1900 540 1200 500; sleep .8
done
order() { prev=0; for w in "$@"; do i=$(echo "$seen" | tr ' ' '\n' | grep -n -x -m1 "$w" | cut -d: -f1); [ -n "$i" ] && [ "$i" -gt "$prev" ] || return 1; prev=$i; done; }
check "sections in order" 'order Clock Lines Appearance Messages_and_missed_calls Pictures Night Updates'
check "the clock section holds its options" 'order Clock Battery_above_the_clock Notification_icons Lines'
check "colour and alignment are labelled" 'order Appearance Colour Size Alignment'
check "no Battery section any more" '! echo "$seen" | tr " " "\n" | grep -qx Battery'
shot standby_settings_order; home; lock
