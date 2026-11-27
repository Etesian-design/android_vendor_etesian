# Owner 2026-11-26: the N9's gestures are the only ones; the "Gesture system" choice (N9 / Android) is gone. What Android's
# gave is made from the gesture deck instead: Back, alone on a side's hook (no card, nothing else), is a back swipe there;
# and "Task list opens as" picks its view (three or two a row; a carousel only for a task list that a swipe opens on its
# own, not one of the home screen's views). The user's deck and choice are put back at the end.
unlock
was=$(deck_get)
tv0=$(sh_ cat $DECK_PF | grep -o 'name="tasks_view">[^<]*' | cut -d'>' -f2)
# a launcher setting (string) put straight into its file, the launcher stopped first
pref_put() { sh_ am force-stop $LAUNCHER
  sh_ "sed -e '/name=\"$1\"/d' -e 's@</map>@    <string name=\"$1\">$2</string>\n</map>@' $DECK_PF > /data/local/tmp/p.xml; cat /data/local/tmp/p.xml > $DECK_PF"; }
pref_del() { sh_ am force-stop $LAUNCHER; sh_ "sed -i '/name=\"$1\"/d' $DECK_PF"; }
span() { sh_ cat /data/data/$LAUNCHER/shared_prefs/switcher.xml | grep -o 'name="span" value="[0-9]*"' | tr -dc '0-9'; }
# the gestures page, scrolled below the deck to its other settings
open_page() { sh_ am start -S -W -n $LAUNCHER/.SettingsActivity --es section gestures >/dev/null; sleep 3
  local i; for i in 1 2 3 4; do sh_ input swipe 720 2000 720 900 500; sleep 0.8; done; }
# (coordinates on the tests' 1080x2160 screen, mapped onto the phone by lib.sh)
# from an application to the task list, as the N9's empty top hook does (it closes the app)
to_tasks() { sh_ am start -W -a android.settings.SETTINGS >/dev/null; until_ok "top_activity | grep -q com.android.settings" 10; sleep 1
  sh_ input swipe 540 5 540 1500 350; until_ok "top_activity | grep -q HomeActivity" 10; sleep 1; }

deck_put "$DECK_N9"; open_page
check "no Gesture system choice any more" '! screen_has "text=\"Gesture system\""'
check "Task list opens as is offered" 'screen_has "text=\"Task list opens as\""'
tap_text "Task list opens as"; sleep 1.5
check "the task list on the home screen: no carousel to open as" '! screen_has "Carousel, one at a time"'
shot gestures_tasks_view_choices
sh_ input keyevent BACK; sleep 1

# the old "Etesian mode" switch (etesian_gestures): the system reads it no more, but apps built with an older toolbar
# library do (the Store's tabs in the bottom bar, 2026-11-27): the launcher keeps it 1
sh_ settings put secure etesian_gestures 0; sh_ am force-stop $LAUNCHER; sleep 1; home; sleep 4
check "the old mode setting is kept at 1 for older apps" 'until_ok "[ \"\$(sh_ settings get secure etesian_gestures)\" = 1 ]" 15'
check "the bottom bar's setting is set" '[ "$(sh_ settings get secure etesian_bottom_bar)" != null ]'

# Back alone on the right: a swipe in from the right is a back gesture; the app's page closes, nothing minimises
deck_put "events,apps,tasks;|close;|;|back;|"
edges_wait; sh_ am start -W -n $LAUNCHER/.SettingsActivity --es section gestures >/dev/null; sleep 2.5
sh_ input swipe 1077 1100 600 1100 250; sleep 2
check "Back on the right: the swipe goes back (the page is closed)" '! sh_ dumpsys activity activities | grep -q "$LAUNCHER/.SettingsActivity"'

# the task list opens as chosen
deck_put "$DECK_N9"; pref_put tasks_view 3; edges_wait
to_tasks
check "three a row: the task list opens with three (span $(span), $(top_activity))" 'until_ok "[ \"\$(span)\" = 3 ]" 5'
pref_put tasks_view carousel; edges_wait
to_tasks
check "carousel while the task list is a home view: two a row instead" 'until_ok "[ \"\$(span)\" = 2 ]" 5'
# the task list only on the bottom swipe (not a home view): the carousel
deck_put "events,apps;|close;|;|;tasks|"; pref_put tasks_view carousel; edges_wait
# two applications open, so the carousel has cards to show; leaving one lands on the task list, as the carousel
for a in android.settings.SETTINGS android.settings.WIFI_SETTINGS; do sh_ am start -W -a $a >/dev/null; sleep 1.5; sh_ input keyevent HOME; sleep 2; done
check "a task list of its own swipe: leaving an app, it is the carousel" '[ "$(span)" = 1 ] && screen_has "text=\"Close all\""'
look gestures_tasks_carousel
# its own swipe again goes back to the home screen; once more opens it, still as the carousel
sh_ input swipe 540 2158 540 1100 400; sleep 2.5
check "its own swipe again: back to the home screen" '! screen_has "text=\"Close all\""'
sh_ input swipe 540 2158 540 1100 400; sleep 2.5
check "and its swipe opens it as the carousel" '[ "$(span)" = 1 ] && screen_has "text=\"Close all\""'
open_page; tap_text "Task list opens as"; sleep 1.5
check "and the carousel is offered" 'screen_has "Carousel, one at a time"'
sh_ input keyevent BACK; sleep 1

# put back the user's own
deck_put "$was"
if [ -n "$tv0" ]; then pref_put tasks_view "$tv0"; else pref_del tasks_view; fi
home
check "the user's deck is back" '[ "$(deck_get)" = "$was" ]'
check "the launcher did not crash" '! crashed $LAUNCHER'
