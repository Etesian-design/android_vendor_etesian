# Owner 2026-11-27: a shortcut (Back, Lock screen, Torch, Silent, Screenshot, Previous app, Status menu) replaces the
# swipe: it answers the finger at once (its squircle comes in with it; Lock screen's dark follows it in), and backing
# out before letting go cancels it. Two and three finger edge swipes have their own hooks, one finger's until changed.
# The user's deck, two/three finger hooks and ringer are put back at the end.
unlock
was=$(deck_get)
d2=$(sh_ cat $DECK_PF | grep -o 'name="gesture_deck_2">[^<]*' | cut -d'>' -f2)
d3=$(sh_ cat $DECK_PF | grep -o 'name="gesture_deck_3">[^<]*' | cut -d'>' -f2)
ring=$(case "$(sh_ settings get global mode_ringer)" in 0) echo SILENT;; 1) echo VIBRATE;; *) echo NORMAL;; esac)
pref_put() { sh_ am force-stop $LAUNCHER
  sh_ "sed -e '/name=\"$1\"/d' -e 's@</map>@    <string name=\"$1\">$2</string>\n</map>@' $DECK_PF > /data/local/tmp/p.xml; cat /data/local/tmp/p.xml > $DECK_PF"; }
pref_del() { sh_ am force-stop $LAUNCHER; sh_ "sed -i '/name=\"$1\"/d' $DECK_PF"; }
ringer() { case "$(sh_ settings get global mode_ringer)" in 0) echo SILENT;; 1) echo VIBRATE;; 2) echo NORMAL;; esac; }   # cmd audio has no get-ringer-mode
# a system overlay window of ours is on screen (EtesianShortcut: a squircle; EtesianLockCurtain: the lock's dark)
overlay() { sh_ dumpsys window windows | awk -v t="$1" '/^  Window #/{f=index($0,t)>0} f && /mViewVisibility=0x0/{v=1} END{exit !v}'; }
asleep() { sh_ dumpsys power | grep -q 'mWakefulness=Asleep\|mWakefulness=Dozing'; }
page_open() { sh_ dumpsys activity activities | grep -q "$LAUNCHER/.SettingsActivity"; }
settings_page() { sh_ am start -W -n $LAUNCHER/.SettingsActivity --es section gestures >/dev/null; until_ok page_open 10; sleep 2; }

# Several fingers at once: the shell's `input` has one pointer only, so a virtual touchscreen (Android's own uinput
# command, as CTS uses) plays them. Its axes are the phone's pixels, so the tests' 1080x2160 points are mapped here as
# lib.sh maps taps. mt_swipe <fingers> x0 y0 x1 y1: the first finger from (x0,y0) to (x1,y1), the others beside it
# along the edge, landing one frame after another.
rx() { echo $(( $1 * _W / 1080 )); }
ry() { if [ $1 -le 900 ]; then echo $(( $1 * _W / 1080 )); elif [ $1 -ge 1260 ]; then echo $(( _H - (2160 - $1) * _W / 1080 ));
  else echo $(( _PT + ($1 - 900) * (_PB - _PT) / 360 )); fi; }
mt_swipe() { local n=$1 x0=$2 y0=$3 x1=$4 y1=$5 f=/tmp/etesian-mt.json i k s steps=14
  local dx=0 dy=0; if [ $x0 -le 20 ] || [ $x0 -ge 1060 ]; then dy=140; else dx=140; fi
  { echo '{"id":1,"command":"register","name":"Etesian test touch","vid":0x18d1,"pid":0x4e11,"bus":"virtual",'
    echo ' "configuration":[{"type":"UI_SET_EVBIT","data":["EV_KEY","EV_ABS"]},{"type":"UI_SET_KEYBIT","data":["BTN_TOUCH"]},'
    echo '  {"type":"UI_SET_ABSBIT","data":["ABS_MT_SLOT","ABS_MT_TRACKING_ID","ABS_MT_POSITION_X","ABS_MT_POSITION_Y"]},'
    echo '  {"type":"UI_SET_PROPBIT","data":["INPUT_PROP_DIRECT"]}],'
    echo " \"abs_info\":[{\"code\":\"ABS_MT_SLOT\",\"info\":{\"value\":0,\"minimum\":0,\"maximum\":9,\"fuzz\":0,\"flat\":0,\"resolution\":0}},"
    echo "  {\"code\":\"ABS_MT_TRACKING_ID\",\"info\":{\"value\":0,\"minimum\":0,\"maximum\":65535,\"fuzz\":0,\"flat\":0,\"resolution\":0}},"
    echo "  {\"code\":\"ABS_MT_POSITION_X\",\"info\":{\"value\":0,\"minimum\":0,\"maximum\":$((_W-1)),\"fuzz\":0,\"flat\":0,\"resolution\":0}},"
    echo "  {\"code\":\"ABS_MT_POSITION_Y\",\"info\":{\"value\":0,\"minimum\":0,\"maximum\":$((_H-1)),\"fuzz\":0,\"flat\":0,\"resolution\":0}}]}"
    echo '{"id":1,"command":"delay","duration":1500}'
    # EV_ABS 3: SLOT 47, TRACKING_ID 57, X 53, Y 54; EV_KEY 1 BTN_TOUCH 330; EV_SYN 0
    for k in $(seq 0 $((n-1))); do
      s="3,47,$k,3,57,$((k+1)),3,53,$(rx $((x0 + k*dx))),3,54,$(ry $((y0 + k*dy)))"; [ $k = 0 ] && s="$s,1,330,1"
      echo "{\"id\":1,\"command\":\"inject\",\"events\":[$s,0,0,0]}"; echo '{"id":1,"command":"delay","duration":16}'
    done
    for i in $(seq 1 $steps); do s=""
      for k in $(seq 0 $((n-1))); do
        s="$s${s:+,}3,47,$k,3,53,$(rx $((x0 + k*dx + (x1-x0)*i/steps))),3,54,$(ry $((y0 + k*dy + (y1-y0)*i/steps)))"; done
      echo "{\"id\":1,\"command\":\"inject\",\"events\":[$s,0,0,0]}"; echo '{"id":1,"command":"delay","duration":20}'
    done
    s=""; for k in $(seq 0 $((n-1))); do s="$s${s:+,}3,47,$k,3,57,-1"; done
    echo "{\"id\":1,\"command\":\"inject\",\"events\":[$s,1,330,0,0,0,0]}"; echo '{"id":1,"command":"delay","duration":300}'
  } > $f
  A push $f /data/local/tmp/mt.json >/dev/null; raw_sh uinput /data/local/tmp/mt.json >/dev/null 2>&1; }

