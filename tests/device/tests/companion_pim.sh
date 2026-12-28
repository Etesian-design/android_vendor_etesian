# Contacts and calendar through Cloud Companion (2026-11-26, owner: step 4 of the Cloud Companion integration).
# The Cloud Companion account keeps the hub's address book and calendar in step with the phone's Contacts and Calendar,
# both ways, each only while its switch is on in the account settings. A fresh test server (cc_start) with Cloud
# Companion's fake hub (cc_hub); the admin device (phecloud-node) is "another device" editing the hub.
#   - off: nothing on the phone; on: the hub's contact and event are in Contacts and Calendar;
#   - changed on another device: pushed, the phone has it; added, edited or deleted on the phone: on the hub;
#   - switched off: the phone's copy goes. The owner's own contacts and calendars are never touched (all by account).
C=com.bompotis.etesian.companion
T=$(date +%s)
DAY=$(date -u -d tomorrow +%F)
hub_contacts() { cc_hubreq '"op":"contacts.list"'; }
hub_events() { cc_hubreq "\"op\":\"events.list\",\"from\":\"$(date -u -d yesterday +%F)\",\"to\":\"$(date -u -d '+30 days' +%F)\""; }
# the href and etag of the hub's item whose name or title is [1], as JSON fields
hub_ref() { python3 -c "import json,sys; d=json.load(sys.stdin); x=[i for i in d.get('contacts',[])+d.get('events',[]) if sys.argv[1] in (i.get('name'),i.get('title'))][0]; print('\"href\":%s,\"etag\":%s' % (json.dumps(x['href']), json.dumps(x['etag'])))" "$1"; }
switch() { sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5; tap_text "$1"; sleep 1.5; sh_ input keyevent HOME; }
unlock
# the test build has the permissions the ROM grants with default-permissions (granted at first boot only)
for p in READ_CONTACTS WRITE_CONTACTS READ_CALENDAR WRITE_CALENDAR; do sh_ pm grant $C android.permission.$p; done
cc_hub_env
cc_start
check "the fake hub is up" 'cc_hub'
check "paired" 'cc_pair'
cc_hubreq "\"op\":\"contacts.save\",\"contact\":{\"name\":\"Ada Lovelace $T\",\"given\":\"Ada\",\"family\":\"Lovelace $T\",\"phones\":[{\"type\":\"cell\",\"value\":\"+44 20 7946 0$((T % 1000))\"}],\"emails\":[{\"type\":\"work\",\"value\":\"ada$T@example.org\"}]}" >/dev/null
cc_hubreq "\"op\":\"events.save\",\"event\":{\"title\":\"Stand-up $T\",\"start\":\"${DAY}T09:00:00Z\",\"end\":\"${DAY}T09:15:00Z\",\"location\":\"Kitchen\"}" >/dev/null
check "the hub has the contact and the event" 'hub_contacts | grep -q "Ada Lovelace $T" && hub_events | grep -q "Stand-up $T"'
sleep 3
check "sync off: no Cloud Companion contacts or calendar on the phone" '[ -z "$(cc_phone_contacts | grep Row)" ] && [ -z "$(cc_phone_calendars | grep Row)" ]'
sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5
check "the account offers Contacts and Calendar" 'screen_has "text=\"Contacts\"" && screen_has "text=\"Calendar\""'
sh_ input keyevent HOME
switch Contacts
switch Calendar
check "switched on: the phone syncs both" 'until_ok "cc_node nodes | grep -q \"\\\"contacts\\\"\" && cc_node nodes | grep -q \"\\\"calendar\\\"\"" 10'
check "the hub's contact is in the phone's Contacts" 'until_ok "cc_phone_contacts | grep -q \"display_name=Ada Lovelace $T\"" 60'
check "with its number and email" 'cc_phone_data | grep "Ada Lovelace $T" | grep -q "data1=+44 20 7946 0$((T % 1000))" && cc_phone_data | grep -q "data1=ada$T@example.org"'
check "the account has its calendar, Cloud Companion" 'until_ok "cc_phone_calendars | grep -q \"calendar_displayName=Cloud Companion\"" 30'
check "the hub's event is in it" 'until_ok "cc_phone_events | grep -q \"title=Stand-up $T\"" 60'
sh_ am start -W -a android.intent.action.MAIN -c android.intent.category.APP_CONTACTS >/dev/null; sleep 2.5
check "Contacts lists it" 'screen_has "Ada Lovelace $T"'
look companion_pim_contacts
sh_ input keyevent HOME
# changed on another device: pushed to the phone
cc_hubreq "\"op\":\"contacts.save\",\"contact\":{$(hub_contacts | hub_ref "Ada Lovelace $T"),\"name\":\"Ada Lovelace $T\",\"given\":\"Ada\",\"family\":\"Lovelace $T\",\"org\":\"Engines $T\",\"phones\":[{\"type\":\"cell\",\"value\":\"+44 20 7946 0$((T % 1000))\"}]}" >/dev/null
check "edited on another device: the phone has it at once" 'until_ok "cc_phone_data | grep -q \"data1=Engines $T\"" 20'
cc_hubreq "\"op\":\"events.delete\",$(hub_events | hub_ref "Stand-up $T")" >/dev/null
check "an event deleted on another device leaves the phone" 'until_ok "! cc_phone_events | grep -q \"title=Stand-up $T\"" 20'
# added, edited and deleted on the phone (as Contacts and Calendar write: not as the sync adapter)
ACC=$(sh_ dumpsys account | sed -n "s/.*Account {name=\(.*\), type=$C}.*/\1/p" | head -1)
check "the phone's Cloud Companion account is known" '[ -n "$ACC" ]'

