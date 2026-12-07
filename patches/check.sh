#!/bin/bash
# Do Etesian's patches apply to upstream as it is now (the code a release's repo sync gets)? Each project's patches
# are applied in order to a throwaway index: no checkout is touched. Exit 1, naming the patch, when one doesn't apply.
# Upstream is kept as shallow blobless clones (only the patched files' contents are fetched) in ~/.cache, or the
# folder given with --cache; they are fetched again when over an hour old (--fresh: always). The source tree is not used.
# Used by the pre-commit hook, the Patches workflow (each push and daily) and, through apply.sh, the release build.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/etesian-patch-check"; FORCE=""
while [ $# -gt 0 ]; do case "$1" in --cache) CACHE="$2"; shift;; --fresh) FORCE=1;; esac; shift; done
mkdir -p "$CACHE"
BRANCH=lineage-24.0
AOSP_TAG=android-17.0.0_r1        # projects LineageOS takes from AOSP unchanged (the manifest's aosp remote)
declare -A AOSP=([frameworks_opt_chips]=platform/frameworks/opt/chips)
# LineageOS repos not named android_<folder with _> (the manifest's names; a new patched project may need a line here)
declare -A LINEAGE=([build_make]=android_build)
export GIT_TERMINAL_PROMPT=0       # a wrong name fails at once instead of waiting for a login

failed=0
for dir in "$HERE"/*/; do
    proj=$(basename "$dir"); [ "$proj" = tools ] && continue
    ls "$dir"*.patch >/dev/null 2>&1 || continue
    path=${proj//_//}
    if [ -n "${AOSP[$proj]:-}" ]; then url=https://android.googlesource.com/${AOSP[$proj]}; ref=refs/tags/$AOSP_TAG
    else url=https://github.com/LineageOS/${LINEAGE[$proj]:-android_$proj}; ref=refs/heads/$BRANCH; fi
    repo="$CACHE/$proj.git"
    git_() { git -C "$repo" "$@"; }
    [ -d "$repo" ] || git init -q --bare "$repo"
    stamp="$repo/etesian-fetched"
    if [ -n "$FORCE" ] || [ -z "$(find "$stamp" -mmin -60 2>/dev/null)" ]; then
        git_ fetch -q --no-tags --depth=1 --filter=blob:none "$url" "+$ref:refs/etesian/upstream" \
            || { echo "can't fetch $path from $url" >&2; failed=1; continue; }
        touch "$stamp"
    fi
    idx=$(mktemp)
    GIT_INDEX_FILE=$idx git_ read-tree refs/etesian/upstream
    for p in "$dir"*.patch; do
        if ! out=$(GIT_INDEX_FILE=$idx git_ apply --cached "$p" 2>&1); then
            echo "DOES NOT APPLY: patches/$proj/$(basename "$p") on upstream $path" >&2
            echo "$out" | head -5 >&2
            failed=1; break
        fi
    done
    rm -f "$idx"
done
# A new file in a project's source tree that none of its patches carries would be lost by the release (2026-12-07: a
# regenerated SetupWizard patch dropped its logo and animations; it still applied, but didn't build). Regenerate with
# patches/regen.sh, which includes new files. Skipped where there is no source tree (CI).
TOP="$(cd "$HERE/../../.." && pwd)"
for dir in "$HERE"/*/; do
    proj=$(basename "$dir"); [ "$proj" = tools ] && continue
    ls "$dir"*.patch >/dev/null 2>&1 || continue
    tree="$TOP/${proj//_//}"; [ -d "$tree/.git" ] || [ -f "$tree/.git" ] || continue
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        grep -qF "diff --git a/$f b/$f" "$dir"*.patch || {
            echo "NOT IN A PATCH: ${proj//_//}/$f is new in the source tree (patches/regen.sh $proj)" >&2; failed=1; }
    done < <(git -C "$tree" ls-files --others --exclude-standard 2>/dev/null; \
             git -C "$tree" diff --name-only --diff-filter=A HEAD 2>/dev/null)
done

[ $failed = 0 ] && echo "every patch applies to upstream $BRANCH"
exit $failed
