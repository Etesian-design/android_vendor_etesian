# 2026-12-08: v0.11.0's setup wizard looped (Etesian features -> the theme page crashed -> back to Restore) and froze:
# a phone nobody could set up. The system-wide button look had replaced the background of Material's grouped buttons
# (the theme page's Light / Dark), which throw then. This walks the whole wizard as a new user does, page by page with
# swipes (Skip or Next where a page has no swipe), and fails on any crash, on a page coming back after a later one,
# or on getting stuck. The phone's setup state is put back afterwards.
P=org.lineageos.setupwizard
prov0=$(sh_ settings get global device_provisioned); usc0=$(sh_ settings get secure user_setup_complete)
sh_ svc power stayon true; unlock
sh_ logcat -c; sh_ logcat -b crash -c
sh_ "settings put global device_provisioned 0; settings put secure user_setup_complete 0"
sh_ pm enable $P/$P.wizardmanager.WizardManager >/dev/null; sh_ pm enable $P/$P.SetupWizardActivity >/dev/null
sh_ am start -n $P/.SetupWizardActivity >/dev/null; sleep 5
focus() { sh_ dumpsys window | grep -m1 mCurrentFocus | grep -o "[a-zA-Z0-9_.]*/[A-Za-z0-9_.\$]*" | sed 's/.*[./]//'; }
press() { # tap the first of the given labels on screen
  sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; local x; x=$(sh_ cat /sdcard/u.xml)
  for t in "$@"; do
    local b; b=$(echo "$x" | grep -o "text=\"$t\"[^>]*bounds=\"[^\"]*\"" | grep -o 'bounds="[^"]*"' | head -1)
    [ -n "$b" ] && { set -- $(echo "$b" | grep -o '[0-9]\+'); sh_ input tap $(( ($1+$3)/2 )) $(( ($2+$4)/2 )); return 0; }
  done; return 1; }
seen=""; last=""; stuck=0; back=""; steps=0
while [ $steps -lt 40 ]; do
  steps=$((steps+1)); f=$(focus)
  sh_ dumpsys window | grep -m1 mCurrentFocus | grep -q "com.bompotis.etesian.launcher/" && break   # home (or standby)
  if [ "$f" != "$last" ]; then
    echo "       page: $f"
    case " $seen " in *" $f "*) [ -z "$back" ] && back="$f after $last";; esac
    seen="$seen $f"; last="$f"; stuck=0
  else stuck=$((stuck+1)); fi
  [ $stuck -ge 5 ] && break
  if [ "$f" = FinishActivity ]; then sh_ input swipe 540 1900 540 600 400   # the last page: drag up, the logo opens onto the home screen
  elif [ "$f" = SubSettings ]; then sh_ input keyevent BACK          # opened something on a Settings page: back out
  elif [ $stuck -eq 0 ] && sh_ dumpsys window | grep -m1 mCurrentFocus | grep -q "$P/"; then
    sh_ input swipe 880 1300 200 1300 250                              # the wizard's own pages: the carousel's swipe
  else press "Skip" "Next" "Accept" "Done" "Start" "Got it" || sh_ input swipe 880 1300 200 1300 250; fi
  sleep 3
done
for _ in 1 2 3 4 5 6 7 8; do [ "$(sh_ settings get secure user_setup_complete)" = 1 ] && sh_ dumpsys window | grep -m1 mCurrentFocus | grep -q "com.bompotis.etesian.launcher/" && break; sleep 2; done   # the finish animation
done_=$(sh_ settings get secure user_setup_complete)
check "the wizard finished and left for the home screen (last page: $last)" '[ "$done_" = 1 ] && sh_ dumpsys window | grep -m1 mCurrentFocus | grep -q "com.bompotis.etesian.launcher/"'
check "no page came back after a later one (${back:-none})" '[ -z "$back" ]'
c=$(sh_ logcat -d -b crash | grep -m1 -A2 "Process: \($P\|com.android.settings\)" | tr '\n' ' ' | cut -c1-200)
check "nothing crashed on the way (${c:-none})" '[ -z "$c" ]'
sh_ "settings put global device_provisioned ${prov0:-1}; settings put secure user_setup_complete ${usc0:-1}"
sh_ pm disable $P/$P.SetupWizardActivity >/dev/null; sh_ pm disable $P/$P.wizardmanager.WizardManager >/dev/null
sh_ svc power stayon false; home; lock
