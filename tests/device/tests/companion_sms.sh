# Texts through Cloud Companion (2026-11-26, owner): Messaging is the phone's SMS for Cloud Companion, through the
# Companion app's bridge, only as switched on in the account settings. "Text messages" uploads texts with their read
# state, reads follow across devices, and a new pairing gets the texts back; "Send texts through this phone" sends what
# is written on the web desktop. A fresh test server (cc_start); sending runs in flight mode, so no text leaves the phone.
C=com.bompotis.etesian.companion
M=com.bompotis.etesian.messaging
unlock
check "Messaging is the SMS app" 'sh_ cmd role get-role-holders android.app.role.SMS | grep -q $M'
cc_start
check "paired" 'cc_pair'
P=$(cc_phone)
N=+4917112340$((RANDOM % 90 + 10)); K=$(echo "$N" | tr -dc 0-9 | tail -c 9)
T=$(date +%s)
# (one string for the phone's shell, so a text with spaces stays one value)
inbox() { sh_ "content insert --uri content://sms/inbox --bind address:s:$N --bind \"body:s:$1\" --bind date:l:$(( $(date +%s) * 1000 )) --bind read:i:0 --bind seen:i:0"; }
sms_where() { local op=$1 w=$2; shift 2; sh_ "content $op --uri content://sms $* --where \"$w\""; }
convs() { cc_node rest GET /sms/conversations; }
unread_of() { convs | python3 -c "import json,sys; c=[x for x in json.load(sys.stdin)['conversations'] if x['key']=='$K']; print(c[0].get('unread',0) if c else 'none')"; }
thread() { cc_node rest GET "/sms/thread?key=$K"; }
# The phone's copy of a text: "read=0|1", or nothing when it is not there.
on_phone() { sms_where query "body='$1'" --projection read | grep -o 'read=[01]' | head -1; }
inbox "E2E one $T"
sleep 4
check "SMS sync off: nothing uploaded" '[ "$(unread_of)" = none ]'
check "Messaging offers its switches in the account settings" 'screen_has "text=\"Text messages\"" && screen_has "text=\"Send texts through this phone\""'
tap_text "Text messages"; sleep 1
check "switched on: the phone syncs sms" 'until_ok "cc_node nodes | grep -q \"\\\"sms\\\"\"" 10'
check "its texts are uploaded, unread ($(unread_of))" 'until_ok "[ \"\$(unread_of)\" = 1 ]" 20'
sms_where update "body='E2E one $T'" --bind read:i:1
check "read on the phone: read on Cloud Companion" 'until_ok "[ \"\$(unread_of)\" = 0 ]" 20'
inbox "E2E two $T"
check "a second text arrives unread" 'until_ok "[ \"\$(unread_of)\" = 1 ]" 20'
cc_node rest POST /sms/read "{\"key\":\"$K\"}" >/dev/null
check "read on the web: read on the phone" 'until_ok "[ \"\$(on_phone \"E2E two $T\")\" = read=1 ]" 20'
# Sending: in flight mode, so the text fails instead of leaving the phone; it must appear here and be reported.
check "sending is off until allowed" '! cc_node rest POST /sms/send "{\"device\":\"$P\",\"number\":\"$N\",\"body\":\"E2E never $T\"}" >/dev/null'
tap_text "Send texts through this phone"; sleep 1
check "allowed: the phone takes sms.send" 'until_ok "cc_node nodes | grep -q sms.send" 10'
sh_ cmd connectivity airplane-mode enable; sleep 2
r=$(cc_node rest POST /sms/send "{\"device\":\"$P\",\"number\":\"$N\",\"body\":\"E2E out $T\"}")
check "queued on the web for this phone ($r)" 'echo "$r" | grep -q "\"id\""'
check "the phone takes it into its conversation" 'until_ok "[ -n \"\$(on_phone \"E2E out $T\")\" ]" 30'
st() { thread | python3 -c "import json,sys; m=[x for x in json.load(sys.stdin)['messages'] if x['body']=='E2E out $T']; print(','.join(x['status'] for x in m))"; }
check "reported back: not stuck queued ($(st))" 'until_ok "st | grep -qx \"failed\|sent\"" 90'
check "and listed once" '[ "$(st | tr , "\n" | wc -l)" = 1 ]'
sh_ cmd connectivity airplane-mode disable
r=$(cc_node cmd -to $P -cap sms.send -args "{\"number\":\"\",\"body\":\"x\"}")
check "a direct send without a number is refused ($r)" 'echo "$r" | grep -q "\"ok\":false"'
# A new phone: paired again (a new device id), with one text gone from the phone; it comes back, and nothing is doubled.
sms_where delete "body='E2E one $T'"
check "paired again" 'cc_pair'
tap_text "Text messages"; sleep 1
check "the deleted text is restored" 'until_ok "[ -n \"\$(on_phone \"E2E one $T\")\" ]" 30'
sleep 5
n=$(thread | python3 -c "import json,sys; print(len([x for x in json.load(sys.stdin)['messages'] if '$T' in x['body']]))")
check "Cloud Companion holds each text once ($n)" '[ "$n" = 3 ]'
check "restored as read, as it was" '[ "$(on_phone "E2E one $T")" = read=1 ]'
look companion_sms
sms_where delete "body LIKE '%$T'"
cc_signout
cc_stop
check "Messaging did not crash" '! crashed $M'
check "Companion did not crash" '! crashed $C'
