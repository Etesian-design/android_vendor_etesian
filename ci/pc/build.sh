#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
# Etesian on LineageOS for PCs (github.com/mateusseiboth/android_device_pc_x86_64), built by hand on the build machine: a
# live ISO with test keys, for trying in a virtual machine or from a USB stick. Not a release (yet).
#
#   ci/pc/build.sh [OUT_DIR]       (default ~/ci/pc/out)
#   PC_QUICK=1 ci/pc/build.sh      a rebuild after a full one: no sync, kernel, firmware or installclean again; the
#                                  tree is still reset and patched afresh, so Etesian's changes all go in
#
# The tree lives in the Docker volume pc-src (about 300 GB, on the big disk), ccache in pc-ccache, the Secure Boot key pair
# the kernel and GRUB are signed with in pc-keys. The image is ci/pc/Dockerfile (Fedora 45, as the PC tree's README builds).
# Left out for now: Chromium (needs the PC tree's signing certificate; Jelly is the browser without it) and the X11 bundle
# (built with podman). The PC tree's forks of frameworks/base and SetupWizard moved under two of our patches: their PC
# versions are ci/pc/patches/ (ETESIAN_PATCH_VARIANT=pc).
set -euo pipefail
ETESIAN="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$HOME/ci/pc/out}"
mkdir -p "$OUT"

# One build at a time on this machine, CI's included (two at once ran it out of memory).
[ -z "$(pgrep -x Runner.Worker)" ] || { echo "the CI runner is running a job" >&2; exit 1; }
[ -z "$(docker ps -q --filter ancestor=etesian-rom-builder --filter ancestor=etesian-builder --filter ancestor=etesian-pc-builder)" ] ||
    { echo "another ROM build is running on this machine" >&2; exit 1; }
if [ "$(docker inspect -f '{{.State.Running}}' etesian-vm 2>/dev/null)" = true ]; then
    docker stop -t 120 etesian-vm >/dev/null && trap 'docker start etesian-vm >/dev/null' EXIT
fi
docker image inspect etesian-pc-builder >/dev/null 2>&1 || docker build -t etesian-pc-builder -f "$ETESIAN/ci/pc/Dockerfile" "$ETESIAN/ci/pc"

docker run --rm -i --name etesian-pc-build \
    -e USE_CCACHE=1 -e CCACHE_EXEC=/usr/bin/ccache -e CCACHE_DIR=/ccache -e PC_SECUREBOOT_KEYS=/pckeys -e PC_QUICK="${PC_QUICK:-}" \
    -v pc-src:/src -v pc-ccache:/ccache -v pc-keys:/pckeys -v "$ETESIAN:/etesian:ro" -v /lib/firmware:/lib/firmware:ro \
    -v "$OUT:/out" etesian-pc-builder bash -eo pipefail -c '
cd /src
ccache -M 60G >/dev/null
# Every build patches a clean tree; a quick one skips the sync (no network, the sources as the last full build left them).
repo forall -c "git am --abort 2>/dev/null; git reset -q --hard && git clean -fdq -e /subprojects" || true
if [ -z "$PC_QUICK" ]; then
    cp /etesian/manifest/etesian.xml .repo/local_manifests/etesian.xml
    repo sync -d -c -j8 --no-tags --no-clone-bundle --optimized-fetch --force-sync
else
    # Back to the manifest revisions from what is already fetched: the patch commits of the last build go.
    repo sync -l -d -j8
fi
# The PC tree'"'"'s patches for projects it does not fork. Its apply.sh finds patches already in a project by their subject in
# git log, which a shallow sync (--depth=1) does not have: here a patch is skipped when its change is already in the files.
for patch in $(cd device/pc/pc_x86_64/patches && find . -name "*.patch" | sort); do
    project=$(dirname "${patch#./}")
    if git -C "$project" apply --check -R "/src/device/pc/pc_x86_64/patches/${patch#./}" 2>/dev/null; then
        echo "$project: already has $(basename "$patch")"
    else
        git -C "$project" am -q --3way "/src/device/pc/pc_x86_64/patches/${patch#./}" || git -C "$project" apply "/src/device/pc/pc_x86_64/patches/${patch#./}"
        echo "$project: applied $(basename "$patch")"
    fi
done

# Etesian, as in a phone release: vendor/extra/product.mk brings etesian.mk into the product.
mkdir -p vendor/extra && echo "\$(call inherit-product, vendor/etesian/etesian.mk)" > vendor/extra/product.mk
rsync -a -O --delete --exclude .git --exclude node_modules --exclude /n9-files --exclude /backups --exclude /notes --exclude /local --exclude /release \
    --exclude "/launcher/app/build" --filter "P /mail/EtesianMail.apk" --filter "P /mail/Android.bp" /etesian/ vendor/etesian/
ETESIAN_PATCH_VARIANT=pc bash vendor/etesian/patches/apply.sh

# The PC tree'"'"'s host steps (its README, "Building everything in one command"). A quick rebuild keeps the last ones.
if [ -z "$PC_QUICK" ]; then
    [ -f /pckeys/pc-secureboot.key ] || device/pc/pc_x86_64/secureboot/make_keys.sh
    device/pc/pc_x86_64/secureboot/fetch_shim.sh
    device/pc/pc_x86_64/kernel/stage_firmware.sh
    device/pc/pc_x86_64/kernel/build_kernel.sh
    device/pc/pc_x86_64/a11y/fetch_a11y.sh || echo "a11y apps not fetched: the build goes on without them"
fi
# Mesa 26'"'"'s Intel drivers and NVK precompile their shaders with host tools built from the same Mesa (LLVM 22).
if [ ! -x prebuilts/mesa-build-deps/mesa_clc ] || [ ! -x prebuilts/mesa-build-deps/vtn_bindgen2 ]; then
    rm -rf /tmp/mesa-host
    meson setup /tmp/mesa-host external/mesa3d -Dmesa-clc=enabled -Dinstall-mesa-clc=true -Dprecomp-compiler=enabled \
        -Dinstall-precomp-compiler=true -Dgallium-drivers= -Dvulkan-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled \
        -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dllvm=enabled -Dshared-llvm=enabled -Dbuildtype=release | tail -20
    ninja -C /tmp/mesa-host src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2
    mkdir -p prebuilts/mesa-build-deps
    cp /tmp/mesa-host/src/compiler/clc/mesa_clc /tmp/mesa-host/src/compiler/spirv/vtn_bindgen2 prebuilts/mesa-build-deps/
fi

# vendor/partner_gms checks the microG and F-Droid downloads with apksigner, which needs a java on the PATH: the one in the tree.
export PATH=/src/prebuilts/jdk/jdk21/linux-x86/bin:$PATH
source build/envsetup.sh >/dev/null
lunch lineage_pc_x86_64-cp2a-userdebug >/dev/null
[ -n "$PC_QUICK" ] || m installclean >/dev/null
GOGC=50 m -j$(nproc) systemimage
python3 device/pc/pc_x86_64/iso/build_iso.py --system out/target/product/pc_x86_64/system.img out/etesian-pc.iso
cp out/etesian-pc.iso /out/  # build_iso.py hard-links system.img, so it works beside it
ls -l /out/etesian-pc.iso
'
