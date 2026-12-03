# Owner 2026-12-03: Glance's settings were Android preference screens, the Cards section was not user friendly, and
# Google News sat on the front page while the other sources hid a page down. Now: Etesian pages in groups (On the News
# screen: Cards, News sources, Reading; Search), stock and rate pickers with popular picks that tick on and off, and
# every news source in one place, on its own page of the same kind. Cards come from Glance's shell-only fixture, so
# following a pick never asks the web; everything ticked on is ticked off again.
unlock
GL=com.bompotis.etesian.glance
dumpn() { sh_ uiautomator dump /sdcard/u.xml >/dev/null 2>&1; sh_ cat /sdcard/u.xml; }
has() { echo "$y" | grep -q "$1"; }
fixture() { sh_ "content call --uri content://$GL --method cards_fixture --arg '$1'" >/dev/null; }
news() { home; for _ in 1 2 3 4 5 6 7; do [ "$(home_pane)" = news ] && break; sh_ input swipe 100 1700 1000 1700 300; sleep 1.2; done; sleep 1.5; }
glance_aside
np=$(pref_switch home News 1)
fixture '[{"key":"STOCK:TEST","kind":"STOCK","title":"TEST","value":"1.00","detail":"0.00 (0.00%)","trend":0}]'
news; tap_desc "cards:add"; sleep 2.5
y=$(dumpn)
check "the add tile opens Glance's Cards page ($(top_activity))" 'top_activity | grep -q "^$GL/.SettingsActivity" && has "content-desc=\"page:Cards\""'
check "an Etesian page: no Android action bar" '! has "resource-id=\"[^\"]*:id/action_bar\""'
check "the list keeps its room: one adder" 'has "text=\"Add a card\"" && ! has "text=\"Add a team\""'
tap_text "Add a card"; sleep 1.5; y=$(dumpn)
for t in "Add a team" "Add a stock or index" "Add an exchange rate"; do check "Cards: $t" 'has "text=\"$t\""'; done
shot glance_settings_cards

tap_text "Add a stock or index"; sleep 1.5; y=$(dumpn)
check "stocks: a search field" 'has "content-desc=\"field:Search by name or symbol\""'
check "stocks: popular indices before anything is typed" 'has "text=\"Indices\"" && has "text=\"S&amp;P 500\""'
shot glance_settings_stocks
pick=""; for n in 'FTSE 100' DAX 'CAC 40'; do has "content-desc=\"off:$n\"" && { pick=$n; break; }; done
tap_desc "off:$pick"; sleep 1; y=$(dumpn)
check "a tap follows it: ticked ($pick)" '[ -n "$pick" ] && has "content-desc=\"on:$pick\""'
sh_ input keyevent BACK; sleep 1.5; y=$(dumpn)
sh_ input keyevent BACK; sleep 1.5; y=$(dumpn)
check "back on Cards, it is listed with its buttons" 'has "content-desc=\"Remove $pick\""'

tap_text "Add a card"; sleep 1.5; tap_text "Add an exchange rate"; sleep 1.5; y=$(dumpn)
check "rates: popular pairs and any two currencies" 'has "text=\"Popular\"" && has "text=\"Any two currencies\"" && has "content-desc=\"From\""'
pair=$(echo "$y" | grep -o 'content-desc="off:[A-Z]\{3\} → [A-Z]\{3\}"' | head -1 | sed 's/content-desc="off://;s/"$//')
tap_desc "off:$pair"; sleep 1; y=$(dumpn)
check "a pair ticks on ($pair)" '[ -n "$pair" ] && has "content-desc=\"on:$pair\""'
tap_desc "From"; sleep 1; y=$(dumpn)
check "From opens the N9 selection sheet, with names" 'has "content-desc=\"Selection sheet\"" && has "text=\"Euro\""'
sh_ input keyevent BACK; sleep 1; shot glance_settings_fx
sh_ input keyevent BACK; sleep 1.5; sh_ input keyevent BACK; sleep 1.5
y=$(dumpn)
check "the pair is on Cards too" 'has "content-desc=\"Remove $pair\""'
tap_desc "Move $pair up"; sleep 1; y=$(dumpn)
first=$(echo "$y" | grep -o 'content-desc="Remove [^"]*"' | head -1)
check "Move up puts it first" '[ "$first" = "content-desc=\"Remove $pair\"" ]'
tap_desc "Remove $pair"; sleep 1; tap_desc "Remove $pick"; sleep 1; y=$(dumpn)
check "Remove takes them off" '! has "content-desc=\"Remove $pair\"" && ! has "content-desc=\"Remove $pick\""'

sh_ input keyevent BACK; sleep 1.5; y=$(dumpn)
check "Back goes to the Glance page" 'has "content-desc=\"page:Glance\""'
check "grouped: On the News screen, and Search" 'has "text=\"On the News screen\"" && has "text=\"Search\""'
check "no news source on the front page (Google's included)" '! has "text=\"Google News\"" && has "text=\"News sources\""'
shot glance_settings_main
tap_text "News sources"; sleep 1.5; y=$(dumpn)
for t in "Google News" "Yahoo News" "Etesian Feeds" "Web feeds"; do check "News sources: $t, a row of its own" 'has "content-desc=\"$t\""'; done
# every source has a priority, the same three levels (glance_back restores it)
tap_desc "Google News"; sleep 1.5; y=$(dumpn)
check "a source's page sets its priority" 'has "content-desc=\"range:High\"" && has "content-desc=\"range:Normal\"" && has "content-desc=\"range:Low\""'
tap_desc "range:Low"; sleep 1.5; sh_ input keyevent BACK; sleep 1.5; y=$(dumpn)
check "and the list of sources shows it" 'has "Low priority"'
tap_desc "Google News"; sleep 1.5; tap_desc "range:Normal"; sleep 1.5; sh_ input keyevent BACK; sleep 1.5; y=$(dumpn)
check "Normal is the default: nothing said" '! has "Low priority"'
shot glance_settings_sources
tap_desc "Google News"; sleep 1.5; y=$(dumpn)
check "Google News: its own page, a switch and the topics" 'has "content-desc=\"Use Google News\"" && has "text=\"Topics\""'
sh_ input keyevent BACK; sleep 1; tap_desc "Yahoo News"; sleep 1.5; y=$(dumpn)
check "Yahoo News: the same kind of page" 'has "content-desc=\"Use Yahoo News\""'
sh_ input keyevent BACK; sleep 1; sh_ input keyevent BACK; sleep 1.5
y=$(dumpn); check "two Backs: only the Glance page is drawn" 'has "page:Glance" && ! has "page:News sources" && ! has "page:Yahoo News"'
tap_desc "Search engine"; sleep 1; y=$(dumpn)
check "Search engine picks in the N9 selection sheet" 'has "content-desc=\"Selection sheet\"" && has "content-desc=\"sheet:DuckDuckGo\""'
sh_ input keyevent BACK; sleep 1; sh_ input keyevent BACK; sleep 1.5
check "Back from the Glance page leaves settings" '! top_activity | grep -q "$GL/.SettingsActivity"'

fixture '[]'
glance_back
check "Glance did not crash" '! crashed $GL'
pref_switch home News "$np" >/dev/null
home
