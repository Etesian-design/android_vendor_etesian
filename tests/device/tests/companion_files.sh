# Files and photos through Cloud Companion (2026-11-26, owner: step 5 of the Cloud Companion integration).
# While Files is switched on in the account settings, "Cloud Companion" is in Files and every file picker: your own files
# (written, created, renamed and deleted from the phone) and your other clouds' folders, read-only (here the fake Nextcloud's
# "CC Photos", as an Immich album would show). A file opens streamed from the server in ranges, so seeking does not download.
# A fresh test server (cc_start); the provider is driven with "content" as Files drives it, and Files shows it.
C=com.bompotis.etesian.companion
U=content://$C.files
T=$(date +%s)
docs() { sh_ "content query --uri $U/document/$1/children --projection document_id:_display_name:flags:_size"; }
enc() { python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"; }
readdoc() { adb exec-out "content read --uri $U/document/$(enc "$1")"; }
switch() { sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5; tap_text "$1"; sleep 1.5; sh_ input keyevent HOME; }
unlock
cc_start
check "paired" 'cc_pair'
cc_nextcloud
mkdir -p $CC_DIR/files/Notes
echo "hello $T" > $CC_DIR/files/Notes/hello.txt
# 3 MiB that differs everywhere: a read in 256 KiB ranges must put every piece in its place
python3 -c "import hashlib,sys; open(sys.argv[1],'wb').write(b''.join(hashlib.sha256(str(i).encode()).digest() for i in range(98304)))" $CC_DIR/files/Notes/big.bin
check "the server has the other cloud connected" 'cc_node rest GET "/phe/files?path=" | grep -q "Test Nextcloud"'
check "Files off: no Cloud Companion among Files' places" '! sh_ content query --uri $U/root | grep -q Row'
sh_ am start -W -n $C/.AccountActivity >/dev/null; sleep 1.5
check "the account offers Files" 'screen_has "text=\"Files\""'
sh_ input keyevent HOME
switch Files
check "Files on: Cloud Companion is a place in Files" 'until_ok "sh_ content query --uri $U/root | grep -q \"document_id=top\"" 10'
check "its top has your folder and the other cloud's" 'docs top | grep -q "_display_name=Notes" && docs top | grep -q "_display_name=Test Nextcloud"'
check "a file reads from the server" '[ "$(readdoc Notes/hello.txt)" = "hello $T" ]'
check "a large file reads whole and in order, in ranges" '[ "$(readdoc Notes/big.bin | md5sum)" = "$(md5sum < $CC_DIR/files/Notes/big.bin)" ]'
echo "changed $T" | adb exec-in "content write --uri $U/document/$(enc Notes/hello.txt)" 2>/dev/null || echo "changed $T" | command adb shell "content write --uri $U/document/$(enc Notes/hello.txt)"
check "written on the phone: the server has it" 'until_ok "[ \"\$(cat $CC_DIR/files/Notes/hello.txt)\" = \"changed $T\" ]" 15'
NC=$(docs top | grep "_display_name=Test Nextcloud" | sed 's/.*document_id=\([^,]*\),.*/\1/')
check "the other cloud's photos are listed" 'docs "$(enc "$NC/CC Photos")" | grep -q "_display_name=sea.png"'
check "and read-only (no write, rename or delete)" 'docs "$(enc "$NC/CC Photos")" | grep "sea.png" | grep -q "flags=0,"'
check "a photo from it opens" '[ "$(readdoc "$NC/CC Photos/sea.png" | head -c 4 | tail -c 3)" = "PNG" ]'
check "your own files can be changed" 'docs "$(enc Notes)" | grep "hello.txt" | grep -qv "flags=0,"'
# Files itself shows the place, its folders as folders
sh_ am start -W -a android.intent.action.VIEW -t vnd.android.document/root -d "$U/root/cloud" >/dev/null; sleep 3
check "Files opens Cloud Companion with its folders" 'until_ok "screen_has \"text=\\\"Notes\\\"\" && screen_has \"text=\\\"Test Nextcloud\\\"\"" 10'
look companion_files
sh_ input keyevent HOME
switch Files
check "Files off again: the place goes" 'until_ok "! sh_ content query --uri $U/root | grep -q Row" 10'
check "and its files can no longer be read" '[ "$(readdoc Notes/hello.txt 2>/dev/null)" != "changed $T" ]'
cc_signout
cc_stop
check "Companion did not crash" '! crashed $C'
check "Files did not crash" '! crashed com.android.documentsui && ! crashed com.google.android.documentsui'
