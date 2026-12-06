# 2026-12-06: every text field and every dialog's buttons have the N9 look (frameworks/base EtesianFieldLook,
# EtesianButtonLook): About phone's "Device name" dialog (the framework's AlertDialog, an EditText). Only looked at:
# backed out with BACK, the name is never changed. uiautomator can't read this screen (About phone's uptime keeps it
# from going idle), so the parts are found in the screenshot by their colours.
DENS=$(sh_ wm density | grep -o '[0-9]*' | tail -1)
sh_ am force-stop com.android.settings
unlock; sh_ am start -W -a android.settings.DEVICE_INFO_SETTINGS >/dev/null; sleep 2
sh_ input tap 540 745; sleep 2          # "Device name", the first row of a freshly opened About phone
shot field_dialog_look
read -r FIELD MAIN OTHER <<< "$(python3 -c "
from PIL import Image
im=Image.open('$SHOTS/field_dialog_look.png').convert('RGB'); W,H=im.size; px=im.load()
def box(test, y0=0, y1=1380):
    xs=[];ys=[]
    for y in range(y0,y1,2):
        for x in range(0,W,2):
            if test(px[x,y]): xs.append(x); ys.append(y)
    return f'{min(xs)},{min(ys)},{max(xs)},{max(ys)}' if len(xs)>20 else '-'
near=lambda c,t,e=14: all(abs(a-b)<=e for a,b in zip(c,t))
field=box(lambda c: near(c,(127,176,255),20))
main=box(lambda c: near(c,(69,145,255),10))
mb=main.split(',')
# the grey button's lit top half (#2A2A2A lit: up to #3F3F3F), lighter than the dialog behind it
other=box(lambda c: 54<=c[0]<=70 and abs(c[0]-c[1])<=3 and abs(c[0]-c[2])<=3, int(mb[3])+2, int(mb[3])+2*(int(mb[3])-int(mb[1]))) if main!='-' else '-'
print(field, main, other)")"
check "the field, a main button and another were drawn" '[ "$FIELD" != - ] && [ "$MAIN" != - ] && [ "$OTHER" != - ]'
IFS=, read fx1 fy1 fx2 fy2 <<< "$FIELD"; IFS=, read ax1 ay1 ax2 ay2 <<< "$MAIN"; IFS=, read bx1 by1 bx2 by2 <<< "$OTHER"
check "the field's edge is the typing blue, across the dialog ($((fx2-fx1)) px)" '[ $((fx2-fx1)) -gt 600 ]'
W=$((215 * DENS / 160))
check "the main button (accent) on top of the other (grey)" '[ $ay2 -lt $by1 ]'
check "both centred one above the other" '[ $(( (ax1+ax2)/2 - (bx1+bx2)/2 )) -le 6 ] && [ $(( (bx1+bx2)/2 - (ax1+ax2)/2 )) -le 6 ]'
check "both about 215dp wide (the lit top band curves in at the ends) ($((ax2-ax1)), $((bx2-bx1)) of $W px)" '[ $((ax2-ax1)) -ge $((W-50)) ] && [ $((ax2-ax1)) -le $((W+4)) ] && [ $((bx2-bx1)) -ge $((W-50)) ] && [ $((bx2-bx1)) -le $((W+4)) ]'
sh_ input keyevent BACK; sleep 1; sh_ input keyevent BACK; sleep 1
home; lock
