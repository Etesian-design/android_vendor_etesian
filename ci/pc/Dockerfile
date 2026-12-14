# SPDX-License-Identifier: AGPL-3.0-only
# The build environment for Etesian on LineageOS for PCs (github.com/mateusseiboth/android_device_pc_x86_64): its README
# builds on Fedora 45, with host tools the phone builds don't need: LLVM 22 for Mesa's mesa_clc/vtn_bindgen2 (Intel
# drivers, NVK), Rust with the Android targets plus bindgen and cbindgen (NVK), Fedora's grub2 with --sbat, sbsigntools,
# xorriso and mtools (the ISO). Separate from ci/builder so the phone releases never change with it.
FROM fedora:45
RUN dnf -y install --setopt=install_weak_deps=False \
      bc bison flex patch perl gawk gcc gcc-c++ glibc-devel glibc-static glibc-devel.i686 libstdc++-devel libstdc++-devel.i686 git git-lfs gnupg2 gperf ImageMagick \
      ncurses-compat-libs elfutils-libelf-devel lz4 openssl openssl-devel libxml2 python3 python3-pip rsync squashfs-tools \
      libxslt zip unzip zlib-ng-compat-devel zlib-ng-compat-devel.i686 fontconfig ccache curl which procps-ng diffutils findutils hostname \
      xz zstd cpio rpm kmod e2fsprogs dosfstools mtools xorriso grub2-tools grub2-tools-extra erofs-utils procps-ng grub2-efi-x64-modules grub2-pc-modules \
      sbsigntools \
      llvm22-devel clang22-devel libclc22-devel libclc22-spirv spirv-llvm-translator22-devel spirv-tools-devel \
      meson python3-pillow python3-jinja2 python3-pyyaml python3-ply ninja-build python3-mako python3-pyyaml python3-packaging glslang \
    && dnf -y upgrade --refresh zstd libzstd && [ "$(rpm -q --qf "%{VERSION}" zstd)" = "$(rpm -q --qf "%{VERSION}" libzstd)" ] \
    && dnf clean all \
    && curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o /usr/local/bin/repo && chmod +x /usr/local/bin/repo
ARG UID=1000
ARG GID=1000
RUN groupadd -g $GID b && useradd -m -u $UID -g $GID b
USER b
RUN curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal \
    && ~/.cargo/bin/rustup target add x86_64-linux-android i686-linux-android \
    && ~/.cargo/bin/cargo install --locked bindgen-cli cbindgen \
    && git config --global user.name builder && git config --global user.email builder@localhost && git config --global color.ui false
ENV PATH=/home/b/.cargo/bin:$PATH
WORKDIR /src
