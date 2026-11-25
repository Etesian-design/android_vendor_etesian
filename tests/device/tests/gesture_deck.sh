# The gesture deck (Etesian settings → Gestures, 2026-11-25, owner): the home views in the deck's order, a single view
# that does not loop, actions on hooks (they run at the end of the swipe and never change where it lands), Back as an
# action, and a view only a side swipe opens. The user's own deck is put back at the end.
unlock
was=$(deck_get)
row() { for _ in 1 2 3 4; do echo "$(home_pane)"; sh_ input swipe 1000 1200 100 1200 300; sleep 1.2; done | tr '\n' ' '; }
calc() { sh_ am start -n com.android.calculator2/.Calculator >/dev/null 2>&1; sleep 2; }

# Order: what the deck says, left to right, going round.
deck_put 'tasks,events,apps;|close;|;|;|'; home; sleep 2
sh_ am start -n $LAUNCHER/.HomeActivity --ei etesian.page 2 >/dev/null; sleep 1.5
r=$(row)
check "the row follows the deck: task list, Events, Applications, round again ($r)" '[ "$r" = "switcher events apps switcher " ]'

# One card: nothing to swipe to.
deck_put 'apps;|close;|;|;tasks|'; home; sleep 2
r=$(row)
check "a single view does not loop ($r)" '[ "$r" = "apps apps apps apps " ]'

# An action on a hook, on the home screen: Silent from the left (no view, so the swipe only runs it).
deck_put 'events,apps,tasks;|close;|silent;|;|'; home; sleep 2
before=$(sh_ settings get global mode_ringer)
sh_ input swipe 2 1200 700 1200 250; sleep 1.5
after=$(sh_ settings get global mode_ringer)
check "Silent on the left hook switches the profile ($before → $after)" '[ "$before" != "$after" ]'
sh_ input swipe 2 1200 700 1200 250; sleep 1.5
check "and back again ($(sh_ settings get global mode_ringer))" '[ "$(sh_ settings get global mode_ringer)" = "$before" ]'

# Back as an action: a swipe from the right is a back gesture; the application stays.
deck_put 'events,apps,tasks;|close;|;|back;|'; home; sleep 2
sh_ am start -a android.settings.SETTINGS >/dev/null; sleep 2; tap_text "Display" >/dev/null || tap_text "Network & internet" >/dev/null; sleep 1.5
inner=$(top_activity)
sh_ input swipe 1077 1100 600 1100 250; sleep 1.5
check "Back on the right: Settings goes back a page and stays open ($inner → $(top_activity))" 'top_activity | grep -q com.android.settings'
home

# A view only a side opens: Events off the deck, on the left hook; from an app it comes in like an app.
deck_put 'apps,tasks;|close;events|;|;|'; home; sleep 2
calc
sh_ input swipe 2 1100 900 1100 250; sleep 2
sheet() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o 'content-desc="pane:[a-z#0-9]*"' | tr '\n' ' '; }
check "from an app, the left brings Events, the view only it opens ($(sheet))" 'sheet | grep -q "pane:events"'
r=$(row)
check "Events is not in the row ($r)" '! echo "$r" | grep -q events'
check "and not in the task list's cards" '! sh_ cat /sdcard/u.xml | grep -q "content-desc=\"Events\""'

deck_put "$was"; home
check "launcher did not crash" '! crashed $LAUNCHER'
