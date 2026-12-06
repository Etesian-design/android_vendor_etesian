#!/bin/bash
# On-device regression tests for the Etesian ROM. Needs adb root. Usage: run.sh [test-name...]
cd "$(dirname "$0")" && . ./lib.sh
# System apps running from an update in /data (an old adb install) are not what the build has: tests would judge a
# stale copy (2026-12-06: an old Settings showed "kB/s" for "LineageOS version"). Named so it's never a surprise.
stale=$(command adb shell 'for p in $(pm list packages -s | cut -d: -f2); do pm path $p | grep -q "^package:/data/app" && echo $p; done' 2>/dev/null | tr -d '\r' | tr '\n' ' ')
[ -n "$stale" ] && echo "NOTE: these system apps run an update from /data, not the build's copy: $stale(pm uninstall-system-updates <pkg>)"
adb root >/dev/null 2>&1; sleep 2
# Silent for the whole run: Do Not Disturb in total silence and the ringer silent (no ring, notification
# or touch sounds even when a test turns Do Not Disturb off); both put back at the end or on Ctrl-C.
# Android 17 ignores zen_mode written through settings and refuses volume 0 from the shell, hence
# set_dnd and set-ringer-mode.
_zen0=$(adb shell settings get global zen_mode | tr -d '\r'); _ring0=$(adb shell settings get global mode_ringer | tr -d '\r')
quiet_on() { set_zen 2; adb shell cmd audio set-ringer-mode SILENT; }
quiet_off() { set_zen "${_zen0:-0}"; adb shell cmd audio set-ringer-mode $(echo "${_ring0:-2}" | sed 's/0/SILENT/;s/1/VIBRATE/;s/2/NORMAL/'); }
# The screen stays on for the whole run (a test can take longer than the screen timeout); put back at the end.
_awake0=$(adb shell settings get global stay_on_while_plugged_in | tr -d '\r')
quiet_on; adb shell svc power stayon true
trap 'quiet_off; adb shell settings put global stay_on_while_plugged_in "${_awake0:-0}"' EXIT
# The user's own settings (extras, Widgets view): every test must leave them as it found them.
user_state() { unlock >/dev/null; sh_ settings list secure | grep '^etesian_extra_' | sort; echo "widgets=$(pref_switch home Widgets)"; }
# An interrupted run (Ctrl-C, killed) must not leave a test's changes behind: put back the
# launcher settings and the extras as they were before the test that was running.
LP=/data/data/com.bompotis.etesian.launcher/shared_prefs/com.bompotis.etesian.launcher_preferences.xml
interrupted() { echo "interrupted: restoring the user's settings"
  sh_ "am force-stop com.bompotis.etesian.launcher; cat /data/local/tmp/run_user_prefs.bak > $LP"
  [ -n "$_deck0" ] && deck_put "$_deck0"; [ -n "$_sw0" ] && { set -- $_sw0; sw_put ${1:-2} ${2:-false}; }
  echo "$_us0" | grep '^etesian_extra_' | while IFS== read -r k v; do sh_ settings put secure "$k" "$v"; done
  quiet_off; adb shell settings put global stay_on_while_plugged_in "${_awake0:-0}"; exit 130; }
trap interrupted INT TERM HUP
for t in ${@:-tests/*.sh}; do [ -f "$t" ] || t=tests/$t.sh; echo "== $(basename "$t" .sh)"
  # Every test starts from Settings' main screen: a page left open (by an earlier test, or the last run) would come
  # back in front of the next "am start SETTINGS" (2026-11-21: Ambient display, left by standby_n9, broke three tests).
  # A force-stop keeps the task and its page stack, so the tasks themselves are removed.
  for _id in $(sh_ am stack list | grep -E 'taskId=[0-9]+: (com\.android\.settings|org\.lineageos\.settings\.device)/' | sed 's/.*taskId=\([0-9]*\).*/\1/'); do
    sh_ am stack remove "$_id"; done
  # Every test starts from the N9 deck (the task list a home view) and two cards a row, whatever the user has set
  # (2026-11-27: a deck with the task list on a swipe only, for the carousel, broke every test that pages to it); the
  # user's deck and task list view are put back after it.
  _deck0=$(deck_get); _sw0=$(sw_get); sw_put 2 false; [ "$_deck0" = "$DECK_N9" ] || deck_put "$DECK_N9"; edges_wait
  _us0=$(user_state); sh_ "cp $LP /data/local/tmp/run_user_prefs.bak"; . "$t"; _us1=$(user_state)
  [ "$(deck_get)" = "$_deck0" ] || deck_put "$_deck0"; set -- $_sw0; sw_put ${1:-2} ${2:-false}; home
  check "left the user's settings as they were" '[ "$_us0" = "$_us1" ]'
  [ "$_us0" = "$_us1" ] || diff <(echo "$_us0") <(echo "$_us1") | grep '^[<>]' | sed 's/^/       /'
  # Restore only from a sane snapshot, and only by writing values back (never deleting).
  [ "$_us0" = "$_us1" ] || ! echo "$_us0" | grep -q "^etesian_extra_" || {
    diff <(echo "$_us0") <(echo "$_us1") | sed 's/^/     /'
    echo "$_us0" | grep '^etesian_extra_' | while IFS== read -r k v; do sh_ settings put secure "$k" "$v"; done
    pref_switch home Widgets "$(echo "$_us0" | sed -n 's/^widgets=//p')" >/dev/null; home; }
done
sh_ input keyevent SLEEP   # leave it locked like a user's phone: burn-in, and standby bugs only show locked
echo "passed $PASS, failed $FAIL"; [ $FAIL -eq 0 ]
