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
np=$(pref_switch home News 1)
fixture '[{"key":"TEAM:435","kind":"TEAM","title":"Olympiacos","value":"2 – 1","detail":"FT · PAOK","trend":1},{"key":"STOCK:AAPL","kind":"STOCK","title":"AAPL","value":"351.38","detail":"−1.20 (−0.34%)","trend":-1},{"key":"FX:EUR/USD","kind":"FX","title":"EUR → USD","value":"1.0856","detail":"+0.12% · ECB","trend":0,"live":false}]'
news
x=$(dumpn)
check "the cards sit under the search bar" 'echo "$x" | grep -q "content-desc=\"news:cards\""'
for t in "Olympiacos" "AAPL" "EUR → USD"; do check "a card: $t" 'echo "$x" | grep -q "content-desc=\"card:$t\""'; done
check "the score and the price show" 'echo "$x" | grep -q "text=\"2 – 1\"" && echo "$x" | grep -q "text=\"351.38\""'
b() { echo "$x" | grep -o "content-desc=\"card:$1\"[^>]*bounds=\"[^\"]*\"" | grep -o 'bounds=.*' | tr -cs '0-9' ' '; }
read -r a1 a2 a3 a4 <<<"$(b Olympiacos)"; read -r s1 s2 s3 s4 <<<"$(b AAPL)"; read -r f1 f2 f3 f4 <<<"$(b 'EUR → USD')"
check "two to a row" '[ "$a2" = "$s2" ] && [ "$f2" -gt "$a4" ] && [ "$s1" -gt "$a3" ]'
col() { adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('RGB'); x0,y0,x1,y1=$1,$2,$3,$4
g=r=0
for y in range(y0+(y1-y0)*2//3,y1,2):
  for x in range(x0,x1,2):
    p=im.getpixel((x,y)); g+= p[1]>150 and p[0]<140; r+= p[0]>200 and p[1]<120
print(g,r)"; }
read -r ag ar <<<"$(col $a1 $a2 $a3 $a4)"; read -r sg sr <<<"$(col $s1 $s2 $s3 $s4)"
echo "       won card green/red px: $ag/$ar, falling stock: $sg/$sr"
check "a win is green, a fall is red" '[ "$ag" -gt 20 ] && [ "$ar" -lt 5 ] && [ "$sr" -gt 20 ] && [ "$sg" -lt 5 ]'
shot news_cards
tap_desc "cards:add"; sleep 2.5
check "the add tile opens Glance's settings ($(top_activity))" 'top_activity | grep -q "^$GL/.SettingsActivity"'
y=$(dumpn); sh_ input swipe 540 1700 540 900 300; sleep 1; y="$y$(dumpn)"
for t in "Cards" "Add a team" "Add a stock or index" "Add an exchange rate"; do check "Glance settings: $t" 'echo "$y" | grep -q "text=\"$t\""'; done
sh_ input keyevent BACK; sleep 1
fixture '[]'
check "Glance did not crash" '! crashed $GL'
check "launcher did not crash" '! crashed $LAUNCHER'
pref_switch home News "$np" >/dev/null
home
