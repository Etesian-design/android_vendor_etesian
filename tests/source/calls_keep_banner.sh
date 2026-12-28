#!/bin/bash
# A call must be answerable over an open app: what has a full screen intent (calls, alarms) keeps Android's own banner
# and its buttons, whatever style is chosen under "Over apps". (Up to v0.13.0 a call was one line of text for 5 s.)
cd "$(dirname "$0")/../.." || exit 1
P=patches/frameworks_base/0001-SystemUI-Etesian-gestures.patch
if grep -B4 'EtesianBubble.enabled(app)) {' "$P" | grep -q '^+.*fullScreenIntent == null &&'; then echo "ok  calls keep their banner and buttons"
else echo "FAIL  a call would become a line of text with no way to answer it"; exit 1; fi
