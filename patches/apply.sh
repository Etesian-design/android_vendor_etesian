#!/bin/bash
# Re-applies Etesian's changes to upstream LineageOS projects (after a repo sync).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"        # absolute: git -C below changes directory
TOP="$(cd "$HERE/../../.." && pwd)"
# A build on another platform's forks (ETESIAN_PATCH_VARIANT=pc: LineageOS for PCs) uses ci/<variant>/patches/<project>/X.patch
# in place of patches/<project>/X.patch where the fork moved under it; every other patch is the same. A variant patch with no
# counterpart here (the desktop's window title bars, say) is that platform's own and is applied after the shared ones.
VARIANT_DIR="${ETESIAN_PATCH_VARIANT:+$HERE/../ci/$ETESIAN_PATCH_VARIANT/patches}"
apply_one() {   # project dir name, patch file
    local proj=$1 p=$2 path="$TOP/${1//_//}"   # packages_apps_Dialer -> packages/apps/Dialer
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
}
for dir in "$HERE"/*/; do
    proj=$(basename "$dir")                 # e.g. packages_apps_Dialer
    [ "$proj" = tools ] && continue        # the scripts that make some of the patches
    for p in "$dir"*.patch; do
        v="$VARIANT_DIR/$proj/$(basename "$p")"
        [ -n "$VARIANT_DIR" ] && [ -f "$v" ] && p="$v"
        apply_one "$proj" "$p"
    done
done
if [ -n "$VARIANT_DIR" ]; then
    for v in "$VARIANT_DIR"/*/*.patch; do
        [ -f "$v" ] || continue
        proj=$(basename "$(dirname "$v")")
        [ -f "$HERE/$proj/$(basename "$v")" ] || apply_one "$proj" "$v"
    done
fi
[ -z "$failed" ] || { echo "some patches did not apply" >&2; exit 1; }
