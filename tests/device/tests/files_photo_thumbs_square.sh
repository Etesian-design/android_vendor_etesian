# Owner 2026-12-02: a photo's preview in the file picker shows square and edge to edge, as in the Gallery: cutting the
# user's picture into a squircle changes their content. A solid red test photo is listed in the picker (grid) and its
# preview's red area must keep all four corners; file-type icons keep the squircle tile.
P=/sdcard/Pictures/etesian_square_test.png
python3 -c "from PIL import Image; Image.new('RGB',(600,600),(255,0,0)).save('/tmp/etesian_sq.png')"
adb push /tmp/etesian_sq.png $P >/dev/null; rm -f /tmp/etesian_sq.png
sh_ am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file://$P >/dev/null; sleep 4
sh_ am start -W -a android.intent.action.OPEN_DOCUMENT -c android.intent.category.OPENABLE -t image/png \
  --eu android.provider.extra.INITIAL_URI content://com.android.externalstorage.documents/document/primary%3APictures >/dev/null; sleep 6
corners=$(adb exec-out screencap -p | python3 -c "
import sys,io; from PIL import Image
im=Image.open(io.BytesIO(sys.stdin.buffer.read())).convert('RGB'); w,h=im.size; px=im.load()
red=lambda x,y: (lambda p: p[0]>200 and p[1]<60 and p[2]<60)(px[x,y])
pts=[(x,y) for y in range(0,h,2) for x in range(0,w,2) if red(x,y)]
if len(pts)<400: print('none'); sys.exit()
xs=[p[0] for p in pts]; ys=[p[1] for p in pts]; x0,x1,y0,y1=min(xs),max(xs),min(ys),max(ys)
print(sum(red(x,y) for x,y in ((x0+1,y0+1),(x1-1,y0+1),(x0+1,y1-1),(x1-1,y1-1))))")
echo "       red corners lit: $corners"
check "a photo's preview keeps its square corners" '[ "$corners" = 4 ]'
sh_ input keyevent BACK; sh_ rm -f $P
sh_ am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file://$P >/dev/null
check "files did not crash" '! crashed com.android.documentsui'
home
