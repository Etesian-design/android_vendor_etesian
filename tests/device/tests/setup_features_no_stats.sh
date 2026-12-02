# Owner 2026-12-01: the setup wizard must be Etesian's. Its "LineageOS features" page offered to send usage data to
# LineageOS, switched on. Now the stats switch is gone and stats stay off; phones without a hardware keys switch skip the page.
W=org.lineageos.setupwizard
sh_ input keyevent WAKEUP; sleep 1; sh_ wm dismiss-keyguard; sleep 1
sh_ am start -W -n $W/.settings.LineageSettingsActivity >/dev/null 2>&1; sleep 2
check "the features page skips itself on a phone without a keys switch" \
  '! sh_ dumpsys activity activities | grep "topResumedActivity" | grep -q LineageSettingsActivity'
sh_ input keyevent HOME
