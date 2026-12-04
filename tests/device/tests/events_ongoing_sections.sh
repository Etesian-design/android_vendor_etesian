# Events: where ongoing notifications and unfiled ones go (Settings → Events and notifications).
# - A finished download (default importance, no category, not ongoing; the download manager's shape) is under
#   Notifications, above the Feed; it used to be filed under the Feed, below every RSS post (2026-12-04).
# - "Other notifications go to: Feed" files it under the Feed instead; "Feed position: Above" puts the Feed first.
# - Ongoing notifications: their own one-line "Ongoing" section under the date (default), folded behind
#   "Ongoing (n)", full rows at the top of Notifications, or not shown.
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
# The y of the first element whose text or description is $1 (empty when not on screen).
y_of() { dump | grep -o "\(text\|content-desc\)=\"$1\"[^>]*bounds=\"\[[0-9]*,[0-9]*\]" | head -1 | grep -o '[0-9]*\]$' | tr -d ']'; }
notify() { sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind "$@" >/dev/null; sleep 2; }
put() { if [ -z "$2" ]; then sh_ settings delete secure "$1" >/dev/null; else sh_ settings put secure "$1" "$2"; fi; sleep 1.5; }
events() { home; for _ in 1 2 3 4 5 6; do [ "$(home_pane)" = events ] && break; sh_ input swipe 1000 1700 100 1700 300; sleep 1.5; done
  for _ in 1 2 3; do sh_ input swipe 540 500 540 1900 200; sleep .5; done; sleep 1; }
o0=$(sh_ settings get secure etesian_events_ongoing); t0=$(sh_ settings get secure etesian_events_other); f0=$(sh_ settings get secure etesian_events_feed_first)
restore() { for kv in "etesian_events_ongoing=$o0" "etesian_events_other=$t0" "etesian_events_feed_first=$f0"; do
  k=${kv%%=*}; v=${kv#*=}; [ "$v" = null ] && v=; put "$k" "$v"; done; notify cancel; }
unlock; notify cancel
put etesian_events_ongoing; put etesian_events_other; put etesian_events_feed_first
notify done; notify progress
events; shot events_ongoing_default
check "a finished download is listed" '[ -n "$(y_of "report.pdf")" ]'
check "it is under Notifications" 'n=$(y_of Notifications); r=$(y_of "report.pdf"); [ -n "$n" ] && [ "$r" -gt "$n" ]'
check "Notifications come before the Feed" 'f=$(y_of Feed); [ -z "$f" ] || [ "$(y_of Notifications)" -lt "$f" ]'
check "ongoing: its own section, above Notifications" 'o=$(y_of Ongoing); [ -n "$o" ] && [ "$o" -lt "$(y_of Notifications)" ]'
check "ongoing: one line, title and text" 'dump | grep -q "content-desc=\"Ongoing: Downloading map · Lapland · 42%\""'
put etesian_events_ongoing folded; events
# Android's own ongoing notices (USB debugging, No service) are counted too: "Ongoing (n)".
check "folded: an Ongoing (n) row, the item hidden" 'dump | grep -q "text=\"Ongoing ([0-9]*)\"" && ! dump | grep -q "Ongoing: Downloading map"'
sh_ input tap 540 "$(y_of "Ongoing ([0-9]*)")"; sleep 1.5
check "folded: a tap shows it" 'dump | grep -q "content-desc=\"Ongoing: Downloading map"'
put etesian_events_ongoing top; events
check "top: a full row under Notifications" '[ -z "$(y_of Ongoing)" ] && r=$(y_of "Downloading map"); [ -n "$r" ] && [ "$r" -gt "$(y_of Notifications)" ]'
put etesian_events_ongoing off; events
check "off: not in Events" '! dump | grep -q "Downloading map"'
put etesian_events_other feed; events
# Under the Feed it comes after the feed posts: scroll down to it; the Feed header is then above (or gone off the top).
below_feed() { local i r f; for i in 1 2 3 4 5 6 7 8; do r=$(y_of "report.pdf"); [ -n "$r" ] && break; sh_ input swipe 540 1700 540 700 300; sleep .8; done
  f=$(y_of Feed); [ -n "$r" ] && { [ -z "$f" ] || [ "$r" -gt "$f" ]; } && ! { n=$(y_of Notifications); [ -n "$n" ] && [ "$r" -gt "$n" ] && { [ -z "$f" ] || [ "$n" -gt "$f" ]; }; }; }
check "other → Feed: the download is under the Feed" 'below_feed'
put etesian_events_feed_first 1; events; shot events_feed_first
check "Feed above Notifications" 'f=$(y_of Feed); n=$(y_of Notifications); [ -n "$f" ] && { [ -z "$n" ] || [ "$f" -lt "$n" ]; }'
restore; home; lock