# the account name is the server's address ("127.0.0.1:18080"): its colon cannot go in a --bind, so in the URI
sh_ "content insert --uri 'content://com.android.contacts/raw_contacts?account_type=$C&account_name=$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$ACC")' --bind starred:i:0"
BOB=$(cc_phone_contacts | grep -v 'display_name=Ada' | grep 'display_name=NULL\|sourceid=NULL' | head -1 | sed 's/.*_id=\([0-9]*\),.*/\1/')
sh_ "content insert --uri content://com.android.contacts/data --bind raw_contact_id:i:$BOB --bind mimetype:s:vnd.android.cursor.item/name --bind data1:s:'Bob Builder $T'"
sh_ "content insert --uri content://com.android.contacts/data --bind raw_contact_id:i:$BOB --bind mimetype:s:vnd.android.cursor.item/phone_v2 --bind data1:s:'+30 210 555 $((T % 10000))' --bind data2:i:2"
check "a contact added on the phone reaches the hub" 'until_ok "hub_contacts | grep -q \"Bob Builder $T\"" 90'
check "with its number, as a mobile" 'hub_contacts | python3 -c "import json,sys; c=[x for x in json.load(sys.stdin)[\"contacts\"] if x[\"name\"]==\"Bob Builder $T\"][0]; sys.exit(c[\"phones\"][0][\"type\"]!=\"cell\" or c[\"phones\"][0][\"value\"]!=\"+30 210 555 $((T % 10000))\")"'
check "and the phone knows it is on the hub now" 'until_ok "cc_phone_contacts | grep \"Bob Builder $T\" | grep -qv sourceid=NULL" 20'
ADA=$(cc_phone_contacts | grep "Ada Lovelace $T" | sed 's/.*_id=\([0-9]*\),.*/\1/')
sh_ "content delete --uri content://com.android.contacts/raw_contacts --where \"_id=$ADA\""
check "a contact deleted on the phone leaves the hub" 'until_ok "! hub_contacts | grep -q \"Ada Lovelace $T\"" 90'
CAL=$(cc_phone_calendars | grep "Cloud Companion" | sed 's/.*_id=\([0-9]*\),.*/\1/')
START=$(( ($(date -u -d "$DAY 14:00" +%s)) * 1000 ))
sh_ "content insert --uri content://com.android.calendar/events --bind calendar_id:i:$CAL --bind title:s:'Dentist $T' --bind dtstart:l:$START --bind dtend:l:$((START + 1800000)) --bind eventTimezone:s:UTC"
check "an event added on the phone reaches the hub" 'until_ok "hub_events | grep -q \"Dentist $T\"" 90'
check "at its time" 'hub_events | python3 -c "import json,sys; e=[x for x in json.load(sys.stdin)[\"events\"] if x[\"title\"]==\"Dentist $T\"][0]; sys.exit(not (e[\"start\"].startswith(\"${DAY}T14:00\") and e[\"end\"].startswith(\"${DAY}T14:30\")))"'
# switched off: the phone's copy goes
switch Contacts
check "Contacts switched off: its contacts leave the phone" 'until_ok "[ -z \"\$(cc_phone_contacts | grep Row)\" ]" 20'
switch Calendar
check "Calendar switched off: its calendar leaves the phone" 'until_ok "[ -z \"\$(cc_phone_calendars | grep Row)\" ]" 20'
check "and the hub keeps everything" 'hub_contacts | grep -q "Bob Builder $T" && hub_events | grep -q "Dentist $T"'
cc_signout
cc_stop
check "Companion did not crash" '! crashed $C'
check "Contacts did not crash" '! crashed com.bompotis.etesian.contacts'
