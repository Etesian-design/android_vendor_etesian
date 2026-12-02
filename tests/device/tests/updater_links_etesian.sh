# Owner 2026-12-01: System updates should be Etesian's. Its Recent changes and Report issues buttons opened LineageOS pages;
# they now open Etesian's GitHub releases and issues.
tap_text() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
  b=$(sh_ cat /sdcard/u.xml | grep -o "text=\"$1\"[^>]*bounds=\"[^\"]*\"" | grep -o '[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*' | tr '][,' '   ')
  set -- $b; sh_ input tap $(( ($1+$3)/2 )) $(( ($2+$4)/2 )); }
opens_github() { sh_ input keyevent WAKEUP; sh_ wm dismiss-keyguard
  sh_ am start -W --activity-clear-task -n org.lineageos.updater/.UpdatesActivity >/dev/null; sleep 2; sh_ logcat -c
  tap_text "$1"; sleep 2; sh_ logcat -d | grep -q 'dat=https://github.com/'; r=$?; sh_ input keyevent BACK; return $r; }
check "Recent changes opens Etesian on GitHub" 'opens_github "Recent changes"'
check "Report issues opens Etesian on GitHub" 'opens_github "Report issues"'
sh_ am force-stop org.lineageos.updater
