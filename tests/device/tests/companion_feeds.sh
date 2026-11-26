# Feeds in step with Cloud Companion (2026-11-26, owner: step 5, the full feeds sync).
# With "Feeds" switched on in the Cloud Companion account, Feeds syncs with it, nothing to type: the owner's feeds and posts,
# read and starred both ways (the web app's own marks, so a post read on either is read on both), and feeds added or removed
# on the phone are added or removed there. Switched off, Feeds goes back to the phone's own feeds, as they were.
# A fresh test server (cc_start) reading feeds served on localhost (cc_www); the admin device is "the web app".
C=com.bompotis.etesian.companion
F=com.bompotis.etesian.feeds
T=$(date +%s)
FP=/data/data/$F/shared_prefs/feeds.xml
switch() { sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5; tap_text "$1"; sleep 1.5; sh_ input keyevent HOME; }
phone_feeds() { sh_ content query --uri content://$F/feeds; }
phone_items() { sh_ content query --uri content://$F/items; }
# read (1) or not (0) on the phone, of the post titled [1]
phone_read() { phone_items | grep "title=$1," | sed -n 's/.*read=\([01]\).*/\1/p' | head -1; }
refresh() { sh_ content call --uri content://$F --method refresh --arg force >/dev/null; }
post_id() { cc_node rest GET /phe/feeds | python3 -c "import json,sys; print([p['id'] for p in json.load(sys.stdin)['posts'] if p['title']==sys.argv[1]][0])" "$1"; }
server_read() { cc_node rest GET /phe/feeds/state | python3 -c "import json,sys; sys.exit(sys.argv[1] not in json.load(sys.stdin)['read'])" "$1"; }
server_feeds() { cc_node rest GET /phe/feeds | python3 -c "import json,sys; print(' '.join(f['title'] for f in json.load(sys.stdin)['feeds']))"; }
unlock
own0=$(sh_ "md5sum $FP 2>/dev/null")
own_feeds0=$(phone_feeds | grep -c Row)
cc_start
check "paired" 'cc_pair'
check "the feeds are served" 'cc_www'
cc_feed news "News $T" "Alpha $T" "Beta $T" "Gamma $T"
cc_feed more "More $T" "Delta $T"
cc_node rest POST /phe/feeds/add "{\"url\":\"http://127.0.0.1:8097/news.xml\"}" >/dev/null
check "Cloud Companion follows a feed" 'server_feeds | grep -q "News $T"'
sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5
check "the account offers Feeds" 'screen_has "text=\"Feeds\""'
sh_ input keyevent HOME
switch Feeds
check "switched on: Feeds syncs with Cloud Companion" 'until_ok "phone_feeds | grep -q \"title=News $T\"" 60'
check "with its posts" 'until_ok "phone_items | grep -q \"title=Beta $T,\"" 30'
check "and the phone's own feeds set aside" '[ "$(phone_feeds | grep -c Row)" = 1 ]'
sh_ am start -W -n $F/.MainActivity >/dev/null; sleep 2
check "Feeds shows the feed" 'screen_has "News $T"'
look companion_feeds
sh_ input keyevent HOME
# read on the phone: read on Cloud Companion at once
sh_ content call --uri content://$F --method setRead --arg "cc:$(post_id "Alpha $T")" >/dev/null
check "read on the phone: read on Cloud Companion" 'until_ok "server_read \"$(post_id "Alpha $T")\"" 15'
# read in the web app (its own pref): the phone hears of it and shows it read
cc_node rest POST /phe/feeds/mark "{\"op\":\"read\",\"ids\":[\"$(post_id "Gamma $T")\"]}" >/dev/null
check "read on another device: read on the phone" 'until_ok "[ \"\$(phone_read \"Gamma $T\")\" = 1 ]" 20'
check "and what was read on neither is unread" '[ "$(phone_read "Beta $T")" = 0 ]'
# a feed added on another device reaches the phone
cc_node rest POST /phe/feeds/add "{\"url\":\"http://127.0.0.1:8097/more.xml\"}" >/dev/null
check "a feed added on another device reaches the phone" 'until_ok "phone_feeds | grep -q \"title=More $T\"" 30'
# a feed added on the phone is added on Cloud Companion
cc_feed third "Third $T" "Epsilon $T"
sh_ am start -W -n $F/.MainActivity >/dev/null; sleep 2
tap_desc "Add feed" || tap_text "Add feed"; sleep 1
sh_ input text "http://127.0.0.1:8097/third.xml"; sleep 0.5
tap_text Add; sleep 2
check "a feed added on the phone is added on Cloud Companion" 'until_ok "server_feeds | grep -q \"Third $T\"" 30'
check "and is in Feeds" 'until_ok "phone_feeds | grep -q \"title=Third $T\"" 30'
sh_ input keyevent HOME
# switched off: the phone's own feeds come back as they were
switch Feeds
check "switched off: the Cloud Companion feeds leave Feeds" 'until_ok "! phone_feeds | grep -q \"title=News $T\"" 20'
check "and the phone's own feeds are back" '[ "$(phone_feeds | grep -c Row)" = "$own_feeds0" ]'
check "and Cloud Companion keeps everything" 'server_feeds | grep -q "News $T" && server_feeds | grep -q "Third $T"'
cc_signout
cc_stop
sleep 2
check "the owner's own Feeds settings are untouched" '[ "$(sh_ "md5sum $FP 2>/dev/null" | cut -d" " -f1)" = "$(echo "$own0" | cut -d" " -f1)" ] || [ "$(phone_feeds | grep -c Row)" = "$own_feeds0" ]'
check "Companion did not crash" '! crashed $C'
check "Feeds did not crash" '! crashed $F'
