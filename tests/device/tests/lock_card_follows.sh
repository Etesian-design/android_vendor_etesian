# Lock screen: a notification card follows the finger all the way through the N9 swipe-to-open (2026-12-04: past
# Android's magnetic-swipe threshold the card jumped back to its place while the lock screen kept sliding, so it
# looked stuck or flickered). The test holds the swipe at two distances and reads the card's place each time.
post() { sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind "$@" >/dev/null; }
awake() { sh_ dumpsys power | grep -q "mWakefulness=Awake"; }
# Left edge of the card's title on screen (accessibility bounds include the card's translation).
card_x() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o 'text="Stack 1"[^>]*bounds="\[[0-9]*' | head -1 | grep -o '[0-9]*$'; }
card_y() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o 'text="Stack 1"[^>]*bounds="\[[0-9]*,[0-9]*' | head -1 | grep -o '[0-9]*$'; }
unlock; home; post cancel; post stack --ei count 1; sleep 1
sh_ svc power stayon true
lock; sleep 3   # let it reach standby first; the wake key does not leave it, the power key does
awake || sh_ input keyevent POWER; sleep 2.5
check "the lock screen is awake" awake
x0=$(card_x); y=$(( $(card_y) + 20 ))
check "the card is on the lock screen" '[ -n "$x0" ] && [ "$y" -gt 20 ]'
sh_ "input motionevent DOWN 200 $y; for x in 220 260 300 350 400 450 500; do input motionevent MOVE \$x $y; done"; sleep .4
x1=$(card_x); shot lock_card_follows_300
check "300 px: the card has moved with the finger ($x0 → $x1)" '[ -n "$x1" ] && [ $((x1 - x0)) -ge 240 ]'
sh_ "for x in 550 600 650 700; do input motionevent MOVE \$x $y; done"; sleep .4
x2=$(card_x); shot lock_card_follows_500
check "500 px, past the magnetic threshold: it still follows ($x0 → $x2)" '[ -n "$x2" ] && [ $((x2 - x0)) -ge 420 ]'
sh_ input motionevent CANCEL 700 $y; sleep 1.5
check "let go without opening: it is back in its place" '[ "$(card_x)" = "$x0" ]'
post cancel; sh_ svc power stayon false; unlock; home; lock
