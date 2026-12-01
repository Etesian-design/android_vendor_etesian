#!/bin/bash
# Installs an Etesian GitHub release on a phone over USB, without taps where the phone allows it.
#   tests/device/install-release.sh <version> <device> <adb serial> [--wipe]
#   e.g. tests/device/install-release.sh 0.42.0 guacamoleg e8a8a9a8 --wipe
# 1. downloads etesian-<version>-<device>.zip and its .sha256 from the release and checks them
# 2. takes boot.img out of the zip's payload and flashes it to both slots: Lineage Recovery lives in boot on A/B phones with no
#    recovery partition (the OnePlus 7 Pro), so the phone's recovery then trusts the release keys and sideloads without asking
# 3. --wipe: the phone needs a factory reset once when it moves between builds signed with different keys (a local test-keys
#    build to a release): Android will not start system apps whose signing key changed. The reset comes AFTER the sideload, from
#    recovery: a wipe before it leaves the old build booting into a fresh setup wizard if anything goes astray.
# 4. recovery, then sideload-auto-reboot and adb sideload, so it reboots into the new build by itself. A release recovery
#    refuses adb commands: then the script asks for Apply update, Apply from ADB on the phone and waits for it.
# After a wipe Android starts at the setup wizard with USB debugging off: enabling it and accepting the computer's key are taps.
set -euo pipefail
VERSION="${1:?usage: install-release.sh <version> <device> <adb serial> [--wipe]}"; DEVICE="${2:?}"; SERIAL="${3:?}"; WIPE="${4:-}"
REPO=Etesian-design/android_vendor_etesian; T="${TMPDIR:-/tmp}/etesian-install-$VERSION-$DEVICE"; mkdir -p "$T"
EX=~/android/lineage/out/host/linux-x86/bin/ota_extractor
# fastboot is often not on a non-interactive PATH: take it from PATH, the SDK or the Lineage build
FB=$(command -v fastboot || ls ~/Android/Sdk/platform-tools/fastboot ~/android/lineage/out/host/linux-x86/bin/fastboot 2>/dev/null | head -1)
[ -x "$FB" ] || { echo "no fastboot binary" >&2; exit 1; }
fastboot() { "$FB" "$@"; }
Z="etesian-$VERSION-$DEVICE.zip"; URL="https://github.com/$REPO/releases/download/v$VERSION"
[ -f "$T/$Z" ] || curl -fL --retry 3 -o "$T/$Z" "$URL/$Z"
curl -fsL -o "$T/$Z.sha256" "$URL/$Z.sha256"
(cd "$T" && sha256sum -c "$Z.sha256")
[ -f "$T/boot.img" ] || { (cd "$T" && unzip -o -q "$Z" payload.bin && "$EX" -payload payload.bin -output_dir . -partitions boot >/dev/null 2>&1 && rm -f payload.bin); }
[ "$(head -c 8 "$T/boot.img")" = "ANDROID!" ] || { echo "no boot image in $Z" >&2; exit 1; }
wait_state() { # adb state (device, recovery, sideload) or "fastboot"
  for _ in $(seq 150); do
    if [ "$1" = fastboot ]; then fastboot devices | grep -q "^$SERIAL\s" && return 0
    else adb devices | grep -q "^$SERIAL\s$1" && return 0; fi
    sleep 2
  done; echo "phone did not reach $1" >&2; return 1; }
fastboot devices | grep -q "^$SERIAL\s" || adb -s "$SERIAL" reboot bootloader; wait_state fastboot   # it may already be there
fastboot -s "$SERIAL" flash boot_a "$T/boot.img"; fastboot -s "$SERIAL" flash boot_b "$T/boot.img"
fastboot -s "$SERIAL" reboot recovery
# a release recovery shows up as "device" and refuses adb commands (reboot sideload-auto-reboot answers "closed"); a test-keys
# one answers as "recovery" and obeys. When it refuses, sideload has to be opened on the phone: Apply update, Apply from ADB.
wait_state recovery || wait_state device
if ! adb -s "$SERIAL" reboot sideload-auto-reboot 2>/dev/null || ! wait_state sideload; then
  echo "recovery refused adb: on the phone tap Apply update, then Apply from ADB (waiting 30 min)" >&2
  for _ in $(seq 6); do wait_state sideload 2>/dev/null && break; done
  wait_state sideload
fi
adb -s "$SERIAL" sideload "$T/$Z" || true      # adb reports an error at the end of a successful sideload on some recoveries
if [ "$WIPE" = --wipe ]; then
  echo "installed $Z. On the phone: Factory reset, Format data / factory reset, then Reboot system now"
else echo "installed $Z: the phone reboots into it by itself"; fi
