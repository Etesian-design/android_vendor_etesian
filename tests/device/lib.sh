# Shared helpers for the on-device regression tests (run.sh). Silent: no alarms, sounds or calls.
PASS=0; FAIL=0
LAUNCHER=com.bompotis.etesian.launcher
# Its source, a repository of its own.
LAUNCHER_SRC=${LAUNCHER_SRC:-$HOME/Git/etesian-launcher}
# The settings pages are an app of their own in the ROM; the classes keep the launcher's names.
ES=com.bompotis.etesian.settings/com.bompotis.etesian.launcher
ok()   { PASS=$((PASS+1)); echo "  ok   $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
sh_() { adb shell "$@" | tr -d '\r'; }
# The phone's own pixels, never mapped: for measuring sizes (with the phone's own density, raw_sh wm density).
raw_sh() { command adb shell "$@" | tr -d '\r'; }
# adb itself, unmapped: real screen coordinates (screenshots and dumps).
A() { command adb "$@"; }
# The tests are written for the Pro1-X's 1080x2160 screen. On another screen every tap, swipe and drag is mapped onto it,
# every UI dump's bounds and every screenshot back to 1080x2160. Widths scale by W/1080; heights keep that scale at the top
# (frame 0-900) and the bottom (frame 1260-2160, anchored to the bottom edge, where the bottom bar is), and the middle
# band stretches to fill the rest. One to one both ways, so a point read from the screen can be tapped again.
_SIZE=$(command adb shell wm size | tr -d '\r' | grep -o '[0-9]*x[0-9]*' | tail -1)
_W=${_SIZE%x*}; _H=${_SIZE#*x}
_PT=$(( 900 * _W / 1080 )); _PB=$(( _H - 900 * _W / 1080 ))
_map_png() { python3 -c "
import sys, io
from PIL import Image
im = Image.open(io.BytesIO(sys.stdin.buffer.read())); W, H = im.size
if W != 1080 or H != 2160:
    pt, pb = round(900 * W / 1080), H - round(900 * W / 1080)
    out = Image.new(im.mode, (1080, 2160))
    out.paste(im.crop((0, 0, W, pt)).resize((1080, 900)), (0, 0))
    out.paste(im.crop((0, pt, W, pb)).resize((1080, 360)), (0, 900))
    out.paste(im.crop((0, pb, W, H)).resize((1080, 900)), (0, 1260)); im = out
b = io.BytesIO(); im.save(b, 'PNG'); sys.stdout.buffer.write(b.getvalue())"; }
_map_bounds() { python3 -c "
import sys, re
W, H, PT, PB = $_W, $_H, $_PT, $_PB; s = W / 1080
def y(v):
    v = int(v)
    if v <= PT: return round(v / s)
    if v >= PB: return round(2160 - (H - v) / s)
    return round(900 + (v - PT) * 360 / (PB - PT))
def f(m): return '[%d,%d][%d,%d]' % (round(int(m[1]) / s), y(m[2]), round(int(m[3]) / s), y(m[4]))
sys.stdout.write(re.sub(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', f, sys.stdin.read()))"; }
# Mapped on the phone, so coordinates computed there (loops in the command) are mapped too.
_DEV_INPUT='_x() { echo $(( $1 * '$_W' / 1080 )); }
_y() { if [ $1 -le 900 ]; then echo $(( $1 * '$_W' / 1080 )); elif [ $1 -ge 1260 ]; then echo $(( '$_H' - (2160 - $1) * '$_W' / 1080 ));
  else echo $(( '$_PT' + ($1 - 900) * ('$_PB' - '$_PT') / 360 )); fi; }
input() { case "$1" in
  tap) /system/bin/input tap $(_x $2) $(_y $3) ;;
  swipe) /system/bin/input swipe $(_x $2) $(_y $3) $(_x $4) $(_y $5) $6 ;;
  motionevent) /system/bin/input motionevent $2 $(_x $3) $(_y $4) ;;
  *) /system/bin/input "$@" ;; esac; }'
if [ "$_SIZE" != 1080x2160 ]; then
adb() {
  if [ "$1" = exec-out ] && [ "$2" = screencap ]; then command adb "$@" | _map_png
  elif [ "$1" = shell ] && [ "$*" = "shell wm size" ]; then echo "Physical size: 1080x2160"
  elif [ "$1" = shell ] && [ "$*" = "shell wm density" ]; then command adb shell wm density | tr -d '\r' | awk -v W="$_W" '{ n=$NF; $NF=int(n*1080/W); print }'
  elif [ "$1" = shell ] && [[ "$*" =~ input\ (tap|swipe|motionevent) ]]; then shift; command adb shell "$_DEV_INPUT; $*"
  elif [ "$1" = shell ] && [[ "$*" =~ \.xml ]] && [[ ! "$*" =~ uiautomator\ dump ]]; then command adb "$@" | _map_bounds
  else command adb "$@"; fi; }
fi
home() { sh_ input keyevent HOME >/dev/null; sleep 1.5; }
# Etesian settings → Events and notifications → Feeds, where the Feeds app's connections are managed.
feeds_settings() { sh_ am start -W --activity-clear-task -n $ES.SettingsActivity --es section feeds >/dev/null 2>&1; sleep 1.5; }
# Just after a boot the lock screen ignores the first dismiss: until it is really gone, try again.
unlock() { local i; for i in 1 2 3 4 5; do sh_ input keyevent WAKEUP; sleep 1; sh_ wm dismiss-keyguard >/dev/null 2>&1; sleep 1
  sh_ dumpsys window | grep -q "isKeyguardShowing=true" || return 0; sleep 2; done; }
# The resumed activity, e.g. com.bompotis.etesian.launcher/.HomeActivity
top_activity() { sh_ dumpsys activity activities | grep -m1 topResumedActivity | grep -o '[a-z][a-zA-Z0-9_.]*/[a-zA-Z0-9_.$]*'; }
# Activity type (home, standard...) of the task holding activity $1
task_type() { sh_ dumpsys activity activities | awk -v a="$1" '/\* Task\{/{t=$0} index($0,a) && /ActivityRecord/ {print t; exit}' | grep -o 'type=[a-z]*' | head -1 | cut -d= -f2; }
# Taps the on-screen element with text $1, scrolling down to find it; returns 1 if not found.
tap_text() {
    local b
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
        b=$(sh_ cat /sdcard/u.xml | grep -o "text=\"$1\"[^>]*bounds=\"[^\"]*\"" | grep -o 'bounds="[^"]*"' | head -1)
        [ -n "$b" ] && break
        sh_ input swipe 540 1700 540 900 300; sleep 0.8
    done
    [ -n "$b" ] || return 1
    set -- $(echo "$b" | grep -o '[0-9]\+')
    sh_ input tap $(( ($1+$3)/2 )) $(( ($2+$4)/2 ))
}
crashed() { sh_ logcat -d -b crash | grep -q "Process: $1"; }
lock() { sh_ input keyevent POWER; sleep 2.5; }
# Wake to the lock screen. With the standby screen on, the phone dozes and the wake key does not leave it; the
# power key does, but only when the screen is not already awake (it would turn it off).
wake() { sh_ dumpsys power | grep -q "mWakefulness=Awake" || sh_ input keyevent POWER; sleep 2.5; }
# Swipe the lock screen away across its empty middle (the cards sit lower down).
swipe_unlock() { sh_ input keyevent WAKEUP; sleep 1.5; sh_ input swipe 950 1000 100 1000 250; sleep 2.5; }
# Which home pane is showing, from the launcher's view tree ("events", "apps", "switcher"...).
home_pane() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -o 'content-desc="pane:[a-z#0-9]*"' | head -1 | cut -d: -f2 | tr -d '"'; }
# Brightness (0-255) of screen pixel x,y from a fresh screenshot.
pixel() { adb exec-out screencap -p > /tmp/hd-px.png; python3 -c "from PIL import Image; p=Image.open('/tmp/hd-px.png').convert('L').getpixel(($1,$2)); print(p)"; }
# Brightness (0-255) of pixel (x, y) in N quick raw frames taken on the device; one per line.
burst() { # x y n
  # The phone's own pixel for the frame's point (_x, _y: the mapping lib.sh puts in front of each command).
  command adb shell "$_DEV_INPUT; X=\$(_x $1); Y=\$(_y $2); for i in \$(seq $3); do screencap > /data/local/tmp/b\$i; done
       w=\$(dd if=/data/local/tmp/b1 bs=4 count=1 2>/dev/null | od -An -tu4 | tr -d ' ')
       for i in \$(seq $3); do dd if=/data/local/tmp/b\$i bs=1 skip=\$((16 + (Y * w + X) * 4)) count=3 2>/dev/null | od -An -tu1; done; rm -f /data/local/tmp/b*" |
    awk '{print int(($1+$2+$3)/3)}'
}
# Adds the launcher widget named [label] to the Widgets pane through its own picker.
widgets_pane() { home; for _ in 1 2 3 4; do [ "$(home_pane)" = widgets ] && break; sh_ input swipe 100 1700 1000 1700 300; sleep 1.5; done; }
# The Applications view, by its pane tag (not an app name: the number of widget screens between varies).
apps_pane() { home; for _ in 1 2 3 4 5 6; do [ "$(home_pane)" = apps ] && break; sh_ input swipe 100 1700 1000 1700 300; sleep 1.5; done; }
add_widget() {
  widgets_pane
  for _ in 1 2 3 4 5 6; do sh_ input swipe 540 1800 540 400 200; done; sleep 1
  # Empty page: Add widget is on the page. With widgets: it is in the edit bar, opened by a long-press.
  sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
  sh_ cat /sdcard/u.xml | grep -q 'text="Add widget"' || { sh_ input swipe 540 400 540 400 1000; sleep 1.5; }
  tap_text "Add widget"; sleep 2
  # The picker opens with every app expanded: only open Etesian if it shows ▼ (folded).
  sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
  sh_ cat /sdcard/u.xml | grep -o 'text="Etesian"\|text="[▼▲]"' | grep -A1 Etesian | grep -q '▼' && { tap_text "Etesian"; sleep 1.5; }
  for _ in $(seq 20); do
    sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1
    sh_ cat /sdcard/u.xml | grep -q "text=\"$1\"" && { tap_text "$1"; sleep 2.5
      sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -q 'text="Done"' && { tap_text "Done"; sleep 1; }  # leave edit mode
      return 0; }
    sh_ input swipe 540 1800 540 900 400; sleep 1
  done
  return 1
}
# Where tests save screenshots for review.
SHOTS=${SHOTS:-/tmp/claude-1000/-home-memphisx-android-lineage-vendor-etesian-launcher/7e690201-7d1a-48b0-948b-8e4d79eda838/scratchpad/shots}; mkdir -p "$SHOTS"
# Waits for the screen to settle (two raw captures alike, up to 5 s), never mid-animation or mid-scroll.
settle() { local a b i; a=$(command adb exec-out screencap | md5sum)
  for i in $(seq 20); do sleep 0.25; b=$(command adb exec-out screencap | md5sum); [ "$a" = "$b" ] && return; a=$b; done; }
# A shot in the tests' 1080x2160 coordinates, for pixel checks: the middle band of a taller screen is squeezed, so text
# there looks squashed. Never judge the look from these; use look.
shot() { settle; adb exec-out screencap -p > "$SHOTS/$1.png"; }
# The screen as it is, the phone's own pixels: for looking at a design against the N9 and Storybook.
look() { settle; command adb exec-out screencap -p > "$SHOTS/$1.png"; }
# Etesian settings switch: pref_switch <section> <title> [1|0]. Prints the state it had (1/0);
# with a value, sets it by tapping. Used to turn on what a test needs and restore it afterwards.
# The gesture deck (Etesian settings → Gestures, 2026-11-25): the home views and the edge swipes, one pref string
# "cards;top;left;right;bottom" (GestureDeck.kt). deck_get prints it (the N9 default when unset); deck_put <string> sets
# it with the launcher stopped; deck_view <events|widgets|glance> [1|0] prints whether that view is on the home screen
# and, with a value, adds it at the far left or takes it out.
DECK_N9='events,apps,tasks;|close;|;|;|'
DECK_PF=/data/data/$LAUNCHER/shared_prefs/${LAUNCHER}_preferences.xml
deck_get() { local v; v=$(sh_ cat $DECK_PF 2>/dev/null | grep -o 'name="gesture_deck">[^<]*' | cut -d'>' -f2); echo "${v:-$DECK_N9}"; }
deck_put() { sh_ am force-stop $LAUNCHER
  sh_ "sed -e '/name=\"gesture_deck\"/d' -e 's@</map>@    <string name=\"gesture_deck\">$1</string>\n</map>@' $DECK_PF > /data/local/tmp/deck.xml; cat /data/local/tmp/deck.xml > $DECK_PF; rm /data/local/tmp/deck.xml"; }
# After the launcher is restarted (deck_put stops it): home, and until its edge gestures are back (SystemUI binds it again;
# until then a swipe is not seen). The input monitor "etesian-edges" must belong to the launcher now running.
edges_wait() { home; local i p; for i in $(seq 30); do p=$(sh_ pidof $LAUNCHER | tr -d '\r')
  [ -n "$p" ] && sh_ dumpsys input | grep -q "name=\[Gesture Monitor\] etesian-edges.*ownerPid=$p," && { sleep 0.5; return 0; }; sleep 0.5; done; return 1; }
deck_view() { local d cards rest was=0; d=$(deck_get); cards=${d%%;*}; rest=${d#*;}
  echo ",$cards," | grep -q ",$1[,#]" && was=1; echo $was
  [ -z "$2" ] || [ "$2" = "$was" ] && return 0
  if [ "$2" = 1 ]; then cards="$1,$cards"; else cards=$(echo "$cards" | tr ',' '\n' | grep -v "^$1\(#.*\)\?$" | paste -sd,); fi
  deck_put "$cards;$rest"; }
pref_switch() {
  # The home screen's view switches became the gesture deck's cards.
  if [ "$1" = home ]; then case "$2" in Events) deck_view events $3; return;; Widgets) deck_view widgets $3; return;; News) deck_view glance $3; return;; esac; fi
  local was=""; for _ in 1 2 3; do
    sh_ am start -W --activity-clear-task -n $ES.SettingsActivity --es section "$1" >/dev/null 2>&1; sleep 1.5
    local row s; for s in 0 1 2; do  # scrolls down when the switch is below the fold
      row=$(sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | tr '>' '\n' |
        awk -v t="text=\"$2\"" 'index($0,t){f=1} f&&/switchWidget/{print; exit}')
      [ -n "$row" ] && break; sh_ input swipe 540 1700 540 600 300; sleep 0.8; done
    # Not found (the page still loading, just after a boot): try again rather than read it as off.
    [ -z "$row" ] && { sleep 2; continue; }
    local now=0; echo "$row" | grep -q 'checked="true"' && now=1; [ -z "$was" ] && was=$now
    [ -z "$3" ] || [ "$3" = "$now" ] && break
    local b; b=$(echo "$row" | grep -o '\[[0-9,]*\]\[[0-9,]*\]' | tr '[],' '   '); set -- "$1" "$2" "$3" $b
    [ -n "$7" ] && sh_ input tap $(( ($4 + $6) / 2 )) $(( ($5 + $7) / 2 )); sleep 1
  done
  echo $was; sh_ input keyevent BACK >/dev/null 2>&1; sleep 0.5
}
# Widgets pane: scroll to the top, then down until the dump matches [pattern] (widgets fill gaps anywhere).
seek_widget() { for _ in 1 2 3 4 5 6 7 8; do sh_ input swipe 540 600 540 1800 150; done; sleep 1
  for _ in 1 2 3 4 5 6 7 8 9 10; do sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -q "$1" && return 0
    sh_ input swipe 540 1500 540 900 300; sleep 0.8; done; return 1; }
