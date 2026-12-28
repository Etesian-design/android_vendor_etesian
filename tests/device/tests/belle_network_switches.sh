# Owner 2026-12-01: the Belle 1x1 switch still offered 3G, which most countries have switched off. The switch now offers what
# the phone and its carrier support (5G only with a 5G modem, 4G, VoLTE and Wi-Fi calling when the carrier has them); a switch
# that was set to 3G becomes the 4G one. Checks the picker, the 3G-to-4G change and that the 4G switch takes LTE (and 5G) away
# and gives them back. Puts the widgets, the switch prefs and the allowed network types back as it found them.
SRC=~/android/lineage/packages/apps/EtesianLauncher/app/src/main/java/com/bompotis/etesian/launcher/BelleClassic2.kt
check "no 3G switch kind in the source" '! grep -q "Kind(\"3g\"" $SRC'
unlock
PF=/data/data/$LAUNCHER/shared_prefs/belle_classic.xml
sh_ cp $PF /data/local/tmp/bc_net_bak.xml
types0=$(sh_ cmd phone get-allowed-network-types-for-users -s 0)
dump() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
# names (as cmd phone prints them) to TelephonyManager's bitmask: bit = network type - 1
mask_of() { echo "$1" | tr '|' '\n' | awk '
  BEGIN { split("GPRS,EDGE,UMTS,CDMA,CDMA - EvDo rev. 0,CDMA - EvDo rev. A,CDMA - 1xRTT,HSDPA,HSUPA,HSPA,iDEN,CDMA - EvDo rev. B,LTE,CDMA - eHRPD,HSPA+,GSM,TD_SCDMA,IWLAN,LTE_CA,NR", n, ","); for (i in n) b[n[i]] = i - 1 }
  ($0 in b) { m += 2 ^ b[$0] } END { printf "%d\n", m }'; }

# the picker: no 3G; 4G with a SIM in (every modem the ROM runs on has LTE). Without a SIM the phone has no subscription to set
# network types on, so no network switch is offered at all.
sim=$(sh_ getprop gsm.sim.state | grep -q READY && echo 1)
sh_ am start -W -n $LAUNCHER/.BelleSwitchConfigActivity --ei appWidgetId 987654 >/dev/null; sleep 2
picker=$(dump)
if [ -n "$sim" ]; then check "picker offers 4G" 'echo "$picker" | grep -q "text=\"4G\""'
else check "no SIM: picker offers no network switch" '! echo "$picker" | grep -qE "text=\"(4G|5G|VoLTE|Wi-Fi calling)\""'; fi
check "picker has no 3G" '! echo "$picker" | grep -q "text=\"3G\""'
check "picker offers Wi-Fi and VPN as before" 'echo "$picker" | grep -q "text=\"Wi-Fi\"" && echo "$picker" | grep -q "text=\"VPN\""'
sh_ input keyevent BACK; sleep 1
check "backing out of the picker stores nothing" '! sh_ cat $PF | grep -q "sw987654"'

# a switch that was 3G shows as 4G
wp=$(pref_switch home Widgets 1)  # the Widgets view is off by default: on for the test, restored at the end
widgets_only BelleSwitch1Widget
# the newest switch widget: dumpsys lists "[n] id=<id>" two lines above its provider
id=$(sh_ dumpsys appwidget | grep -B2 "provider=.*BelleSwitch1Widget" | grep -o " id=[0-9]*" | cut -d= -f2 | sort -n | tail -1)
check "switch placed (id ${id:-none})" '[ -n "$id" ]'
sh_ am force-stop $LAUNCHER
sh_ "sed -i 's#<map>#<map><string name=\"sw$id\">3g</string>#' $PF"
widgets_pane
sh_ am broadcast -n $LAUNCHER/.BelleSwitch1Widget -a android.appwidget.action.APPWIDGET_UPDATE --eia appWidgetIds $id >/dev/null; sleep 2
d=$(dump)
check "an old 3G switch now reads 4G" 'echo "$d" | grep -q "content-desc=\"4G o[nf]*\""'
check "the stored kind is 4g now" 'sh_ cat $PF | grep -q "name=\"sw$id\">4g<"'

# the 4G switch: off takes LTE (and 5G) away, on gives LTE back
b=$(echo "$d" | grep -o 'content-desc="4G o[nf]*"[^>]*bounds="[^"]*"' | grep -o '\[[0-9,]*\]\[[0-9,]*\]' | tr '[],' '   ')
[ -n "$b" ] && { set -- $b; x=$(( ($1 + $3) / 2 )); y=$(( ($2 + $4) / 2 )); }
if [ -n "$sim" ] && [ -n "$b" ] && echo "$types0" | grep -q "LTE"; then
  sh_ input tap $x $y; sleep 2; t1=$(sh_ cmd phone get-allowed-network-types-for-users -s 0)
  check "4G off: no LTE or 5G allowed ($t1)" '! echo "$t1" | grep -qw "LTE\|NR"'
  check "4G off: the widget shows off" 'dump | grep -q "content-desc=\"4G off\""'
  sh_ input tap $x $y; sleep 2; t2=$(sh_ cmd phone get-allowed-network-types-for-users -s 0)
  check "4G on: LTE allowed again" 'echo "$t2" | grep -qw "LTE"'
  check "4G on: the widget shows on" 'dump | grep -q "content-desc=\"4G on\""'
fi

# put everything back
[ -n "$sim" ] && sh_ cmd phone set-allowed-network-types-for-users -s 0 $(mask_of "$types0") >/dev/null
check "allowed network types restored" '[ "$(sh_ cmd phone get-allowed-network-types-for-users -s 0)" = "$types0" ]'
sh_ am force-stop $LAUNCHER; sh_ cp /data/local/tmp/bc_net_bak.xml $PF
u=$(sh_ stat -c %u /data/data/$LAUNCHER); sh_ chown $u:$u $PF; sh_ chmod 660 $PF; sh_ restorecon $PF >/dev/null 2>&1
widgets_restore; home
pref_switch home Widgets "$wp" >/dev/null; home
