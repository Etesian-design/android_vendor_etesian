# Owner 2026-11-27: two and three finger swipes inside the Applications view and the task list (not from an edge) do
# what Etesian settings → Home screen and gestures gives them (HomeSwipes); unassigned, the touch is the view's as
# before, and pinching the task list still zooms it. `input` has one pointer only: the multi-finger swipes are the
# launcher's test receiver injecting them (kind swipe; positions as fractions of the screen, so no mapping).
# The user's swipes, deck and ringer are put back at the end.
unlock
was=$(deck_get)
hs0=$(sh_ cat $DECK_PF | grep -o 'name="home_swipes">[^<]*' | cut -d'>' -f2)
ring0=$(sh_ settings get global mode_ringer)
tv0=$(sh_ cat $DECK_PF | grep -o 'name="tasks_view">[^<]*' | cut -d'>' -f2)
pref_put() { sh_ am force-stop $LAUNCHER
  sh_ "sed -e '/name=\"$1\"/d' -e 's@</map>@    <string name=\"$1\">$2</string>\n</map>@' $DECK_PF > /data/local/tmp/p.xml; cat /data/local/tmp/p.xml > $DECK_PF"; }
pref_del() { sh_ am force-stop $LAUNCHER; sh_ "sed -i '/name=\"$1\"/d' $DECK_PF"; }
swipe_n() { # fingers x y dx dy [spread]
  sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind swipe --ei fingers $1 --es x $2 --es y $3 --es dx $4 --es dy $5 ${6:+--ez spread true} >/dev/null; sleep 2; }
menu_on() { top_activity | grep -q StatusMenuActivity; }
ringer() { sh_ settings get global mode_ringer; }   # 0 silent, 2 normal
span() { sh_ cat /data/data/$LAUNCHER/shared_prefs/switcher.xml | grep -o 'name="span" value="[0-9]*"' | tr -dc '0-9'; }
pane_to() { home; local i; for i in 1 2 3 4 5 6; do [ "$(home_pane)" = "$1" ] && return 0; sh_ input swipe 100 1700 1000 1700 300; sleep 1.5; done; return 1; }

deck_put "$DECK_N9"
pref_put home_swipes "apps.2.up=status,apps.3.down=silent,tasks.3.left=silent,tasks.2.up=status"
# the task list opens three a row, so a pinch apart has a closer view to go to (two a row is the closest on home)
pref_put tasks_view 3
set_ringer NORMAL

# Applications: two fingers up, the status menu; three down, Silent; two down (nothing there): nothing happens
pane_to apps
check "on the Applications view" '[ "$(home_pane)" = apps ]'
swipe_n 2 0.5 0.6 0 -0.25
check "Applications, two fingers up: the status menu opens" 'until_ok menu_on 5'
sh_ input keyevent BACK; sleep 1.5; pane_to apps
swipe_n 3 0.5 0.4 0 0.25
check "Applications, three fingers down: Silent" 'until_ok "[ \"\$(ringer)\" = 0 ]" 5'
swipe_n 2 0.5 0.4 0 0.25
check "Applications, two fingers down (nothing assigned): nothing opens" '! menu_on && [ "$(ringer)" = 0 ]'
check "and the home screen is still on Applications" '[ "$(home_pane)" = apps ]'

# The task list (two applications open): three fingers left, back to ringing; a two finger pinch still zooms it
for a in android.settings.SETTINGS android.settings.WIFI_SETTINGS; do sh_ am start -W -a $a >/dev/null; sleep 1.5; sh_ input keyevent HOME; sleep 2; done
pane_to switcher
check "on the task list" '[ "$(home_pane)" = switcher ]'
swipe_n 3 0.6 0.5 -0.3 0
check "task list, three fingers left: Silent again turns ringing back on" 'until_ok "[ \"\$(ringer)\" = 2 ]" 5'
s0=$(span)
swipe_n 2 0.5 0.5 0 0 spread
check "task list, two fingers apart (a pinch, though two fingers up is assigned): it zooms ($s0 -> $(span))" '[ "$(span)" != "$s0" ] && ! menu_on'
swipe_n 2 0.5 0.6 0 -0.25
check "task list, two fingers up: the status menu" 'until_ok menu_on 5'
sh_ input keyevent BACK; sleep 1

# put back the user's own
deck_put "$was"
if [ -n "$hs0" ]; then pref_put home_swipes "$hs0"; else pref_del home_swipes; fi
if [ -n "$tv0" ]; then pref_put tasks_view "$tv0"; else pref_del tasks_view; fi
case "$ring0" in 0) set_ringer SILENT ;; 1) set_ringer VIBRATE ;; *) set_ringer NORMAL ;; esac >/dev/null 2>&1
home
check "the user's deck is back" '[ "$(deck_get)" = "$was" ]'
check "the launcher did not crash" '! crashed $LAUNCHER'