# Which way the screen content moved in a recording: slide_dir <mp4> prints the summed horizontal
# shift in px of 360-wide frames (negative: content moved left, i.e. a page came in from the right).
slide_dir() { /home/memphisx/android/.venv-tools/bin/python -c "
import imageio_ffmpeg, numpy as np, sys
# The recorded frames as they are: imageio's own reader resamples to the stream's rate, and a
# recording with a 90k time base then turns into endless copies of its first frame.
def frames(f):
  g=imageio_ffmpeg.read_frames(f, output_params=['-fps_mode','passthrough']); m=next(g); w,h=m['size']
  for b in g: yield np.frombuffer(b,np.uint8).reshape(h,w,3)
prev=None; tot=0
for x in frames(sys.argv[1]):
  p=x[150:600].astype(float).mean(axis=(0,2))
  if prev is not None and np.abs(p-prev).mean()>0.05:
    best=min(range(-60,61),key=lambda k:np.abs(p[60+k:300+k]-prev[60:300]).mean())
    tot+=best
  prev=p
print(tot)" "$1"; }
# Records while [command] runs: record_slide <name> <command...>; prints slide_dir of the recording.
# The animations run 5x slower meanwhile (scales restored after), so the recording has enough frames.
record_slide() { local n=$1; shift
  local ts as; ts=$(sh_ settings get global transition_animation_scale); as=$(sh_ settings get global animator_duration_scale)
  sh_ settings put global transition_animation_scale 5; sh_ settings put global animator_duration_scale 5
  sh_ "screenrecord --size 360x720 --time-limit 6 /sdcard/$n.mp4" & sleep 0.6; "$@"; wait
  sh_ settings put global transition_animation_scale "${ts/null/1}"; sh_ settings put global animator_duration_scale "${as/null/1}"
  adb pull /sdcard/$n.mp4 /tmp/claude-1000/$n.mp4 >/dev/null 2>&1; slide_dir /tmp/claude-1000/$n.mp4; }
# Etesian settings list: pref_list <section> <title> [option label]. Prints the label it showed;
# with an option, picks it. Used to set what a test needs and restore it afterwards.
pref_list() {
  sh_ am start -W --activity-clear-task -n $ES.SettingsActivity --es section "$1" >/dev/null 2>&1; sleep 1.5
  tap_text "$2" >/dev/null; sleep 1
  local was; was=$(sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | tr '>' '\n' |
    grep 'checked="true"' | grep -o 'text="[^"]*"' | head -1 | cut -d'"' -f2)
  if [ -n "$3" ]; then tap_text "$3" >/dev/null; else sh_ input keyevent BACK; fi; sleep 1
  echo "$was"; sh_ input keyevent BACK >/dev/null 2>&1; sleep 0.5
}
# Replaces the launcher's widget list with the file [path] on the phone (launcher stopped first).
widgets_put() { local P=/data/data/$LAUNCHER/shared_prefs/widgets.xml; sh_ am force-stop $LAUNCHER; sh_ cp $1 $P
  local u; u=$(sh_ stat -c %u /data/data/$LAUNCHER); sh_ chown $u:$u $P; sh_ chmod 660 $P; sh_ restorecon $P >/dev/null 2>&1; }
# Which way the page title moved in a recording (for pages with little else on them): prints the
# change in px of the bright pixels' mean x in the title band after the pages swap (negative: moved left).
title_dir() { /home/memphisx/android/.venv-tools/bin/python -c "
import imageio_ffmpeg, numpy as np, sys
# The recorded frames as they are: imageio's own reader resamples to the stream's rate, and a
# recording with a 90k time base then turns into endless copies of its first frame.
def frames(f):
  g=imageio_ffmpeg.read_frames(f, output_params=['-fps_mode','passthrough']); m=next(g); w,h=m['size']
  for b in g: yield np.frombuffer(b,np.uint8).reshape(h,w,3)
xs=[]
for x in frames(sys.argv[1]):
  # The page title's band, under the status bar (rows 25..65 of 720; the Pro1-X's title sat at 15..40, a taller
  # phone's lower down): the status bar's own icons never move and would hide the slide.
  h=x.shape[0]; m=x[int(h*0.035):int(h*0.09)].mean(axis=2)>150; c=np.flatnonzero(m.any(axis=0))
  if len(c): xs.append(float(c.mean()))
d=[b-a for a,b in zip(xs,xs[1:])]
# From the swap of pages (the largest jump) on, only the new page's title moves.
k=max(range(len(d)),key=lambda i:abs(d[i])) if d else 0
print(int(sum(d[k+1:])))" "$1"; }
# The user's Widgets view may be full: widgets_only <Class> keeps their widgets aside and shows just that widget (placed by
# TestNotifyReceiver); widgets_restore puts theirs back. Call widgets_restore before the test ends.
widgets_prefs() { sh_ am force-stop $LAUNCHER; sh_ cp $1 /data/data/$LAUNCHER/shared_prefs/widgets.xml
  local u; u=$(sh_ stat -c %u /data/data/$LAUNCHER); sh_ chown $u:$u /data/data/$LAUNCHER/shared_prefs/widgets.xml
  sh_ chmod 660 /data/data/$LAUNCHER/shared_prefs/widgets.xml; sh_ restorecon /data/data/$LAUNCHER/shared_prefs/widgets.xml >/dev/null 2>&1; }
widgets_only() {
  sh_ "[ -f /data/local/tmp/wbak.xml ] || cp /data/data/$LAUNCHER/shared_prefs/widgets.xml /data/local/tmp/wbak.xml"
  sh_ "echo \"<?xml version='1.0' encoding='utf-8' standalone='yes' ?><map><string name=\\\"widget_items\\\"></string></map>\" > /data/local/tmp/wempty.xml"
  widgets_prefs /data/local/tmp/wempty.xml; widgets_pane
  sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind widget --es cls "$1" >/dev/null; sleep 3; }
widgets_restore() { widgets_prefs /data/local/tmp/wbak.xml; sh_ rm -f /data/local/tmp/wbak.xml; }
set_zen() { adb shell cmd notification set_dnd $(echo "$1" | sed 's/^1$/priority/;s/^2$/on/;s/^3$/alarms/;s/^0$/off/') >/dev/null; }
# Bubbles and heads-ups are pop-ups, which Do Not Disturb hides: tests of them let pop-ups through
# for their duration. The runner's silent ringer and the test channel's lack of sound keep it quiet.
peeks_on() { _zen_peek=$(sh_ settings get global zen_mode); set_zen 0; }
peeks_off() { set_zen "${_zen_peek:-2}"; }
# Puts a secure setting back as a test found it: deleted again when it was not there (a new extra's key).
put_back() { if [ "$2" = null ] || [ -z "$2" ]; then sh_ settings delete secure "$1" >/dev/null; else sh_ settings put secure "$1" "$2"; fi; }

# Taps the view whose content-desc is [1] (first match); fails when it is not on screen.
tap_desc() { local b; b=$(sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | tr '>' '\n' | grep "content-desc=\"$1\"" | head -1 |
  grep -o 'bounds="\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]"' | grep -o '[0-9]*' | tr '\n' ' '); set -- $b
  # A 110 ms press, not an instant tap: an instant tap over Breeze's handle on the right edge opens Breeze instead.
  [ -n "$4" ] && sh_ input swipe $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )) $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )) 110; }
