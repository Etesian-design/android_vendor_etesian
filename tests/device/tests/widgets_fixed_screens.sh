# Request 2026-10-29: lists inside widgets (mail, feeds) could not be scrolled, as the Widgets view
# scrolled instead. Option: fixed screens that fit the display and do not scroll while their widgets fit.
# 2026-11-25: more screens are more Widgets cards on the gesture deck.
W=~/android/lineage/packages/apps/EtesianLauncher/app/src/main/java/com/bompotis/etesian/launcher/WidgetsPage.kt
check "a fixed screen's scroll view only scrolls when it holds too much" 'grep -q "private fun can() = !fixed || overflowing" $W'
check "one widget host shared by every screen" 'grep -q "sharedHost ?: Host" $W'
unlock
P=/data/data/$LAUNCHER/shared_prefs/widgets.xml
sh_ cp $P /data/local/tmp/wfbak.xml
wp=$(pref_switch home Widgets 1)
# Five 4x2 notes widgets: more than one screen holds. Added to the scrolling list (fixed screens would
# refuse those that do not fit), whatever layout the phone had; that layout is put back at the end.
was_layout=$(pref_list home "Widgets layout" "One scrolling list")
sh_ "echo \"<?xml version='1.0' encoding='utf-8' standalone='yes' ?><map><string name=\\\"widget_items\\\"></string></map>\" > /data/local/tmp/wempty.xml"
widgets_put /data/local/tmp/wempty.xml; home
widgets_pane
for _ in 1 2 3 4 5; do sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind widget --es cls BelleNotesWidget >/dev/null; sleep 0.7; done
saved() { sh_ cat $P | grep -o "name=\"$1\">[^<]*" | cut -d'>' -f2 | tr ',' '\n' | grep -c .; }
n_list=$(saved widget_items)
check "five widgets on the list ($n_list)" '[ "$n_list" = 5 ]'
pref_list home "Widgets layout" "Fixed screens (no scrolling)" >/dev/null
home; widgets_pane; sleep 1
count() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o 'class="android.appwidget.AppWidgetHostView"' | grep -c .; }
top() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o 'class="android.appwidget.AppWidgetHostView"[^>]*bounds="\[[0-9]*,[0-9]*' | head -1 | grep -o '[0-9]*$'; }
t0=$(top)
sh_ input swipe 540 1700 540 500 300; sleep 1; t1=$(top)
# 2026-11-25: each Widgets card is one screen; a screen holding more than fits scrolls (nothing to spill onto).
check "a fixed screen holding more than fits scrolls (first widget at $t0, then $t1)" '[ -n "$t0" ] && [ -n "$t1" ] && [ "$t1" -lt "$t0" ]'
# Several Widgets cards (2026-11-25, owner): each its own screen with its own widgets.
was_deck=$(deck_get)
deck_put "widgets#1,$was_deck"
home; widgets_pane; sleep 1
sh_ input swipe 100 1200 1000 1200 300; sleep 1.5
check "a second Widgets card to the left of the first ($(home_pane))" '[ "$(home_pane)" = "widgets#1" ]'
check "with its own widgets (none yet: $(count))" '[ "$(count)" = 0 ]'
shot widgets_second_card
deck_put "$was_deck"
pref_list home "Widgets layout" "${was_layout:-One scrolling list}" >/dev/null
widgets_put /data/local/tmp/wfbak.xml
pref_switch home Widgets "$wp" >/dev/null; home
check "launcher did not crash" '! crashed $LAUNCHER'
