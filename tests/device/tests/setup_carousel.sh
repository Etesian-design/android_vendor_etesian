# Owner 2026-12-02: no duplicate back buttons in the setup wizard, and its pages move like the home screen's carousel
# (SailfishOS): swipe left for the next page, right for the one before. No back button on the page, no plain Next
# button; a line says "Swipe left to continue". The page follows the finger and springs back when let go short.
W=org.lineageos.setupwizard; NAV=$W/.settings.NavigationSettingsActivity
sh_ input keyevent WAKEUP; sleep 1; sh_ wm dismiss-keyguard; sleep 1
open_page() { sh_ am start -W --activity-clear-task -n $NAV >/dev/null 2>&1; sleep 1.5; }
ui() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
right_of() { ui | grep -o "text=\"$1\"[^>]*bounds=\"[^\"]*\"" | grep -o "\]\[[0-9]*" | tr -d "]["; }
open_page; u=$(ui)
check "no back button on the page" '! echo "$u" | grep -q "content-desc=\"Navigate up\"\|content-desc=\"Back\"[^>]*setup"'
check "no Next button" '! echo "$u" | grep -q "text=\"Next\""'
# the hint's box reaches the screen's bottom; its padding lifts the text above the toolbar (without it: 153 px tall)
check "it says swipe left to continue, above the toolbar" 'b=$(echo "$u" | grep -o "text=\"Swipe left to continue\"[^>]*bounds=\"[^\"]*\"" | grep -o "[0-9]*\]" | tr -d "]" | tr "\n" " "); t=${b%% *}; e=${b#* }; e=${e%% *}; [ -n "$t" ] && [ $(( e - t )) -gt 250 ]'
x0=$(right_of Gestures)
sh_ input motionevent DOWN 800 1100; for x in 740 680 620 560 520; do sh_ input motionevent MOVE $x 1100; sleep 0.05; done; sleep 0.3
x1=$(right_of Gestures)
check "the page follows the finger" '[ -n "$x1" ] && [ $(( x0 - x1 )) -gt 150 ]'
sh_ input motionevent UP 520 1100; sleep 0.8
check "let go short, it springs back" '[ "$(right_of Gestures)" = "$x0" ]'
sh_ input swipe 300 1100 950 1100 150; sleep 1.5
check "swipe right goes back (the page closes)" '! sh_ dumpsys activity activities | grep topResumedActivity | grep -q NavigationSettingsActivity'
sh_ input keyevent HOME
