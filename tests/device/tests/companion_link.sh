# Cloud Companion on the phone (2026-11-25, owner): Settings → Accounts → Cloud Companion pairs the phone with a code over
# the /ws API; the phone is then a client and a node others may use, and only for what the user switched on on the phone.
# A fresh test server of this build (cc_start), never a live one.
C=com.bompotis.etesian.companion
unlock
# The ROM grants it (default-permissions_com.bompotis.etesian.companion.xml); pm clear takes runtime grants away.
cc_start
# A persistent app cannot be cleared: a phone still paired from before signs out first (which also resets what it allows).
sh_ pm grant $C android.permission.POST_NOTIFICATIONS
sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 2
screen_has 'text="Sign out"' && { tap_text "Sign out"; sleep 1.5; }
# Active notifications only (dumpsys also lists the archive of past ones).
shown() { sh_ dumpsys notification --noredact | sed -n '/Notification List:/,/Snoozed/p' | grep -q "$1"; }
check "not paired: the pairing page" 'screen_has "text=\"Pair\""'
tap_desc Server; sh_ input text "$CC_HOST:$CC_PORT"
tap_desc "Pairing code"; sh_ input text "$(cc_paircode)"
sh_ input keyevent BACK; sleep 0.5; tap_text Pair; sleep 4
check "paired: the account page, connected" 'screen_has "text=\"Connected\""'
look companion_account
check "the account is in Settings → Accounts" 'sh_ dumpsys account | grep -q "Account {name=.*type=com.bompotis.etesian.companion"'
P=$(cc_phone)
check "the server lists the phone ($P)" '[ -n "$P" ]'
nl=$(cc_node nodes)
check "online, allowing nothing yet" 'echo "$nl" | python3 -c "import json,sys; n=[x for x in json.load(sys.stdin)[\"list\"] if x[\"dev\"]==\"$P\"][0]; sys.exit(0 if n[\"online\"] and not n[\"caps\"] else 1)"'
r=$(cc_node cmd -to $P -cap device.ring)
check "a command it does not allow is refused ($r)" 'echo "$r" | grep -q "\"ok\":false"'
check "the switches are N9 rows with i buttons" 'screen_has "content-desc=\"About Ring this phone\""'
tap_text "Ring this phone"; sleep 1.5
check "switched on: the phone allows it ($(cc_node nodes | grep -o "device.ring" | head -1))" 'cc_node nodes | grep -q "device.ring"'
r=$(cc_node cmd -to $P -cap device.ring -args '{"seconds":20}')
check "Ring this phone from the desktop ($r)" 'echo "$r" | grep -q "\"ok\":true"'
sleep 1
check "it rings, with a Stop" 'shown "Test desktop is looking for this phone"'
sh_ am broadcast -a $C.STOP_RING -p $C >/dev/null; sleep 1
check "Stop ends it" '! shown "is looking for this phone"'
r=$(cc_node cmd -to $P -cap notify -args '{"title":"Hello","body":"From the desktop"}')
check "notifications stay off until allowed ($r)" 'echo "$r" | grep -q "\"ok\":false"'
tap_text "Notifications from other devices"; sleep 1.5
r=$(cc_node cmd -to $P -cap notify -args '{"title":"Hello phone","body":"From the desktop"}')
check "allowed: a notification from the desktop ($r)" 'echo "$r" | grep -q "\"ok\":true" && sleep 1 && shown "Hello phone"'
tap_text "Ring this phone"; sleep 1.5
r=$(cc_node cmd -to $P -cap device.ring)
check "switched off again: refused ($r)" 'echo "$r" | grep -q "\"ok\":false"'
# Reconnects by itself: the server restarts with the same database.
D=$CC_DIR; kill "$(cat $D/pid)"; sleep 2
cc_serve
for _ in $(seq 40); do cc_node nodes 2>/dev/null | grep -q "\"dev\":\"$P\"[^}]*\"online\":true\|\"online\":true[^}]*\"dev\":\"$P\"" && break; sleep 1; done
check "back online by itself after the server restarts" 'cc_node nodes | python3 -c "import json,sys; sys.exit(0 if [x for x in json.load(sys.stdin)[\"list\"] if x[\"dev\"]==\"$P\"][0][\"online\"] else 1)"'
# Signing out: offline, the account gone.
tap_text "Sign out"; sleep 2
check "signed out: the pairing page again" 'screen_has "text=\"Pair\""'
check "and the account is gone" '! sh_ dumpsys account | grep -q "Account {name=.*type=com.bompotis.etesian.companion"'
check "offline on the server" 'cc_node nodes | python3 -c "import json,sys; sys.exit(0 if not [x for x in json.load(sys.stdin)[\"list\"] if x[\"dev\"]==\"$P\"][0][\"online\"] else 1)"'
sh_ input keyevent HOME
cc_stop
check "Companion did not crash" '! crashed $C'
