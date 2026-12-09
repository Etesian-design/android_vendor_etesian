# SPDX-License-Identifier: AGPL-3.0-only
# The Sony Xperia 1 (griffin), for ci/release.sh. Its device tree is github.com/memphisx/android_device_sony_griffin
# (device.xml); that tree's manifest/griffin.xml adds voidanix's kumano trees it builds on, and its patches/ the changes
# they need for lineage-24.0 (sm8150-common, vendor blobs). The kernel is github.com/memphisx/android_kernel_sony_sm8150.
LUNCH="lunch lineage_griffin-cp2a-userdebug"
MANIFEST=device.xml
PREPARE='
# The device tree'"'"'s own manifest, synced again when it changed (a first run, or a new dependency).
if ! cmp -s device/sony/griffin/manifest/griffin.xml .repo/local_manifests/griffin.xml; then
    cp device/sony/griffin/manifest/griffin.xml .repo/local_manifests/griffin.xml
    repo sync -d -c -j8 --no-tags --no-clone-bundle --optimized-fetch --force-sync
fi
device/sony/griffin/patches/apply.sh /src
'
