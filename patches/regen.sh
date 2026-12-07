#!/bin/bash
# Write a project's Etesian patch from its source tree, new files included: patches/regen.sh <project> (e.g.
# packages_apps_SetupWizard). Projects with one patch only; then run patches/check.sh.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"; TOP="$(cd "$HERE/../../.." && pwd)"
proj=${1:?project, e.g. frameworks_base}; tree="$TOP/${proj//_//}"
n=$(ls "$HERE/$proj"/*.patch | wc -l); [ "$n" = 1 ] || { echo "$proj has $n patches: write them by hand" >&2; exit 1; }
git -C "$tree" add -N .
git -C "$tree" diff HEAD --binary > "$HERE/$proj"/*.patch
echo "wrote $(ls "$HERE/$proj"/*.patch) ($(grep -c '^diff --git' "$HERE/$proj"/*.patch) files)"
