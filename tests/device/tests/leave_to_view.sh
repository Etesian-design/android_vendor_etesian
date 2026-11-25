# Etesian settings → Gestures (2026-11-25, the gesture deck): an application swiped away lands where its edge's hook says:
# a home view on the hook (it stays on the deck), or the N9's task list when the hook is empty.
P=/data/data/$LAUNCHER/shared_prefs/com.bompotis.etesian.launcher_preferences.xml
backup=/data/local/tmp/leave_prefs.xml; sh_ cp $P $backup
app() { sh_ am start -a android.settings.SETTINGS >/dev/null; sleep 2.5; }
unlock
deck_put 'events,apps,tasks;|close;events|;apps|;|'; home; sleep 2
app; sh_ input swipe 2 1100 900 1100 200; sleep 2.5
check "from the left: Events ($(home_pane))" '[ "$(home_pane)" = events ]'
app; sh_ input swipe 1077 1100 150 1100 200; sleep 2.5
check "from the right: Applications ($(home_pane))" '[ "$(home_pane)" = apps ]'
app; sh_ "input motionevent DOWN 540 2155; for y in \$(seq 2155 -80 700); do input motionevent MOVE 540 \$y; done; input motionevent UP 540 700"; sleep 2.5
check "from the bottom, empty: the task list, as on the N9 ($(home_pane))" '[ "$(home_pane)" = switcher ]'
# On the home screen a hook with a home view does nothing of its own, even right at the edge and with home started by
# name (it was taken for an application and the swipe landed on the hook's view): the swipe only pages the row.
deck_put 'events,apps,tasks;|close;tasks|;|;|'; home; sleep 2
sh_ am start -n $LAUNCHER/.HomeActivity --ei etesian.page 1 >/dev/null; sleep 2
p0=$(home_pane); sh_ input swipe 2 1100 600 1100 200; sleep 2
check "on the home screen the left swipe just pages ($p0 → $(home_pane)), not to the task list" '[ "$p0" = apps ] && [ "$(home_pane)" = events ]'
# Close app on a side: the app closes and the swipe still lands on its hook's view.
deck_put 'events,apps,tasks;|close;|;apps|close;|'; home; sleep 2
sh_ am start -n com.android.calculator2/.Calculator >/dev/null 2>&1; sleep 2
sh_ input swipe 1077 1100 150 1100 200; sleep 2.5
check "Close app on the right: lands on Applications ($(home_pane))" '[ "$(home_pane)" = apps ]'
check "and Calculator is closed" '! sh_ dumpsys activity recents | grep -q "realActivity=com.android.calculator2"'
sh_ am force-stop $LAUNCHER; sh_ "cat $backup > $P"; sh_ rm $backup; home
check "launcher did not crash" '! crashed $LAUNCHER'
