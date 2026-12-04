# Owner 2026-12-02: line spacing is a setting; a photo can be made of few dots (more black screen); the picture drifts to
# spare the pixels; nine patterns; and the settings preview stays at the top while the page scrolls.
cfg0=$(sh_ settings get secure etesian_standby); t0=$(sh_ date +%s)
cfg() { sh_ "settings put secure etesian_standby '$1'"; }
page() { sh_ am start -W --activity-clear-task -n $LAUNCHER/.standby.StandbySettingsActivity >/dev/null; sleep 2; }
bounds() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o "content-desc=\"$1\"[^>]*bounds=\"[^\"]*\"" | head -1 | grep -o 'bounds=.*'; }
two='"lines":[{"parts":[{"t":"AAAA"}]},{"parts":[{"t":"BBBB"}]}]'
gap() { cfg "{$two,\"clock\":false,\"icons\":false,\"battery\":false,\"spacing\":$1}"
  sh_ svc power stayon false; sh_ input keyevent HOME; sleep 1; sh_ input keyevent SLEEP; sleep 5
  adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('L').resize((540,1080)); w,h=im.size
rows=[y for y in range(h) if max(im.getpixel((x,y)) for x in range(0,w,2))>90]
bands=[]
for y in rows:
  if bands and y-bands[-1][1]<=3: bands[-1][1]=y
  else: bands.append([y,y])
print(bands[-1][0]-bands[-2][1] if len(bands)>=2 else 0)"   # the two lines are the last bands; anything lit above is not them
  wake; sh_ svc power stayon true; sh_ wm dismiss-keyguard; sleep 1; }
g1=$(gap 100); g2=$(gap 250); echo "       gap at 100%: $g1, at 250%: $g2"
check "line spacing is a setting" '[ "$g2" -gt $(( g1 + 10 )) ]'
cfg "{$two}"; page
b0=$(bounds Preview); sh_ input swipe 540 1900 540 700 400; sleep 1; b1=$(bounds Preview)
check "the preview stays put while the page scrolls" '[ -n "$b0" ] && [ "$b0" = "$b1" ]'
for i in 1 2 3 4 5 6 7 8; do sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -q 'content-desc="Add a pattern"' && break; sh_ input swipe 540 1900 540 900 300; sleep 1; done
n=0; for p in Flower Skyline Dandelion Bamboo Waves Leaf Owl; do
  tap_desc "Add a pattern"; sleep 1; tap_text $p; sleep 1.5
  c=$(sh_ settings get secure etesian_standby | grep -o "pic-[0-9]*.png" | wc -l); [ "$c" -gt "$n" ] && n=$c
  cfg "{$two}"; page; for i in 1 2 3 4 5 6 7 8; do sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -q 'content-desc="Add a pattern"' && break; sh_ input swipe 540 1900 540 900 300; sleep 1; done
done
check "seven more patterns can be added" '[ "$(sh_ find /data/data/$LAUNCHER/files/standby -name "pic-*.png" -newermt @$t0 | wc -l)" -ge 7 ]'
sh_ input keyevent BACK
if [ "$cfg0" = null ]; then sh_ settings delete secure etesian_standby >/dev/null; else sh_ "settings put secure etesian_standby '$cfg0'"; fi
sh_ "find /data/data/$LAUNCHER/files/standby -name 'pic-*.png' -newermt @$t0 -delete" >/dev/null 2>&1
check "settings restored" '[ "$(sh_ settings get secure etesian_standby)" = "$cfg0" ]'
check "launcher did not crash" '! crashed $LAUNCHER'
home
