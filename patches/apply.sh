#!/bin/bash
# Re-applies Etesian's changes to upstream LineageOS projects (after a repo sync).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"        # absolute: git -C below changes directory
TOP="$(cd "$HERE/../../.." && pwd)"
# A build on another platform's forks (ETESIAN_PATCH_VARIANT=pc: LineageOS for PCs) uses ci/<variant>/patches/<project>/X.patch
# in place of patches/<project>/X.patch where the fork moved under it; every other patch is the same.
VARIANT_DIR="${ETESIAN_PATCH_VARIANT:+$HERE/../ci/$ETESIAN_PATCH_VARIANT/patches}"
for dir in "$HERE"/*/; do
    proj=$(basename "$dir")                 # e.g. packages_apps_Dialer
    [ "$proj" = tools ] && continue        # the scripts that make some of the patches
    path="$TOP/${proj//_//}"                # -> packages/apps/Dialer
    for p in "$dir"*.patch; do
        v="$VARIANT_DIR/$proj/$(basename "$p")"
        [ -n "$VARIANT_DIR" ] && [ -f "$v" ] && p="$v"
        if git -C "$path" apply --check "$p" 2>/dev/null; then
            git -C "$path" apply "$p" && echo "applied $(basename "$p") to ${proj//_//}"
        elif git -C "$path" apply --check -R "$p" 2>/dev/null; then
            echo "already applied: $(basename "$p") on ${proj//_//}"
        else
            # Upstream moved under the patch: stop, or the build ships without it (v0.9.0 lost the Updater's
            # Etesian branding this way, unnoticed).
            echo "CONFLICT: $(basename "$p") does not apply to ${proj//_//}" >&2
            git -C "$path" apply --check "$p" >&2 || true
            failed=1
        fi
    done
done
[ -z "$failed" ] || { echo "some patches did not apply" >&2; exit 1; }
