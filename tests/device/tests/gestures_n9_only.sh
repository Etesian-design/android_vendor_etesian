# Owner 2026-11-26: the N9's gestures are the only ones; the "Gesture system" choice (N9 / Android) is gone. What Android's
# gave is made from the gesture deck instead: Back, alone on a side's hook (no card, nothing else), is a back swipe there.
# The task list keeps the view last pinched to, across restarts, with no setting (2026-11-27, owner: coming back from an
# app it fell back to two a row); the carousel only for a task list a swipe opens on its own, and its Done / Close all
# bar only in edit mode. The user's deck and task list view are put back at the end.
unlock
was=$(deck_get)
sw0=$(sw_get)
# a launcher setting (string) put straight into its file, the launcher stopped first
pref_put() { sh_ am force-stop $LAUNCHER
  sh_ "sed -e '/name=\"$1\"/d' -e 's@</map>@    <string name=\"$1\">$2</string>\n</map>@' $DECK_PF > /data/local/tmp/p.xml; cat /data/local/tmp/p.xml > $DECK_PF"; }
pref_del() { sh_ am force-stop $LAUNCHER; sh_ "sed -i '/name=\"$1\"/d' $DECK_PF"; }
# the view in use: 1 for the carousel, else its columns
span() { set -- $(sw_get); if [ "$2" = true ]; then echo 1; else echo $1; fi; }
# the gestures page, scrolled below the deck to its other settings
open_page() { sh_ am start -S -W -n $LAUNCHER/.SettingsActivity --es section gestures >/dev/null; sleep 3
  local i; for i in 1 2 3 4; do sh_ input swipe 720 2000 720 900 500; sleep 0.8; done; }
# (coordinates on the tests' 1080x2160 screen, mapped onto the phone by lib.sh)
# from an application to the task list, as the N9's empty top hook does (it closes the app)
to_tasks() { sh_ am start -W -a android.settings.SETTINGS >/dev/null; until_ok "top_activity | grep -q com.android.settings" 10; sleep 1
  sh_ input swipe 540 5 540 1500 350; until_ok "top_activity | grep -q HomeActivity" 10; sleep 1; }

deck_put "$DECK_N9"; open_page
check "no Gesture system choice any more" '! screen_has "text=\"Gesture system\""'
check "no Task list opens as setting (the last view is kept)" '! screen_has "text=\"Task list opens as\""'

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

# the task list keeps its last view: three a row stays three, through a restart and coming back from an app
deck_put "$DECK_N9"; sw_put 3 false; edges_wait
to_tasks
check "three a row, kept through a restart (span $(span), $(top_activity))" 'until_ok "[ \"\$(span)\" = 3 ]" 5'
to_tasks
check "back from an app: still three a row ($(span))" '[ "$(span)" = 3 ] && ! screen_has "text=\"Done\""'
sw_put 2 true; edges_wait
to_tasks
check "a carousel while the task list is a home view: two a row instead" 'until_ok "[ \"\$(span)\" = 2 ]" 5'
# the task list only on the bottom swipe (not a home view): the carousel, without the edit bar
deck_put "events,apps;|close;|;|;tasks|"; sw_put 2 true; edges_wait
# two applications open, so the carousel has cards to show; leaving one lands on the task list, as the carousel
for a in android.settings.SETTINGS android.settings.WIFI_SETTINGS; do sh_ am start -W -a $a >/dev/null; sleep 1.5; sh_ input keyevent HOME; sleep 2; done
check "a task list of its own swipe: leaving an app, it is the carousel ($(span))" '[ "$(span)" = 1 ]'
check "the carousel has no Done / Close all bar (edit mode only)" '! screen_has "text=\"Done\"" && ! screen_has "text=\"Close all\""'
look gestures_tasks_carousel
# a card in the carousel opens by zooming the application out of it (Android's recents); the grids keep the N9 slide
raw_sh logcat -c; sh_ input tap 540 1000; sleep 2
check "a carousel card opens with the zoom" 'raw_sh logcat -d -s EtesianRestore | grep -q "zoom from"'
check "and its application is in front" '! top_activity | grep -q HomeActivity'
sh_ input keyevent HOME; sleep 2
# its own swipe again goes back to the home screen; once more opens it, still as the carousel
sh_ input swipe 540 2158 540 1100 400; sleep 2.5
check "its own swipe again: back to the home screen" '[ "$(top_activity | grep -c HomeActivity)" = 1 ]'
sh_ input swipe 540 2158 540 1100 400; sleep 2.5
check "and its swipe opens it as the carousel" '[ "$(span)" = 1 ]'

# put back the user's own
deck_put "$was"
sw_put $(echo $sw0 | awk '{print ($1==""?2:$1), ($2==""?"false":$2)}')
pref_del tasks_view
home
check "the user's deck is back" '[ "$(deck_get)" = "$was" ]'
check "the launcher did not crash" '! crashed $LAUNCHER'
