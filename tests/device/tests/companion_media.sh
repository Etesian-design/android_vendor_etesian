# Music sent to the phone through Cloud Companion (2026-11-26, owner: step 5, media control).
# With "Play music sent to it" on, "Play on" this phone in another device's Music plays here at once, streamed from Cloud
# Companion, as any player (media session: notification, lock screen, headset); the sending device pauses, resumes, skips
# and stops it. Off: it is not played here (the server keeps it for later, as for a device that is away).
# A fresh test server (cc_start); the admin device (phecloud-node) is the other device. Two short tones are the songs.
C=com.bompotis.etesian.companion
T=$(date +%s)
# the last switch of the page sits under the toolbar until the page is scrolled up
switch() { sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5; sh_ input swipe 540 1500 540 400 300; sleep 1; tap_text "$1"; sleep 1.5; sh_ input keyevent HOME; }
# what Cloud Companion's player session says ("state=PlaybackState {state=PLAYING(3), ...", "metadata: ... description=Title, ...")
ms() { sh_ dumpsys media_session | sed -n '/^    CloudCompanion /,/queueTitle=/p'; }
playing() { ms | grep -q "state=PlaybackState {state=PLAYING"; }
paused() { ms | grep -q "state=PlaybackState {state=PAUSED"; }
titled() { ms | grep -q "description=$1"; }
control() { cc_node rest POST /phe/music/control "{\"device\":\"$PHONE\",\"op\":\"$1\"}" >/dev/null; }
unlock
cc_start
check "paired" 'cc_pair'
mkdir -p $CC_DIR/files/Music
for n in A B; do python3 -c "
import math, struct, sys, wave
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000)
w.writeframes(b''.join(struct.pack('<h', int(800 * math.sin(2 * math.pi * float(sys.argv[2]) * i / 8000))) for i in range(8000 * 20)))
" "$CC_DIR/files/Music/Tone $n $T.wav" $([ $n = A ] && echo 440 || echo 660); done
PHONE=$(cc_phone)
SONGS="[\"Music/Tone A $T.wav\",\"Music/Tone B $T.wav\"]"
check "switched off: music sent here is not played (kept for later)" '! cc_node rest POST /phe/music/cast "{\"device\":\"$PHONE\",\"paths\":$SONGS,\"index\":0}" | grep -q "\"live\":true"'
sleep 3
check "and nothing plays" '! playing'
switch "Play music sent to it"
check "switched on: the phone lets music be played on it" 'until_ok "cc_node nodes | grep -q \"media.play\"" 10'
check "music sent from another device reaches it at once" 'cc_node rest POST /phe/music/cast "{\"device\":\"$PHONE\",\"paths\":$SONGS,\"index\":0}" | grep -q "\"live\":true"'
check "and plays here, the first song" 'until_ok "playing && titled \"Tone A $T\"" 20'
check "shown as music playing, with its title" 'until_ok "sh_ dumpsys notification --noredact | grep -A30 \"pkg=$C\" | grep -q \"Tone A $T\"" 10'
# as the phone shows it: the status menu's music block (Android's own shade is never shown on Etesian)
sh_ am start -n $LAUNCHER/.StatusMenuActivity >/dev/null; sleep 2
check "the status menu shows it playing" 'until_ok "screen_has \"Tone A $T\"" 5'
look companion_media
sh_ input keyevent BACK; sleep 1
control pause
check "paused from the other device" 'until_ok paused 10'
control resume
check "resumed" 'until_ok playing 10'
control next
check "skipped to the next song" 'until_ok "playing && titled \"Tone B $T\"" 20'
control prev
check "and back" 'until_ok "playing && titled \"Tone A $T\"" 20'
sh_ input keyevent MEDIA_PAUSE; sleep 1
check "the phone's own media keys work too" 'until_ok paused 10'
sh_ input keyevent MEDIA_PLAY
check "play again" 'until_ok playing 10'
control stop
check "stopped from the other device: the player goes" 'until_ok "! playing && ! sh_ dumpsys notification --noredact | grep -A30 \"pkg=$C\" | grep -q \"Tone A $T\"" 10'
cc_node rest POST /phe/music/cast "{\"device\":\"$PHONE\",\"paths\":$SONGS,\"index\":1}" >/dev/null
check "sent again" 'until_ok "playing && titled \"Tone B $T\"" 20'
switch "Play music sent to it"
check "switched off while playing: it stops" 'until_ok "! playing" 10'
check "and it can no longer be controlled" '! cc_node rest POST /phe/music/control "{\"device\":\"$PHONE\",\"op\":\"resume\"}" 2>/dev/null'
cc_signout
cc_stop
check "Companion did not crash" '! crashed $C'
