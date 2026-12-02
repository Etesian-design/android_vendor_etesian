# Owner 2026-12-02: the setup wizard's Gestures page showed Android's swipe-up animation. It now plays the N9's swipes
# (brand/setupwizard/gestures_lottie.py): its app is Etesian blue and it moves.
W=org.lineageos.setupwizard
sh_ input keyevent WAKEUP; sleep 1; sh_ wm dismiss-keyguard; sleep 1
sh_ am start -W -n $W/.settings.NavigationSettingsActivity >/dev/null 2>&1; sleep 1
sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
B=$(sh_ cat /sdcard/u.xml | grep -o 'navigation_illustration"[^>]*bounds="[^"]*"' | grep -o '[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*' | tr '][,' '   ')
frame() { adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
x0,y0,x1,y1=map(int,'$B'.split()); im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('RGB').crop((x0,y0,x1,y1))
px=list(im.getdata()); print(sum(1 for r,g,b in px if abs(r-61)<25 and abs(g-155)<25 and b>200))"; }
a=$(frame); sleep 1.3; b=$(frame); sleep 1.3; c=$(frame)
check "the animation shows the app in Etesian blue" '[ $(( a + b + c )) -gt 500 ]'
check "the animation moves" '[ "$a" != "$b" ] || [ "$b" != "$c" ]'
sh_ input keyevent BACK