screen_has() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml | grep -q "$1"; }

# Cloud Companion end to end (2026-11-25): a fresh server of this build on this machine, listening on localhost only and
# reached from the phone through adb reverse (nothing is opened on the network), with its own empty database; a scripted admin device (phecloud-node) drives it. CC_BIN holds the binaries,
# built from ~/Git/cloud-companion.
CC_BIN=${CC_BIN:-$HOME/.cache/etesian-cc-test}
# Built again when Cloud Companion has changed since (in its golang image: no Go is needed on this machine).
cc_build() { local src=$HOME/Git/cloud-companion rev; rev=$(git -C "$src" rev-parse HEAD) || return 1
  [ -x "$CC_BIN/phecloud" ] && [ "$(cat "$CC_BIN/rev" 2>/dev/null)" = "$rev" ] && return 0
  mkdir -p "$CC_BIN"; git -C "$src" archive HEAD | docker run --rm -i -v "$CC_BIN:/out" -v etesian-cc-test-go:/go golang:1.26-bookworm bash -ec "
    mkdir /src; cd /src; tar x; CGO_ENABLED=0 GOCACHE=/go/cache go build -tags=goolm  -buildvcs=false -o /out/ ./cmd/phecloud ./cmd/phecloud-node ./cmd/fakesvc; chown $(id -u):$(id -g) /out/*" \
    && echo "$rev" > "$CC_BIN/rev"; }
CC_HOST=127.0.0.1
CC_PORT=${CC_PORT:-18080}
CC_DIR=
cc_start() { cc_build; local hub=$PHECLOUD_HUB_URL; cc_stop; [ -n "$hub" ] && cc_hub_env; CC_DIR=$(mktemp -d /tmp/claude-1000/cc-e2e.XXXX)
  cc_serve; adb reverse tcp:$CC_PORT tcp:$CC_PORT >/dev/null
  for _ in $(seq 30); do curl -s -o /dev/null http://127.0.0.1:$CC_PORT/ && break; sleep 0.3; done
  cc_node -code "$(cc_paircode --admin)" -name "Test desktop" nodes >/dev/null; }
# Started without the test's open files (the phone lock among them), or a server left running would hold the phone.
cc_serve() { python3 -c "
import os, subprocess, sys
d = sys.argv[1]
env = dict(os.environ, PHECLOUD_FEEDS_ALLOW_PRIVATE='1', PHECLOUD_DB=d + '/db', PHECLOUD_TLSDIR=d, PHECLOUD_LISTEN='127.0.0.1:17401', PHECLOUD_HTTP_LISTEN='127.0.0.1:' + sys.argv[3],
           PHECLOUD_PUBLIC_URL='http://' + sys.argv[4] + ':' + sys.argv[3])
p = subprocess.Popen([sys.argv[2] + '/phecloud', 'serve'], cwd=d, env=env, stdin=subprocess.DEVNULL,
                     stdout=open(d + '/server.log', 'a'), stderr=subprocess.STDOUT, close_fds=True, start_new_session=True)
open(d + '/pid', 'w').write(str(p.pid))" "$CC_DIR" "$CC_BIN" "$CC_PORT" "$CC_HOST"; }
cc_stop() { adb reverse --remove tcp:$CC_PORT >/dev/null 2>&1; [ -n "$CC_DIR" ] && [ -f $CC_DIR/pid ] && kill "$(cat $CC_DIR/pid)" 2>/dev/null
  unset PHECLOUD_HUB_URL PHECLOUD_HUB_OWNER PHECLOUD_HUB_TOKEN
  [ -n "$CC_DIR" ] && for f in $CC_DIR/fake.pid $CC_DIR/alice.pid $CC_DIR/hub.pid $CC_DIR/nc.pid $CC_DIR/www.pid; do [ -f $f ] && kill "$(cat $f)" 2>/dev/null; done; sleep 0.5; [ -n "$CC_DIR" ] && rm -rf "$CC_DIR"; CC_DIR=; }
cc_paircode() { ( cd $CC_DIR && PHECLOUD_DB=$CC_DIR/db PHECLOUD_TLSDIR=$CC_DIR $CC_BIN/phecloud paircode "$@" 2>/dev/null ); }
cc_node() { $CC_BIN/phecloud-node -url ws://127.0.0.1:$CC_PORT/ws -state $CC_DIR/admin.json "$@"; }
# The phone's device id, by its name in the admin's node list.
cc_phone() { cc_node nodes | python3 -c "import json,sys; print(next((n['dev'] for n in json.load(sys.stdin)['list'] if not n.get('self')), ''))"; }
cc_field() { python3 -c "import json,sys; d=json.load(sys.stdin); print(eval('d'+sys.argv[1]))" "$1"; }
# Pairs the phone with the test server through its account page (signing out first if it is still paired); leaves the
# account page open. Returns 1 when it does not show Connected.
cc_pair() { local C=com.bompotis.etesian.companion
  sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 2
  cc_unpair || return 1
  # the pairing form is back (signing out rebuilds the page), and the address really went into its field
  until_ok "screen_has 'content-desc=\"Server\"'" 10 || return 1
  tap_desc Server; sh_ input text "$CC_HOST:$CC_PORT"
  until_ok "screen_has 'text=\"$CC_HOST:$CC_PORT\"'" 5 || { tap_desc Server; sh_ input text "$CC_HOST:$CC_PORT"; }
  tap_desc "Pairing code"; sh_ input text "$(cc_paircode)"
  sh_ input keyevent BACK; sleep 0.5; tap_text Pair
  for _ in $(seq 30); do screen_has 'text="Connected"' && return 0; sleep 1; done; return 1; }
# Signs out if paired: "Sign out" is at the foot of the account page, below the switches, so scroll down to it first.
# Leaves the account page open (the pairing form). Returns 1 when the page still shows a pairing after.
cc_unpair() { sh_ am start -W -n com.bompotis.etesian.companion/.AccountActivity >/dev/null; sleep 1.5
  screen_has 'text="Pair"' && return 0
  local i; for i in 1 2 3; do sh_ input swipe 540 1700 540 800 500; sleep 0.8; done
  screen_has 'text="Sign out"' && { tap_text "Sign out"; sleep 1.5; }
  until_ok "screen_has 'text=\"Pair\"'" 10; }
cc_signout() { cc_unpair; sh_ input keyevent HOME; }
# Another network for chat tests: Cloud Companion's fake IRC server (fakesvc, on localhost only) with an IRC account for it
# on the test server, and "alice", a person on that network: irc_say TEXT has her write to the server's nick (cc); what
# reaches her is in irc_heard. Both are stopped by cc_stop.
cc_irc() { python3 -c "
import os, subprocess, sys
d, b = sys.argv[1], sys.argv[2]
p = subprocess.Popen([b + '/fakesvc', 'irc'], cwd=d, env=dict(os.environ, FAKES_HOST='127.0.0.1'), stdin=subprocess.DEVNULL,
                     stdout=open(d + '/fake.log', 'a'), stderr=subprocess.STDOUT, close_fds=True, start_new_session=True)
open(d + '/fake.pid', 'w').write(str(p.pid))" "$CC_DIR" "$CC_BIN"
  for _ in $(seq 30); do (exec 3<>/dev/tcp/127.0.0.1/6667) 2>/dev/null && break; sleep 0.2; done
  cc_node rest POST /phe/connections '{"kind":"irc","provider":"generic","name":"Test IRC","config":"{\"server\":\"127.0.0.1:6667\",\"plain\":true,\"nick\":\"cc\"}","secret":""}' >/dev/null
  : > $CC_DIR/alice.say; : > $CC_DIR/alice.heard
  python3 -c "
import subprocess, sys
d = sys.argv[1]
p = subprocess.Popen([sys.executable, '-I', '-c', sys.argv[2], d], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=open(d + '/alice.log', 'a'), close_fds=True, start_new_session=True)
open(d + '/alice.pid', 'w').write(str(p.pid))" "$CC_DIR" "
import socket, sys, time
d = sys.argv[1]
s = socket.create_connection(('127.0.0.1', 6667)); s.settimeout(0.3)
s.sendall(b'NICK alice\\r\\nUSER alice s e :Alice\\r\\n')
done, buf = 0, b''
while True:
    lines = open(d + '/alice.say', 'rb').read().splitlines()
    for l in lines[done:]:
        s.sendall(b'PRIVMSG cc :' + l + b'\\r\\n')
    done = len(lines)
    try:
        got = s.recv(4096)
        if not got: break
        buf += got
    except socket.timeout:
        continue
    *full, buf = buf.split(b'\\r\\n')
    for l in full:
        if l.startswith(b'PING'): s.sendall(b'PONG' + l[4:] + b'\\r\\n')
        elif b' PRIVMSG alice :' in l:
            open(d + '/alice.heard', 'ab').write(l.split(b' PRIVMSG alice :', 1)[1] + b'\\n')
"
  # the account signs in on the server's next round of connections (every 10 s): until then alice's words would be lost
  until_ok "cc_node send '{\"t\":\"chat\",\"op\":\"list\"}' -reply chatres -sync chat >/dev/null && grep -q 'chat: connected account=\"Test IRC\"' $CC_DIR/server.log" 30; }
# Presses Send as a person would: the Etesian keyboard's Send in its strip while it hosts the N9 strip (it sends the
# editor's Send action), else the app's own Send button. The keyboard is only in the all-windows dump, whose bounds can be in
# another scale than taps (a lower screen resolution setting): the compose field, in both dumps, gives the mapping.
# Returns 1 when no Send is on screen.
ime_send() { local xy
  sh_ "uiautomator dump /sdcard/a.xml >/dev/null 2>&1; uiautomator dump --windows /sdcard/w.xml >/dev/null 2>&1"
  xy=$( { sh_ cat /sdcard/a.xml; echo; echo '<<<WINDOWS>>>'; sh_ cat /sdcard/w.xml; } | python3 -c "
import re, sys
app, wins = sys.stdin.read().split('<<<WINDOWS>>>')
box = lambda t: tuple(map(int, re.findall(r'\\d+', re.search(r'bounds=\"([^\"]*)\"', t).group(1))))
def field(x):
    m = re.search(r'<node[^>]*compose_message_text\"[^>]*>', x)
    return box(m.group(0)) if m else None
for t in re.findall(r'<node[^>]*content-desc=\"Send Message\"[^>]*>', app):   # the app's own button: already in tap units
    b = box(t); print((b[0] + b[2]) // 2, (b[1] + b[3]) // 2); sys.exit()
a, w = field(app), field(wins)
m = re.search(r'<node[^>]*etesian_strip_send\"[^>]*>', wins)
if not (a and w and m): sys.exit()
sx = (a[2] - a[0]) / (w[2] - w[0]); sy = (a[3] - a[1]) / (w[3] - w[1])
b = box(m.group(0)); cx, cy = (b[0] + b[2]) / 2, (b[1] + b[3]) / 2
print(round(a[0] + (cx - w[0]) * sx), round(a[1] + (cy - w[1]) * sy))")
  [ -n "$xy" ] && sh_ input tap $xy; }
# The personal hub for contacts and calendar tests: Cloud Companion's fake hub (fakesvc, on localhost only), which the
# test server uses when cc_hub_env ran before cc_start. cc_hub starts it after cc_start; cc_stop stops it.
cc_hub_env() { export PHECLOUD_HUB_URL=http://127.0.0.1:8095 PHECLOUD_HUB_OWNER=owner@hub.lan PHECLOUD_HUB_TOKEN=fake-hub-token; }
cc_hub() { python3 -c "
import os, subprocess, sys
d, b = sys.argv[1], sys.argv[2]
p = subprocess.Popen([b + '/fakesvc', 'hub'], cwd=d, env=dict(os.environ, FAKES_HOST='127.0.0.1'), stdin=subprocess.DEVNULL,
                     stdout=open(d + '/hub.log', 'a'), stderr=subprocess.STDOUT, close_fds=True, start_new_session=True)
open(d + '/hub.pid', 'w').write(str(p.pid))" "$CC_DIR" "$CC_BIN"
  for _ in $(seq 30); do (exec 3<>/dev/tcp/127.0.0.1/8095) 2>/dev/null && return 0; sleep 0.2; done; return 1; }
# Another cloud's files: Cloud Companion's fake Nextcloud (fakesvc, on localhost only) with ann's files ("CC Photos/sea.png"),
# connected on the test server as "Test Nextcloud". Stopped by cc_stop.
cc_nextcloud() { python3 -c "
import os, subprocess, sys
d, b = sys.argv[1], sys.argv[2]
p = subprocess.Popen([b + '/fakesvc', 'nextcloud'], cwd=d, env=dict(os.environ, FAKES_HOST='127.0.0.1', FAKES_NEXTCLOUD_PORT='8096'),
                     stdin=subprocess.DEVNULL, stdout=open(d + '/nc.log', 'a'), stderr=subprocess.STDOUT, close_fds=True, start_new_session=True)
open(d + '/nc.pid', 'w').write(str(p.pid))" "$CC_DIR" "$CC_BIN"
  for _ in $(seq 30); do (exec 3<>/dev/tcp/127.0.0.1/8096) 2>/dev/null && break; sleep 0.2; done
  cc_node rest POST /phe/connections '{"kind":"webdav","provider":"nextcloud","name":"Test Nextcloud","config":"{\"url\":\"http://127.0.0.1:8096\",\"user\":\"ann\",\"nextcloud\":true}","secret":"pw-ann-12345"}' >/dev/null; }
# Feeds for the server to read: files in $CC_DIR/www served on localhost:8097 (the test server may read local feeds).
# cc_feed NAME TITLE ITEM... writes www/NAME.xml, an RSS feed whose items are ITEMs (title; link https://example.org/<title>).
cc_www() { mkdir -p $CC_DIR/www; python3 -c "
import subprocess, sys
d = sys.argv[1]
p = subprocess.Popen(['python3', '-m', 'http.server', '--bind', '127.0.0.1', '8097'], cwd=d + '/www', stdin=subprocess.DEVNULL,
                     stdout=open(d + '/www.log', 'a'), stderr=subprocess.STDOUT, close_fds=True, start_new_session=True)
open(d + '/www.pid', 'w').write(str(p.pid))" "$CC_DIR"
  for _ in $(seq 30); do (exec 3<>/dev/tcp/127.0.0.1/8097) 2>/dev/null && return 0; sleep 0.2; done; return 1; }
cc_feed() { local name=$1 title=$2; shift 2; python3 -c "
import sys, html
from email.utils import formatdate
items = ''.join('<item><title>%s</title><link>https://example.org/%s</link><guid>https://example.org/%s</guid><pubDate>%s</pubDate><description>%s</description></item>'
                % (html.escape(t), t.replace(' ', '-'), t.replace(' ', '-'), formatdate(1795000000 + i * 60, usegmt=True), html.escape(t)) for i, t in enumerate(sys.argv[3:]))
open(sys.argv[1], 'w').write('<?xml version=\"1.0\"?><rss version=\"2.0\"><channel><title>%s</title><link>https://example.org/</link>%s</channel></rss>' % (html.escape(sys.argv[2]), items))
" "$CC_DIR/www/$name.xml" "$title" "$@"; }
# A hub request from the admin device (another device editing the address book or calendar): cc_hubreq JSON-fields.
cc_hubreq() { cc_node send "{\"t\":\"hub\",$1}" -reply hubres; }
# The phone's Cloud Companion contacts and events (never the owner's others), as "content query" rows.
CC_ACC="account_type='com.bompotis.etesian.companion'"
cc_phone_contacts() { sh_ "content query --uri content://com.android.contacts/raw_contacts --projection _id:display_name:sourceid:account_name --where \"$CC_ACC AND deleted=0\""; }
cc_phone_data() { sh_ "content query --uri content://com.android.contacts/data --projection display_name:data1 --where \"$CC_ACC\""; }
cc_phone_events() { sh_ "content query --uri content://com.android.calendar/events --projection _id:title:_sync_id:calendar_id --where \"$CC_ACC AND deleted=0\""; }
cc_phone_calendars() { sh_ "content query --uri content://com.android.calendar/calendars --projection _id:calendar_displayName --where \"$CC_ACC\""; }
irc_say() { echo "$1" >> $CC_DIR/alice.say; }
irc_heard() { grep -qxF "$1" $CC_DIR/alice.heard; }
# The server's chat list (as a node that syncs chat sees it): "unread" of alice's conversation, or none.
cc_chat_unread() { cc_node send '{"t":"chat","op":"list"}' -reply chatres -sync chat | python3 -c "import json,sys; c=[x for x in json.load(sys.stdin).get('convs',[]) if x['peer']=='alice']; print(c[0]['unread'] if c else 'none')"; }
# Waits up to [2] seconds for the shell condition [1].
until_ok() { local i; for i in $(seq ${2:-20}); do eval "$1" && return 0; sleep 1; done; return 1; }
# The ringer as apps set it (the launcher's test receiver: AudioManager.setRingerMode). `cmd audio set-ringer-mode` sets
# only the internal mode, and Etesian's Silent toggles the one apps see, so the two could disagree (2026-11-27).
# set_ringer NORMAL|SILENT|VIBRATE; waits until the system has it.
set_ringer() { sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind ringer --es mode $1 >/dev/null
  local v; case $1 in SILENT) v=0;; VIBRATE) v=1;; *) v=2;; esac
  until_ok "[ \"\$(sh_ settings get global mode_ringer)\" = $v ]" 5; }

# The task list's remembered view (the launcher's switcher.xml): sw_get prints "<columns> <carousel>", sw_put sets them
# (the launcher stopped first). The view is the one last pinched to; there is no setting for it.
SW_PF=/data/data/$LAUNCHER/shared_prefs/switcher.xml
sw_get() { local x; x=$(sh_ cat $SW_PF 2>/dev/null)
  echo "$(echo "$x" | grep -o 'name="span" value="[0-9]*"' | tr -dc '0-9') $(echo "$x" | grep -o 'name="carousel" value="[a-z]*"' | cut -d'"' -f4)"; }
sw_put() { sh_ am force-stop $LAUNCHER
  sh_ "printf '%s' \"<?xml version='1.0' encoding='utf-8' standalone='yes' ?><map><int name=\\\"span\\\" value=\\\"$1\\\" /><boolean name=\\\"carousel\\\" value=\\\"$2\\\" /></map>\" > $SW_PF"; }
# Glance's settings aside for a test: the user's cards and choices are kept, the test starts with no cards; glance_back
# puts them back exactly (2026-12-03: a test that missed its own cleanup left two cards and a switch on).
GLANCE_PF=/data/data/com.bompotis.etesian.glance/shared_prefs/glance.xml
glance_aside() { sh_ am force-stop com.bompotis.etesian.glance; sh_ "cp -p $GLANCE_PF /data/local/tmp/glance_aside.xml"
  GLANCE_SUM=$(sh_ "md5sum < $GLANCE_PF"); sh_ "sed -i -e '/name=\"cards\"/d' -e '/name=\"cards_carousel\"/d' $GLANCE_PF"; }
glance_back() { sh_ am force-stop com.bompotis.etesian.glance; sh_ "cat /data/local/tmp/glance_aside.xml > $GLANCE_PF && rm /data/local/tmp/glance_aside.xml"
  check "Glance's settings are the user's again" '[ "$(sh_ "md5sum < $GLANCE_PF")" = "$GLANCE_SUM" ]'; }
