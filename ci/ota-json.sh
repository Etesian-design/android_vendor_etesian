#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
# Writes the over-the-air feed for one phone: <out dir>/<device>.json, in the form LineageOS's Updater reads (its API v2: a list
# of builds, newest first). The Updater on the phone asks for it at lineage.updater.uri (etesian.mk), offers the build when its
# datetime is newer than the phone's own (ro.build.date.utc), downloads the zip from the release and installs it (A/B, streamed
# by the ota_property_files offsets). The Updater also drops every build whose "type" is not the phone's ro.lineage.releasetype;
# the ROM is built without RELEASE_TYPE, so that is UNOFFICIAL (2026-12-01: "release" here hid every update). RELEASE_TYPE
# overrides it, as it does for the build.
#   ci/ota-json.sh <release zip> <version> <device> <tag> <out dir>
set -euo pipefail
ZIP="${1:?usage: ota-json.sh <zip> <version> <device> <tag> <out dir>}"; VERSION="${2:?}"; DEVICE="${3:?}"; TAG="${4:?}"; OUT="${5:?}"
REPO="${GITHUB_REPOSITORY:-Etesian-design/android_vendor_etesian}"
meta() { unzip -p "$ZIP" META-INF/com/android/metadata | sed -n "s/^$1=//p" | tr -d ' \r'; }
NAME="$(basename "$ZIP")"; TS="$(meta post-timestamp)"; PROPS="$(meta ota-property-files)"; SDK="$(meta post-sdk-level)"
PATCH="$(meta post-security-patch-level)"
[ -n "$TS" ] || { echo "$ZIP has no post-timestamp: not an OTA package" >&2; exit 1; }
mkdir -p "$OUT"
python3 - "$OUT/$DEVICE.json" <<PY
import json, sys
json.dump([{
    "datetime": int("$TS"), "type": "${RELEASE_TYPE:-UNOFFICIAL}", "version": "$VERSION",
    "files": [{"filename": "$NAME", "sha256": "$(sha256sum "$ZIP" | cut -d' ' -f1)", "size": $(stat -c %s "$ZIP"),
               "url": "https://github.com/$REPO/releases/download/$TAG/$NAME",
               "ota_property_files": "$PROPS", "os_sdk_level": int("${SDK:-0}" or 0), "os_patch_level": "$PATCH"}],
}], open(sys.argv[1], "w"), indent=1)
PY
echo "$OUT/$DEVICE.json"
