# Messages from other networks in Messaging (2026-11-26, owner: one app for every messaging service, as on the N9).
# Through Cloud Companion only, and only with "Messages from other networks" switched on in the account settings. A fresh
# test server (cc_start) with an IRC account on Cloud Companion's fake IRC network, where "alice" writes (cc_irc).
#   - the conversation is a row of Messaging's list, "time | IRC" under it, and its message is notified;
#   - opened, it shows the message in the N9 bubbles and is read on Cloud Companion; a reply reaches alice;
#   - a message coming while it is open shows there and is not notified; read elsewhere clears the notification;
#   - written offline, a reply waits ("Sending…") and goes when the phone is back; switched off, chats leave the list.
C=com.bompotis.etesian.companion
M=com.bompotis.etesian.messaging
T=$(date +%s)
shown() { sh_ dumpsys notification --noredact | sed -n '/Notification List:/,/Snoozed/p' | grep -q "$1"; }
list() { sh_ am start -W -n $M/.ui.conversationlist.ConversationListActivity >/dev/null; sleep 1.5; }
unlock
cc_start
check "paired" 'cc_pair'
check "the fake IRC network is up, with an account on the server" 'cc_irc'
irc_say "before $T"
sleep 3
list
check "chat sync off: no chat in Messaging" '! screen_has "before $T"'
sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5
check "Messaging offers the switch for other networks" 'screen_has "text=\"Messages from other networks\""'
tap_text "Messages from other networks"; sleep 1
check "switched on: the phone syncs chat" 'until_ok "cc_node nodes | grep -q \"\\\"chat\\\"\"" 10'
irc_say "hello $T"
check "alice's message is notified" 'until_ok "shown \"hello $T\"" 30'
list
check "the conversation is a row in Messaging's list" 'until_ok "screen_has \"text=\\\"hello $T\\\"\"" 10 && screen_has "text=\"alice\""'
check "with its network under it, as on the N9 (time | IRC)" 'screen_has "| IRC\""'
check "still unread on Cloud Companion" '[ "$(cc_chat_unread)" -ge 1 ]'
look companion_chat_list
tap_text alice; sleep 2
check "opened: the chat screen shows her messages" 'screen_has "text=\"hello $T\"" && screen_has "text=\"before $T\""'
check "her picture beside what she wrote, as in Messaging's own conversations" 'screen_has "resource-id=\"com.bompotis.etesian.messaging:id/chat_icon_end\""'
check "the composer shows IRC's squircle (the green one is for texts)" 'screen_has "content-desc=\"IRC\" checkable"'
check "and Cloud Companion's squircle at the top right, level with her name" 'screen_has "content-desc=\"Through Cloud Companion\""'
check "and its title is her name" 'screen_has "resource-id=\"com.bompotis.etesian.messaging:id/conversation_title\"" && screen_has "text=\"alice\""'
check "read here: read on Cloud Companion" 'until_ok "[ \"\$(cc_chat_unread)\" = 0 ]" 15'
check "and the notification goes" 'until_ok "! shown \"hello $T\"" 10'
tap_desc "Write your message here" || tap_text "Write your message here"
sh_ input text "reply%s$T"; sleep 1
check "Send shows with the keyboard, and sends" 'ime_send'
check "the reply reaches alice on IRC" 'until_ok "irc_heard \"reply $T\"" 30'
bubble() { screen_has "text=\"$1\" resource-id=\"com.bompotis.etesian.messaging:id/message_text\""; }
check "and is in the conversation, sent (a bubble, not the text field)" 'until_ok "bubble \"reply $T\" && ! screen_has Sending" 15'
irc_say "while open $T"
check "a message while it is open shows at once" 'until_ok "bubble \"while open $T\"" 20'
check "and is not notified" '! shown "while open $T"'
check "nor left unread" 'until_ok "[ \"\$(cc_chat_unread)\" = 0 ]" 15'
look companion_chat_thread
# offline: the server goes away; the reply waits and goes when it is back (same database, as in companion_link)
kill "$(cat $CC_DIR/pid)"; sleep 2
tap_desc "Write your message here" || tap_text "Write your message here"
sh_ input text "offline%s$T"; sleep 1; ime_send; sleep 2
check "written offline: shown as sending" 'bubble "offline $T" && screen_has "Sending"'
check "and nothing reaches alice yet" '! irc_heard "offline $T"'
cc_serve
check "back online: it reaches alice" 'until_ok "irc_heard \"offline $T\"" 60'
check "and is sent in the conversation" 'until_ok "! screen_has \"Sending\"" 20'
sh_ input keyevent BACK; sh_ input keyevent BACK; sleep 1
# read on another device: the phone's notification goes
sh_ input keyevent HOME; sleep 1
irc_say "elsewhere $T"
check "a new message away from the chat is notified" 'until_ok "shown \"elsewhere $T\"" 30'
conn=$(cc_node send '{"t":"chat","op":"list"}' -reply chatres -sync chat | python3 -c "import json,sys; print([c for c in json.load(sys.stdin)['convs'] if c['peer']=='alice'][0]['conn'])")
cc_node send "{\"t\":\"chat\",\"op\":\"read\",\"conn\":\"$conn\",\"peer\":\"alice\"}" -reply chatres -sync chat >/dev/null
check "read on another device: the notification goes" 'until_ok "! shown \"elsewhere $T\"" 20'
# switched off: chats leave the list
sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5
tap_text "Messages from other networks"; sleep 2
list
check "switched off: no chat in Messaging" 'until_ok "! screen_has \"text=\\\"alice\\\"\"" 10'
cc_signout
cc_stop
check "Messaging did not crash" '! crashed $M'
check "Companion did not crash" '! crashed $C'
