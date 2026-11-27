# Etesian settings → Home screen and gestures (2026-11-25, owner; one page with the home views 2026-11-27): the deck. The deck, the four hooks, the tray and the
# actions are on it with the N9 info buttons; a tap on a card moves it (Move to…), Undo puts it back, taking the task
# list out locks the page with a warning and saves nothing, and an action chip goes onto a hook. The user's deck is put
# back at the end. 2026-11-27: the palette's groups behind grouped buttons (Pages | Actions | Shortcuts), a shortcut
# filling its hook, 1 | 2 | 3 fingers with their own hooks, the home views' options and the home-screen swipes on it.
unlock
was=$(deck_get)
two0=$(sh_ cat $DECK_PF | grep -o 'name="gesture_deck_2">[^<]*' | cut -d'>' -f2)
deck2() { sh_ cat $DECK_PF 2>/dev/null | grep -o 'name="gesture_deck_2">[^<]*' | cut -d'>' -f2; }
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
has() { dump | grep -q "content-desc=\"$1\""; }
tapd() { local b; b=$(dump | tr '>' '\n' | grep "content-desc=\"$1\"" | head -1 | grep -o 'bounds="\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]"' | grep -o '[0-9]*' | tr '\n' ' ')
  set -- $b; [ -n "$4" ] && sh_ input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); }
open_page() { sh_ am start -S -W -n $LAUNCHER/.SettingsActivity --es section gestures >/dev/null; sleep 3; }
deck_put "$DECK_N9"; open_page
for d in deck tray hook:top hook:left hook:right hook:bottom card:events card:apps card:tasks hook:top:action:close "About home screen and swipes" \
    Pages Actions Shortcuts "1 finger" "2 fingers" "3 fingers"; do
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
# The palette shows one group at a time.
check "Pages: the cards, no actions" 'has tray && ! has action:media && ! has action:torch'
tapd Actions; sleep 1.2
check "Actions: only actions (Close app, Play / pause), no cards" 'has action:close && has action:media && ! has action:torch && ! has tray'
check "explained in one line" 'dump | grep -q "Run when the swipe ends"'
tapd Shortcuts; sleep 1.2
check "Shortcuts: only shortcuts (Back, Torch, Status menu)" 'has action:back && has action:torch && has action:status && ! has action:media'
check "explained in one line" 'dump | grep -q "Replace the swipe"'
# A shortcut onto a hook.
tapd action:torch; sleep 1.5; tap_text "Swipe from left" >/dev/null; sleep 1.5
check "Torch onto the left swipe ($(deck_get))" 'deck_get | cut -d";" -f3 | grep -q torch'
check "shown on the left hook" 'has hook:left:action:torch'
check "alone there: nothing else on the left hook ($(deck_get | cut -d";" -f3))" '[ "$(deck_get | cut -d";" -f3)" = "|torch" ]'
shot gesture_deck_shortcut
# Status menu on top takes the hook over.
tapd action:status; sleep 1.5; tap_text "Swipe from top" >/dev/null; sleep 1.5
check "Status menu on top replaces Close app ($(deck_get))" '[ "$(deck_get | cut -d";" -f2)" = "|status" ]'
tap_text "Back to N9 defaults" >/dev/null; sleep 1.5
check "Back to N9 defaults ($(deck_get))" '[ "$(deck_get)" = "$DECK_N9" ]'
# Two fingers: their own hooks; the pages stay one finger's. (From the page's top: the defaults button is below.)
open_page; tapd "2 fingers"; sleep 1.5
check "two fingers: the pages are one finger's" 'dump | grep -q "only the swipes change"'
tapd Shortcuts; sleep 1.2; tapd action:back; sleep 1.5; tap_text "Swipe from right" >/dev/null; sleep 1.5
check "Back on two fingers' right swipe ($(deck2))" '[ "$(deck2)" = "|close;|;|back;|" ]'
check "one finger's deck untouched ($(deck_get))" '[ "$(deck_get)" = "$DECK_N9" ]'
tapd card:events; sleep 1.5; tap_text "Take out" >/dev/null; sleep 1.5
# (the sheet can still put the page on a two finger swipe; closed before looking at the deck)
{ has "Move to" || dump | grep -q "text=\"Take out\""; } && { sh_ input keyevent BACK; sleep 1; }
check "two fingers: a page cannot be taken off the home screen ($(deck_get))" '[ "$(deck_get)" = "$DECK_N9" ] && has card:events'

tap_text "Same as one finger" >/dev/null; sleep 1.5
check "Same as one finger: two fingers follow it again ($(deck2))" '[ "$(deck2)" = "|close;|;|;|" ]'
tapd "1 finger"; sleep 1
# The home views' options are on the same page; the deck shows the dots where they are set.
for i in 1 2 3 4 5; do sh_ input swipe 540 1700 540 900 400; sleep 0.8; done
check "the home views' options are here" 'dump | grep -q "text=\"View indicator dots\"" && dump | grep -q "text=\"Widgets layout\""'
check "and the swipes on the home screen" 'has "Swipes on the home screen" && has "swipe:apps.2.up"'
deck_put "$was"
sh_ am force-stop $LAUNCHER; sh_ "sed -i '/name=\"gesture_deck_2\"/d' $DECK_PF"
[ -n "$two0" ] && sh_ "sed -i 's@</map>@    <string name=\"gesture_deck_2\">$two0</string>\n</map>@' $DECK_PF"
# The old Home screen page opens this one.
sh_ am start -S -W -n $LAUNCHER/.SettingsActivity --es section home >/dev/null; sleep 3
check "section home: Home screen and gestures" 'dump | grep -q "text=\"Home screen and gestures\""'
home
check "launcher did not crash" '! crashed $LAUNCHER'
