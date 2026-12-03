# Owner 2026-12-02: Glance's cards under the News search bar, as Google Discover has: a followed team's game (from
# ESPN, or LiveScore for football and basketball it lacks), a stock, an exchange rate. Test cards come from Glance's
# shell-only fixture (never the live web); the News view shows them two to a row with the right colours, a tap on the
# add tile opens Glance's settings, whose Cards section can add a team, a stock and a rate.
unlock
GL=com.bompotis.etesian.glance
dumpn() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
tap_desc() { set -- $(dumpn | tr '>' '\n' | grep "content-desc=\"$1\"" | grep -o 'bounds="[^"]*"' | head -1 | tr -cs '0-9' ' ')
  [ -n "$4" ] && sh_ input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); }
news() { home; for _ in 1 2 3 4 5 6 7; do [ "$(home_pane)" = news ] && break; sh_ input swipe 100 1700 1000 1700 300; sleep 1.2; done; sleep 1.5; }
fixture() { sh_ "content call --uri content://$GL --method cards_fixture --arg '$1'" >/dev/null; }
glance_aside
np=$(pref_switch home News 1)
fixture '[{"key":"TEAM:435","kind":"TEAM","title":"PAOK - OLY","value":"1 – 2","detail":"FT","trend":1,"left":"🇬🇷","right":"🇬🇷","ball":"⚽"},{"key":"STOCK:AAPL","kind":"STOCK","title":"AAPL","value":"351.38","detail":"−0.34%","trend":-1},{"key":"FX:EUR/USD","kind":"FX","title":"EUR - USD","value":"1.0856","detail":"+0.12%","trend":0,"left":"🇪🇺","right":"🇺🇸"}]'
news
x=$(dumpn)
check "the cards sit under the search bar" 'echo "$x" | grep -q "content-desc=\"news:cards\""'
for t in "PAOK - OLY" "AAPL" "EUR - USD"; do check "a card: $t" 'echo "$x" | grep -q "content-desc=\"card:$t\""'; done
check "the score and the price show" 'echo "$x" | grep -q "text=\"1 – 2\"" && echo "$x" | grep -q "text=\"351.38\""'
b() { echo "$x" | grep -o "content-desc=\"card:$1\"[^>]*bounds=\"[^\"]*\"" | grep -o 'bounds=.*' | tr -cs '0-9' ' '; }
read -r a1 a2 a3 a4 <<<"$(b "PAOK - OLY")"; read -r s1 s2 s3 s4 <<<"$(b AAPL)"; read -r f1 f2 f3 f4 <<<"$(b "EUR - USD")"
check "three to a row" '[ "$a2" = "$s2" ] && [ "$a2" = "$f2" ] && [ "$s1" -gt "$a3" ] && [ "$f1" -gt "$s3" ]'
check "centred (left $a1, right $(( 1080 - f3 )))" '[ $(( a1 - (1080 - f3) )) -ge -4 ] && [ $(( a1 - (1080 - f3) )) -le 4 ]'
check "compact: a row under 70dp ($((a4 - a2)) px)" '[ $((a4 - a2)) -le 210 ]'
check "one row only until opened" '! echo "$x" | grep -q "content-desc=\"cards:add\""'
col() { adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('RGB'); x0,y0,x1,y1=$1,$2,$3,$4
g=r=0
for y in range(y0,y0+(y1-y0)//2):
  for x in range(x0+(x1-x0)//2,x1):
    p=im.getpixel((x,y)); g+= p[1]>150 and p[0]<140; r+= p[0]>200 and p[1]<120
print(g,r)"; }
read -r ag ar <<<"$(col $a1 $a2 $a3 $a4)"; read -r sg sr <<<"$(col $s1 $s2 $s3 $s4)"
echo "       won card green/red px: $ag/$ar, falling stock: $sg/$sr"
check "a win is green, a fall is red" '[ "$ag" -gt 20 ] && [ "$ar" -lt 5 ] && [ "$sr" -gt 20 ] && [ "$sg" -lt 5 ]'
shot news_cards
T_() { echo "$x" | tr '>' '\n' | grep "text=\"$1\"" | grep -o 'bounds="[^"]*"' | head -1 | tr -cs '0-9' ' '; }
read -r l1 l2 l3 l4 <<<"$(T_ 'FT')"; read -r v1 v2 v3 v4 <<<"$(T_ '1 – 2')"; read -r n1 n2 n3 n4 <<<"$(T_ 'PAOK - OLY')"
check "first line: HOME - AWAY and the state; second: the score" '[ "$l1" -ge "$n3" ] && [ $(( l2 - n4 )) -lt 0 ] && [ "$v2" -ge "$n4" ] && [ $((a4 - v4)) -ge 4 ]'
D_() { echo "$x" | tr '>' '\n' | grep "content-desc=\"$1\"" | grep -o 'bounds="[^"]*"' | head -1 | tr -cs '0-9' ' '; }
read -r f1_ _ f3_ _ <<<"$(D_ home)"; read -r g1_ _ g3_ _ <<<"$(D_ away)"
check "home's flag on the left of the score, away's on the right" '[ -n "$f3_" ] && [ -n "$g1_" ] && [ "$f3_" -le "$v1" ] && [ "$g1_" -ge "$v3" ]'
tap_desc "All cards"; sleep 1.5; x=$(dumpn)
check "the arrow opens the rest" 'echo "$x" | grep -q "content-desc=\"cards:add\"" && echo "$x" | grep -q "content-desc=\"Fewer cards\""'
tap_desc "Fewer cards"; sleep 1.5; x=$(dumpn)
check "and closes it" '! echo "$x" | grep -q "content-desc=\"cards:add\""'

# a game being played: a red dot and the minute
fixture '[{"key":"TEAM:435","kind":"TEAM","title":"OLY - PAOK","value":"0 – 0","detail":"63\u0027","live":true}]'; sleep 2; x=$(dumpn)
check "live: a dot and the minute" 'echo "$x" | grep -q "content-desc=\"live\"" && echo "$x" | grep -q "63"'
fixture '[{"key":"TEAM:435","kind":"TEAM","title":"PAOK - OLY","value":"1 – 2","detail":"FT","trend":1},{"key":"STOCK:AAPL","kind":"STOCK","title":"AAPL","value":"351.38","detail":"−0.34%","trend":-1},{"key":"FX:EUR/USD","kind":"FX","title":"EUR - USD","value":"1.0856","detail":"+0.12%","trend":0}]'; sleep 2

# a card's own page, from a saved answer; never a website
day=86400000; T=$(( $(date +%s) * 1000 ))
det="{\"TEAM:435\":{\"matches\":[{\"time\":$(( T - day / 2 )),\"state\":\"post\",\"home\":true,\"them\":\"PAOK\",\"ours\":\"2\",\"theirs\":\"1\",\"result\":1,\"competition\":\"Super League\",\"league\":\"gre.1\"},{\"time\":$(( T + 3 * day )),\"state\":\"pre\",\"home\":false,\"them\":\"Aris\"},{\"time\":$(( T - 9 * day )),\"state\":\"post\",\"home\":false,\"them\":\"Volos\",\"ours\":\"0\",\"theirs\":\"3\",\"result\":-1}],\"tables\":[{\"name\":\"Super League\",\"rows\":[[1,\"443\",\"Panathinaikos\",\"12\",\"11\",\"0\",\"1\",\"0\",\"33\"],[2,\"435\",\"Olympiacos\",\"12\",\"11\",\"0\",\"1\",\"0\",\"31\"],[3,\"887\",\"AEK\",\"12\",\"10\",\"0\",\"2\",\"0\",\"29\"],[4,\"605\",\"PAOK\",\"12\",\"10\",\"0\",\"2\",\"0\",\"27\"],[5,\"11553\",\"Aris\",\"12\",\"9\",\"0\",\"3\",\"0\",\"25\"],[6,\"1010\",\"OFI\",\"12\",\"9\",\"0\",\"3\",\"0\",\"23\"],[7,\"21969\",\"Kifisia\",\"12\",\"8\",\"0\",\"4\",\"0\",\"21\"],[8,\"2575\",\"Iraklis\",\"12\",\"8\",\"0\",\"4\",\"0\",\"19\"],[9,\"132429\",\"Kalamata\",\"12\",\"7\",\"0\",\"5\",\"0\",\"17\"],[10,\"11431\",\"Panetolikos\",\"12\",\"7\",\"0\",\"5\",\"0\",\"15\"],[11,\"8354\",\"Asteras\",\"12\",\"6\",\"0\",\"6\",\"0\",\"13\"],[12,\"6790\",\"Atromitos\",\"12\",\"6\",\"0\",\"6\",\"0\",\"11\"],[13,\"5276\",\"Levadiakos\",\"12\",\"5\",\"0\",\"7\",\"0\",\"9\"],[14,\"20043\",\"Volos\",\"12\",\"5\",\"0\",\"7\",\"0\",\"7\"]]},{\"name\":\"Other group\",\"rows\":[[1,\"1\",\"Elsewhere\",\"12\",\"9\",\"0\",\"3\",\"0\",\"27\"]]}]},\"STOCK:AAPL\":{\"points\":[[1796000000000,340.0],[1796100000000,352.5],[1796200000000,351.38]],\"figures\":[[\"Volume\",\"1,234\"]]},\"FX:EUR/USD\":{\"points\":[[1796000000000,1.10],[1796100000000,1.20]],\"figures\":[[\"Lowest\",\"1.1000\"]]}}"
sh_ "content call --uri content://$GL --method cards_detail_fixture --arg '$det'" >/dev/null
tap_desc "card:PAOK - OLY"; sleep 2.5; x=$(dumpn)
check "a team opens its own page ($(top_activity))" 'top_activity | grep -q "^$GL/.CardActivity"'
check "with the game, the next ones and the results" 'echo "$x" | grep -q "text=\"2 – 1\"" && echo "$x" | grep -q "text=\"Next games\"" && echo "$x" | grep -q "content-desc=\"match:Aris\"" && echo "$x" | grep -q "content-desc=\"match:Volos\""'
read -r h1 h2 h3 h4 <<<"$(T_ '2 – 1')"; read -r q1 q2 q3 q4 <<<"$(T_ 'Full time')"
check "the score is centred over Full time" '[ -n "$h1" ] && [ -n "$q1" ] && [ $(( (h1 + h3) - (q1 + q3) )) -ge -6 ] && [ $(( (h1 + h3) - (q1 + q3) )) -le 6 ]'
shot card_team
check "the table waits behind its button" '! echo "$x" | grep -q "text=\"Panathinaikos\"" && echo "$x" | grep -q "content-desc=\"range:Table\""'
tap_desc "range:Table"; sleep 2; x=$(dumpn)
check "Table: the places, the followed team marked" 'echo "$x" | grep -q "content-desc=\"place:Panathinaikos\"" && echo "$x" | grep -q "content-desc=\"mine:Olympiacos\"" && ! echo "$x" | grep -q "content-desc=\"match:Aris\""'
shot card_table; sh_ input swipe 500 1700 500 300 400; sleep 1.5; sh_ input swipe 500 1700 500 300 400; sleep 1.5; x=$(dumpn)
check "the whole table: down to the last place" 'echo "$x" | grep -q "content-desc=\"place:Volos\""'
check "the other groups wait behind a button" '! echo "$x" | grep -q "place:Elsewhere" && echo "$x" | grep -q "text=\"Show all groups\""'
tap_text "Show all groups"; sleep 1.5; sh_ input swipe 500 1700 500 300 400; sleep 1.5; x=$(dumpn)
check "Show all groups shows them" 'echo "$x" | grep -q "place:Elsewhere"'
sh_ input swipe 500 500 500 1900 300; sleep 1; sh_ input swipe 500 500 500 1900 300; sleep 1; sh_ input keyevent BACK; sleep 2
tap_desc "card:AAPL"; sleep 2.5; x=$(dumpn)
check "a stock: its price, chart, ranges and figures" 'echo "$x" | grep -q "text=\"351.38\"" && echo "$x" | grep -q "content-desc=\"chart:3\"" && echo "$x" | grep -q "content-desc=\"range:1Y\"" && echo "$x" | grep -q "text=\"Volume\""'
shot card_stock; sh_ input keyevent BACK; sleep 2
tap_desc "card:EUR - USD"; sleep 2.5; x=$(dumpn)
check "a rate: a chart and a converter" 'echo "$x" | grep -q "content-desc=\"chart:2\"" && echo "$x" | grep -q "1.00 EUR = 1.20 USD"'
shot card_fx; sh_ input keyevent BACK; sleep 2

# Move by themselves: off by default; on, the row drifts when left alone and is still while it is not
tap_desc "All cards"; sleep 1.5; tap_desc "cards:add"; sleep 2; x=$(dumpn)
check "Cards settings offer Move by themselves" 'echo "$x" | grep -q "content-desc=\"Move by themselves\""'
tap_desc "Move by themselves"; sleep 1
fixture '[{"key":"STOCK:A","kind":"STOCK","title":"AAA","value":"1"},{"key":"STOCK:B","kind":"STOCK","title":"BBB","value":"2"},{"key":"STOCK:C","kind":"STOCK","title":"CCC","value":"3"},{"key":"STOCK:D","kind":"STOCK","title":"DDD","value":"4"},{"key":"STOCK:E","kind":"STOCK","title":"EEE","value":"5"}]'
sh_ input keyevent BACK; sleep 1; news; tap_desc "Fewer cards"; sleep 1.5
row() { command adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('L'); print(hash(im.crop(($a1,$a2,$f3,$a4)).tobytes()) if 0 else __import__('zlib').crc32(im.crop(($a1,$a2,$f3,$a4)).tobytes()))"; }
r0=$(row); sleep 8; r1=$(row); sleep 1; r2=$(row)
check "left alone, the cards drift" '[ "$r0" != "$r1" ] && [ "$r1" != "$r2" ]'
shot cards_moving
news_x() { sh_ input swipe 540 1600 540 700 400; }
news_x; sleep 1.5; sh_ input swipe 540 700 540 1900 300; sleep 1.5; r3=$(row); sleep 1; r4=$(row)
check "and wait again after a scroll" '[ "$r3" = "$r4" ]'
# still again: the screen cannot be read while it moves
fixture '[{"key":"STOCK:A","kind":"STOCK","title":"AAA","value":"1"},{"key":"STOCK:B","kind":"STOCK","title":"BBB","value":"2"},{"key":"STOCK:C","kind":"STOCK","title":"CCC","value":"3"}]'; sleep 2
tap_desc "All cards"; sleep 1.5
tap_desc "cards:add"; sleep 2.5
check "the add tile opens Glance's settings ($(top_activity))" 'top_activity | grep -q "^$GL/.SettingsActivity"'
tap_text "Add a card"; sleep 1.5; y=$(dumpn)
for t in "Add a card" "Add a team" "Add a stock or index" "Add an exchange rate" "Add weather" "Add sunrise and sunset" "Full moon"; do check "Glance settings: $t" 'echo "$y" | grep -q "text=\"$t\""'; done
sh_ input keyevent BACK; sleep 1
fixture '[]'
glance_back
check "Glance did not crash" '! crashed $GL'
check "launcher did not crash" '! crashed $LAUNCHER'
pref_switch home News "$np" >/dev/null
home
