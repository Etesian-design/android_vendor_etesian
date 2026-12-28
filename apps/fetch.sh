#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
# Downloads the released Etesian apps that the ROM carries as they are (apps.lock: pinned version and checksum), so that
# the Store can update them on the phone: they have the Etesian app key's signature, not the ROM's.
#   apps/fetch.sh            what apps.lock names; a file that is here already and right is kept
#   apps/fetch.sh --latest   the newest releases: writes apps.lock again, to look at and commit
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; LOCK="$HERE/apps.lock"
KEY=453e811790839e7d4f2dfbc17b645ebfe186e1ac2a8c8c9aff5659b2b601ee30   # CN=Etesian, SHA-256 of the certificate
right() { echo "$2  $1" | sha256sum -c --status 2>/dev/null; }
get() { curl -fsSL --retry 3 --max-time 600 -o "$1" "https://github.com/$2/releases/download/$3/$4"; }

if [ "${1:-}" = --latest ]; then
    new=$(mktemp); trap 'rm -f "$new" "$HERE"/*.part' EXIT
    while IFS= read -r line; do
        case "$line" in ''|'#'*) echo "$line" >> "$new"; continue;; esac
        read -r file repo tag asset sum <<< "$line"
        now=$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://github.com/$repo/releases/latest"); now=${now##*/}
        if [ "$now" != "$tag" ] || [ "$sum" = "?" ]; then
            asset=${asset/"${tag#v}"/"${now#v}"}
            get "$HERE/$file.part" "$repo" "$now" "$asset"
            sum=$(sha256sum "$HERE/$file.part" | cut -d' ' -f1); mv "$HERE/$file.part" "$HERE/$file"
            echo "$file: $tag -> $now"
        fi
        echo "$file $repo $now $asset $sum" >> "$new"
    done < "$LOCK"
    cat "$new" > "$LOCK"
fi

while read -r file repo tag asset sum; do
    case "$file" in ''|'#'*) continue;; esac
    right "$HERE/$file" "$sum" && continue
    get "$HERE/$file.part" "$repo" "$tag" "$asset"
    right "$HERE/$file.part" "$sum" || { echo "$file: not the file that apps.lock names" >&2; rm -f "$HERE/$file.part"; exit 1; }
    mv "$HERE/$file.part" "$HERE/$file"
done < "$LOCK"

# The signature, where the tool is there (the checksum above holds everywhere)
signer=$(command -v apksigner || ls "${ANDROID_HOME:-$HOME/Android/Sdk}"/build-tools/*/apksigner 2>/dev/null | tail -1 || true)
if [ -n "$signer" ]; then
    for f in "$HERE"/*.apk; do
        "$signer" verify --print-certs "$f" | grep -q "certificate SHA-256 digest: $KEY" || { echo "$(basename "$f"): not signed with the Etesian app key" >&2; exit 1; }
    done
fi
echo "$(grep -c '^Etesian' "$LOCK") released apps ready"
