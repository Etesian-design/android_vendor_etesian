# Etesian settings → Gestures (2026-11-25, owner): the gesture deck page. The deck, the four hooks, the tray and the
# actions are on it with the N9 info buttons; a tap on a card moves it (Move to…), Undo puts it back, taking the task
# list out locks the page with a warning and saves nothing, and an action chip goes onto a hook. The user's deck is put
# back at the end.
unlock
was=$(deck_get)
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
has() { dump | grep -q "content-desc=\"$1\""; }
tapd() { local b; b=$(dump | tr '>' '\n' | grep "content-desc=\"$1\"" | head -1 | grep -o 'bounds="\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]"' | grep -o '[0-9]*' | tr '\n' ' ')
  set -- $b; [ -n "$4" ] && sh_ input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); }
open_page() { sh_ am start -S -W -n $LAUNCHER/.SettingsActivity --es section gestures >/dev/null; sleep 3; }
deck_put "$DECK_N9"; open_page
for d in deck tray hook:top hook:left hook:right hook:bottom card:events card:apps card:tasks hook:top:action:close "About home screen and swipes"; do
  check "on the page: $d" "has '$d'"
done
shot gesture_deck_page
# Move to…: Events out of the deck.
tapd card:events; sleep 1.5
check "a tap on a card asks where to move it" 'dump | grep -q "text=\"Take out\""'
tap_text "Take out" >/dev/null; sleep 1.5
check "Events taken out: saved ($(deck_get))" '[ "$(deck_get | cut -d";" -f1)" = "apps,tasks" ]'
check "and offered in the tray" 'has card:events'
tap_text "Undo" >/dev/null; sleep 1.5
check "Undo puts it back ($(deck_get))" '[ "$(deck_get | cut -d";" -f1)" = "events,apps,tasks" ]'
# The task list out: the page warns, nothing is saved.
tapd card:tasks; sleep 1.5; tap_text "Take out" >/dev/null; sleep 1.5
check "the task list out: a warning" 'dump | grep -q "Place Task list on the home screen or a swipe"'
check "and nothing saved ($(deck_get))" '[ "$(deck_get | cut -d";" -f1)" = "events,apps,tasks" ]'
tapd card:tasks; sleep 1.5; tap_text "Swipe from bottom" >/dev/null; sleep 1.5
check "placed on the bottom swipe: saved ($(deck_get))" '[ "$(deck_get)" = "events,apps;|close;|;|;tasks|" ]'
check "and the warning gone" '! dump | grep -q "Place Task list"'
# An action onto a hook.
tapd action:torch; sleep 1.5; tap_text "Swipe from left" >/dev/null; sleep 1.5
check "Torch onto the left swipe ($(deck_get))" 'deck_get | cut -d";" -f3 | grep -q torch'
check "shown on the left hook" 'has hook:left:action:torch'
# Status menu on top takes the hook over.
tapd action:status; sleep 1.5; tap_text "Swipe from top" >/dev/null; sleep 1.5
check "Status menu on top replaces Close app ($(deck_get))" '[ "$(deck_get | cut -d";" -f2)" = "|status" ]'
tap_text "Back to N9 defaults" >/dev/null; sleep 1.5
check "Back to N9 defaults ($(deck_get))" '[ "$(deck_get)" = "$DECK_N9" ]'
deck_put "$was"; home
check "launcher did not crash" '! crashed $LAUNCHER'
