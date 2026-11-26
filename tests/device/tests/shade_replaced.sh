# User 2026-11-26: Android's own notification shade opened on the phone (the music test opened it with
# `cmd statusbar expand-notifications`); it should be replaced by ours completely. Now whatever asks for it gets
# ours: notifications open the Events view, quick settings open the status menu; Android's shade never shows.
# Over the lock screen nothing opens (its notifications are on the lock screen itself).
SYSUI=com.android.systemui
# Android's shade or quick settings on screen: its header, quick settings or "Clear all" (the frame and the notification
# list themselves are always there, holding the lock screen's notifications)
stock_shade() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -qE "resource-id=\"$SYSUI:id/(quick_settings_panel|quick_qs_panel|clear_all|shade_header|qs_footer_actions)|text=\"Clear all\""; }
events_on() { [ "$(sh_ settings get secure etesian_events_showing)" = 1 ]; }
menu_on() { top_activity | grep -q StatusMenuActivity; }
unlock; home
sh_ cmd statusbar expand-notifications; sleep 2
check "asked for notifications: the Events view opens" 'until_ok events_on 5'
check "and not Android's shade" '! stock_shade'
look shade_replaced_events
home
sh_ cmd statusbar expand-settings; sleep 2
check "asked for quick settings: the status menu opens" 'until_ok menu_on 5'
check "and not Android's quick settings" '! stock_shade'
look shade_replaced_menu
sh_ input keyevent BACK; sleep 1; home
sh_ input keyevent NOTIFICATION; sleep 2
check "the notification key: the Events view" 'until_ok events_on 5'
check "and not Android's shade" '! stock_shade'
home
sh_ cmd statusbar expand-notifications; sleep 1; sh_ cmd statusbar collapse; sleep 1
check "asked to toggle: Android's shade still never shows" '! stock_shade'
# dragged down from the top (where Android's status bar would pull its shade): ours, never Android's
sh_ am start -W -a android.settings.SETTINGS >/dev/null; sleep 1.5
for x in 200 720 1300; do sh_ input swipe $x 10 $x 1600 400; sleep 1.5
  check "dragged down from the top of an application ($x): not Android's shade" '! stock_shade'
  sh_ am start -W -a android.settings.SETTINGS >/dev/null; sleep 1; done
home; sh_ input swipe 720 10 720 1600 400; sleep 1.5
check "dragged down from the top of home: not Android's shade" '! stock_shade'
home
lock; sh_ input keyevent WAKEUP; sleep 1.5
sh_ cmd statusbar expand-settings; sleep 2
check "on the lock screen: nothing opens over it" '! stock_shade && ! menu_on'
unlock; home
check "SystemUI did not crash" '! crashed $SYSUI'
check "the launcher did not crash" '! crashed $LAUNCHER'
