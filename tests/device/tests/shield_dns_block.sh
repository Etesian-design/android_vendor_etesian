# Owner 2026-12-04: ad and tracker blocking in the phone's own DNS (netd's resolver hook reads what Etesian Shield
# writes), per-app exceptions, no VPN; OFF by default and offered in the first-boot wizard. Offline: every list is
# switched off and one site of the test's own is blocked, so nothing is downloaded. The shell's lookups go through
# netd like any app's.
SH=com.bompotis.etesian.shield
D=/data/misc/etesian_dns
P=/data/data/$SH/shared_prefs/shield.xml
# Output captured first: grep -q leaving early would break the pipe.
resolves() { local o; o=$(sh_ ping -c1 -W1 "$1" 2>&1); grep -q "^PING " <<< "$o"; }
unknown() { local o; o=$(sh_ ping -c1 -W1 "$1" 2>&1); grep -q "unknown host" <<< "$o"; }
SUID=$(sh_ id -u)
# after a reboot Wi-Fi may still be connecting: wait for the network before judging what resolves
for i in $(seq 15); do resolves example.com && break; sleep 2; done
prefs0=$(sh_ cat $P 2>/dev/null)
check "off by default: no blocklist for netd" '[ "$(sh_ ls $D/blocklist 2>/dev/null)" = "" ] || grep -q "name=\"on\" value=\"true\"" <<< "$prefs0"'
check "the folder is netd's to read (SELinux)" 'sh_ ls -Z -d $D | grep -q etesian_dns_file'
# the test's own setup: lists off, example.org blocked
sh_ am force-stop $SH
sh_ "mkdir -p /data/data/$SH/shared_prefs; cat > $P" <<'X'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <boolean name="src_stevenblack" value="false" />
    <string name="blocked_own">example.org</string>
</map>
X
sh_ chown $(sh_ stat -c %u:%g /data/data/$SH) $P; sh_ restorecon $P
unlock; sh_ am start -S -W -n $SH/.ShieldActivity >/dev/null; sleep 2
check "before: www.example.org resolves" 'resolves www.example.org'
tap_desc "On: Block ads and trackers"; sleep 4
shot shield_on
check "on: the blocklist is written" 'sh_ cat $D/blocklist | grep -qx example.org'
check "a site under a blocked one is not found" 'unknown www.example.org'
check "others still resolve" 'resolves example.com'
sleep 11; unknown www.example.org
check "netd counts what it blocked (for the shell's uid)" 'sh_ cat $D/stats | grep -q "^$SUID [1-9]"'
tap_desc "On: Block ads and trackers"; sleep 4
check "off: the blocklist is gone" '[ -z "$(sh_ ls $D/blocklist 2>/dev/null)" ]'
check "and the site resolves again" 'resolves www.example.org'
# Stage 2, the firewall (GlassWire is the target): monitoring notes each app's lookups; per-app Wi-Fi block through
# Android's network policy. Both off by default.
check "monitoring off by default" '[ -z "$(sh_ ls $D/monitor 2>/dev/null)" ] || grep -q "name=\"monitor\" value=\"true\"" <<< "$prefs0"'
tap_desc "On: Watch what apps connect to"; sleep 3
sh_ ping -c1 -W1 lookup-test.example.net >/dev/null 2>&1; sleep 11; sh_ ping -c1 -W1 example.com >/dev/null 2>&1
check "netd notes what the shell looked up" 'sh_ cat $D/lookups | grep -q "^$SUID lookup-test.example.net "'
GUID=$(sh_ stat -c %u /data/data/com.bompotis.etesian.browser 2>/dev/null)
sh_ am start -S -W -n $SH/.ShieldActivity --es page firewall >/dev/null; sleep 2
shot shield_firewall
tap_desc "On: Wi-Fi: Browser"; sleep 2
check "the switch blocks the app's Wi-Fi (Android's network policy)" 'sh_ dumpsys netpolicy | grep -A0 "UID=$GUID " | grep -q "REJECT_WIFI"'
tap_desc "On: Wi-Fi: Browser"; sleep 2
check "and allows it again" '! sh_ dumpsys netpolicy | grep -A0 "UID=$GUID " | grep -q "REJECT_WIFI"'
sh_ am start -S -W -n $SH/.ShieldActivity --es page usage >/dev/null; sleep 3
shot shield_usage
check "network use lists apps by data" 'sh_ uiautomator dump /sdcard/u.xml >/dev/null; sh_ cat /sdcard/u.xml | grep -q "Wi-Fi [0-9.]* [kMG]*B, mobile"'
sh_ am start -S -W -n $SH/.ShieldActivity >/dev/null; sleep 2
tap_desc "On: Watch what apps connect to"; sleep 3
check "monitoring off removes what was noted" '[ -z "$(sh_ ls $D/lookups $D/monitor 2>/dev/null)" ]'
# restore
sh_ am force-stop $SH
if [ -n "$prefs0" ]; then printf '%s\n' "$prefs0" | sh_ "cat > $P"; else sh_ rm -f $P; fi
home; lock