# Back on the right: its squircle comes in with the finger; let go past it and the page goes back
deck_put "events,apps,tasks;|close;|;|back;|"; edges_wait; settings_page
sh_ input motionevent DOWN 1077 1100; for x in 1060 1020 960 900 840; do sh_ input motionevent MOVE $x 1100; sleep 0.05; done; sleep 0.6
check "Back: its squircle comes in with the finger" 'overlay EtesianShortcut'
look gestures_shortcut_back
sh_ input motionevent UP 840 1100; sleep 2
check "let go: the page goes back" '! page_open'
check "and the squircle is gone" '! overlay EtesianShortcut'
# backed out before letting go: nothing
settings_page
sh_ input motionevent DOWN 1077 1100; for x in 1060 1000 900 840 900 1000 1060 1075; do sh_ input motionevent MOVE $x 1100; sleep 0.05; done
sh_ input motionevent UP 1075 1100; sleep 2
check "backed out to the edge first: nothing (the page stays)" 'page_open'

# Silent on the left, on the home screen too: let go past the line and the ringer switches; backed out it does not
set_ringer NORMAL
deck_put "events,apps,tasks;|close;|silent;|;|"; edges_wait
sh_ input swipe 2 1100 500 1100 300; sleep 1.5
check "Silent from the left on home: the phone is silent ($(ringer))" 'until_ok "[ \"\$(ringer)\" = SILENT ]" 5'
sh_ input motionevent DOWN 2 1100; for x in 20 200 400 200 20 4; do sh_ input motionevent MOVE $x 1100; sleep 0.05; done
sh_ input motionevent UP 4 1100; sleep 1.5
check "backed out: it stays silent" '[ "$(ringer)" = SILENT ]'

# Lock screen on the bottom: the lock's dark comes up with the finger; backed out the phone stays on, let go it locks
deck_put "events,apps,tasks;|close;|;|;|lock"; edges_wait
sh_ input motionevent DOWN 540 2158; for y in 2140 1900 1600 1300; do sh_ input motionevent MOVE 540 $y; sleep 0.05; done; sleep 0.5
check "Lock screen: its dark follows the finger in" 'overlay EtesianLockCurtain'
look gestures_shortcut_lock
for y in 1600 1900 2150; do sh_ input motionevent MOVE 540 $y; sleep 0.05; done; sh_ input motionevent UP 540 2155; sleep 1.5
check "backed out: the phone stays on, the dark gone" '! asleep && ! overlay EtesianLockCurtain'
sh_ input swipe 540 2158 540 900 300; sleep 2
check "let go far in: the phone locks" 'until_ok asleep 5'
unlock; home

# Two fingers have their own hooks: Silent from the left with two, nothing with one
set_ringer NORMAL
deck_put "events,apps,tasks;|close;|;|back;|"; pref_put gesture_deck_2 "|close;|silent;|back;|"; edges_wait
sh_ input swipe 2 1100 500 1100 300; sleep 1.5
check "one finger from the left on home: nothing ($(ringer))" '[ "$(ringer)" = NORMAL ]'
mt_swipe 2 2 900 520 900; sleep 1.5
check "two fingers from the left: their Silent ($(ringer))" 'until_ok "[ \"\$(ringer)\" = SILENT ]" 5'
# three fingers, nothing of their own: one finger's (Back on the right)
settings_page
mt_swipe 3 1077 700 600 700; sleep 2
check "three fingers on the right, none of their own: one finger's Back" '! page_open'

# put back the user's own
deck_put "$was"
if [ -n "$d2" ]; then pref_put gesture_deck_2 "$d2"; else pref_del gesture_deck_2; fi
if [ -n "$d3" ]; then pref_put gesture_deck_3 "$d3"; else pref_del gesture_deck_3; fi
[ -n "$ring" ] && set_ringer $ring
home
check "the user's deck is back" '[ "$(deck_get)" = "$was" ]'
check "the launcher did not crash" '! crashed $LAUNCHER'
