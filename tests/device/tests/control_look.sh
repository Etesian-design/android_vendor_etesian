# 2026-12-07: radio buttons, check boxes, sliders and progress bars in every app, whichever library made them, have the
# N9 look (frameworks/base EtesianControlLook). Radio buttons: Settings' screen timeout page (grey squircles, the chosen
# one an accent rim with an accent squircle in it). Sliders: Display size and text (accent fill, dark groove, white
# thumb). Found by colour (Settings pages that redraw keep uiautomator from dumping).
unlock; sh_ am start -S -W -a android.settings.DISPLAY_SETTINGS >/dev/null; sleep 2
tap_text "Screen timeout" || { sh_ input swipe 540 1600 540 600 300; sleep 1; tap_text "Screen timeout"; }; sleep 2
shot control_look_radio; A exec-out screencap -p > /tmp/control_radio.png
sh_ am start -S -W -a android.settings.TEXT_READING_SETTINGS >/dev/null; sleep 2; sh_ input swipe 540 1500 540 900 300; sleep 1
shot control_look_slider; A exec-out screencap -p > /tmp/control_slider.png
read rims chosen <<< "$(python3 -I -c "
from PIL import Image
im=Image.open('/tmp/control_radio.png').convert('RGB'); W,H=im.size; p=im.load()
# the radio column (left of the labels): rows of rim grey (#C8C8C8) and of accent (#4591FF), counted as separate runs
def runs(f):
    n=0; was=False
    for y in range(200,H-200):
        on=any(f(p[x,y]) for x in range(30,130))
        if on and not was: n+=1
        was=on
    return n
grey=lambda c: all(abs(v-200)<=20 for v in c)
acc=lambda c: abs(c[0]-69)<=25 and abs(c[1]-145)<=25 and c[2]>=220
print(runs(grey), runs(acc))")"
check "radio buttons are grey squircles ($rims rims)" '[ "$rims" -ge 4 ]'
check "the chosen one is the accent ($chosen)" '[ "$chosen" -ge 1 ] && [ "$chosen" -le 2 ]'
read sliders <<< "$(python3 -I -c "
from PIL import Image
im=Image.open('/tmp/control_slider.png').convert('RGB'); W,H=im.size; p=im.load()
# a slider row: a white thumb, the accent just left of it and the dark groove just right of it
n=0; y=200
while y<H-200:
    xs=[x for x in range(150,W-150) if min(p[x,y])>=235]
    ok=False
    if 30<=len(xs)<=120:
        l,r=xs[0],xs[-1]
        L=p[max(0,l-25),y]; R=p[min(W-1,r+25),y]
        acc=L[2]>=200 and L[0]<=120
        groove=all(30<=v<=90 for v in R) and abs(R[0]-R[2])<=12
        ok=acc and groove
    if ok: n+=1; y+=60
    else: y+=1
print(n)")"
check "sliders: accent fill, white thumb, dark groove ($sliders)" '[ "$sliders" -ge 2 ]'
home; lock
