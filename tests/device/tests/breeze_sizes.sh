# Etesian settings → Breeze: handle thickness and height, floating button size (2026-11-18, user). From a bottom-bar
# button (48 dp) up to three app icons, and never more than a quarter of the screen. Raw phone pixels.
P=/data/data/$LAUNCHER/shared_prefs/com.bompotis.etesian.launcher_preferences.xml
backup=/data/local/tmp/bsize_prefs.xml; sh_ cp $P $backup
frame() { raw_sh dumpsys window windows | grep -A40 "Window{[^ ]* u0 $1}" | grep -o "frame=\[[0-9-]*,[0-9-]*\]\[[0-9-]*,[0-9-]*\]" | head -1 | grep -o '[0-9-]\+' | tr '\n' ' '; }
D=$(raw_sh wm density | grep -o '[0-9]*' | tail -1); px() { echo $(( $1 * D / 160 )); }
RW=$(raw_sh wm size | grep -o '[0-9]*x[0-9]*' | tail -1 | cut -dx -f1); RH=$(raw_sh wm size | grep -o 'x[0-9]*' | tail -1 | tr -d x)
setp() { sh_ am force-stop $LAUNCHER; sh_ "sed -e '/name=\"side_sense\"/d' -e '/name=\"sidebar_side\"/d' -e '/name=\"breeze_/d' -e 's#</map>#    <boolean name=\"side_sense\" value=\"true\" />\n    <string name=\"sidebar_side\">$1</string>\n    <int name=\"breeze_thickness\" value=\"$2\" />\n    <int name=\"breeze_height\" value=\"$3\" />\n    <int name=\"breeze_button_size\" value=\"$4\" />\n</map>#' $P > /data/local/tmp/bs.xml; cat /data/local/tmp/bs.xml > $P; rm /data/local/tmp/bs.xml"; home; sleep 2; }
unlock
setp right 20 100 56
read L T R B <<< "$(frame EtesianBreeze)"
check "height 100 dp ($((B-T)) px)" '[ $((B-T)) -eq $(px 100) ]'
# 2026-11-25 (owner): the handle's gap from the edge is a setting (curved and flat screens differ), small by default
# so it stays out of the app. Measured on a black app: the lit columns of the handle at its middle, from the edge.
edges() { sh_ am start -W -n com.android.calculator2/.Calculator >/dev/null; sleep 1.5; command adb exec-out screencap -p > $SHOTS/bz_$1.png
  read L T R B <<< "$(frame EtesianBreeze)"
  python3 -c "
from PIL import Image; im=Image.open('$SHOTS/bz_$1.png').convert('L'); W,H=im.size; y=($T+$B)//2
cols=[x for x in range(W-300,W) if im.getpixel((x,y))>120]
print(W-min(cols), W-max(cols)) if cols else print('0 0')"; }
setoff() { sh_ am force-stop $LAUNCHER; sh_ "sed -e '/name=\"breeze_offset\"/d' -e 's#</map>#    <int name=\"breeze_offset\" value=\"$1\" />\n</map>#' $P > /data/local/tmp/bs.xml; cat /data/local/tmp/bs.xml > $P; rm /data/local/tmp/bs.xml"; home; sleep 2; }
setp right 12 140 56; read IN0 OUT0 <<< "$(edges def)"
check "default: the handle hugs the edge (outer edge $OUT0 px, inner $IN0 px; at most 4 dp and 16 dp)" '[ "$IN0" -gt 0 ] && [ $OUT0 -le $(( $(px 4) + 3 )) ] && [ $IN0 -le $(( $(px 16) + 3 )) ]'
setoff 24; read IN24 OUT24 <<< "$(edges off24)"
check "gap 24 dp: the handle that far in ($OUT24 px)" '[ $((OUT24 - $(px 24))) -le 3 ] && [ $(($(px 24) - OUT24)) -le 3 ]'
check "gap 24 dp: same thickness ($((IN24-OUT24)) vs $((IN0-OUT0)))" '[ $(( (IN24-OUT24) - (IN0-OUT0) )) -le 3 ] && [ $(( (IN0-OUT0) - (IN24-OUT24) )) -le 3 ]'
setoff 0; read L T R B <<< "$(frame EtesianBreeze)"; W0=$((R-L))
setoff 4; read L T R B <<< "$(frame EtesianBreeze)"; W4=$((R-L))
check "the default gap keeps the touch window as before: 32 dp ($W4 px)" '[ $((W4 - $(px 32))) -le 2 ] && [ $(($(px 32) - W4)) -le 2 ]'
check "a smaller gap never narrows the touch window ($W0 vs $W4)" '[ $W0 -eq $W4 ]'
setp right 20 100 56
read L T R B <<< "$(frame EtesianBreeze)"
setp right 12 9999 56
read L T R B <<< "$(frame EtesianBreeze)"
check "height never past a quarter of the screen ($((B-T)) <= $((RH/4)))" '[ $((B-T)) -le $((RH/4)) ]'
setp right 12 10 56
read L T R B <<< "$(frame EtesianBreeze)"
check "height never under a bottom-bar button (48 dp: $((B-T)))" '[ $((B-T)) -ge $(( $(px 48) - 1 )) ]'
setp free 12 140 120
read L T R B <<< "$(frame EtesianBreeze)"
check "button 120 dp ($((R-L)) px), square" '[ $((R-L)) -eq $(px 120) ] && [ $((B-T)) -eq $(px 120) ]'
setp free 12 140 9999
read L T R B <<< "$(frame EtesianBreeze)"
check "button never past a quarter of the screen ($((R-L)) <= $((RW/4)))" '[ $((R-L)) -le $((RW/4)) ]'
# The sliders on the settings page.
sh_ am start -S -n $LAUNCHER/.SettingsActivity --es section sidesense >/dev/null; sleep 2.5
for t in "Handle thickness" "Distance from the edge" "Handle height" "Floating button size"; do check "slider: $t" "tap_text '$t'"; done
check "sliders are N9 settings rows, no dialog" '! sh_ dumpsys window windows | grep -q "mCurrentFocus.*Dialog"'
sh_ input keyevent BACK; sleep 0.5
sh_ am force-stop $LAUNCHER; sh_ "cat $backup > $P"; sh_ rm $backup; home
check "launcher did not crash" '! crashed $LAUNCHER'
