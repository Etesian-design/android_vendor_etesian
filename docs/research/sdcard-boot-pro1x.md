# Booting another OS from microSD on the F(x)tec Pro1-X (and later the Xperia 1)

Web research, 2026-12-01. No device testing. Items marked **unverified** still need a check on the phone.

## Short answer

The Pro1-X cannot boot from SD the way a PinePhone does. The Allwinner boot ROM reads the SD card itself. Qualcomm's chain is fixed: PBL → XBL → ABL (LinuxLoader, a UEFI app), and ABL only loads Android `boot`/`recovery` images from internal storage.

There is a workable route, though. Unlock the bootloader. Then let ABL load **mainline U-Boot packed as an Android boot image**. U-Boot has SM6115 clock and pinctrl drivers, the Qualcomm SDHCI driver, and the upstream Pro1-X device tree. It can then read the microSD card and either:

- start a UEFI app (`\EFI\BOOT\BOOTAA64.EFI`), or
- copy a raw image into RAM and jump to it, the way Phorepoc's PinePhone `boot.cmd` already does.

You can try this first with `fastboot boot`, without flashing anything.

## 1. What Phorepoc OS is

- It is **not Linux**. It is an open-source phone/PC OS built from the 2010 Symbian source release, on **Symbian's EKA2 kernel**. It runs Symbian^3 apps and has its own store (Catalogue) — https://github.com/Phorepoc
- Ports today:
  - x86-64 (x32 ABI): https://github.com/Phorepoc/adaptation-x32
  - Allwinner A64: https://github.com/Phorepoc/adaptation-a64
  - PinePhone: https://github.com/Phorepoc/adaptation-pinephone
  - A generic arm64 layer, tested only on the QEMU `virt` board: https://github.com/Phorepoc/adaptation-arm64. It has a UEFI loader (`efi/BOOTAA64.EFI`), a bootstrap that drops EL2 → EL1, and support for GICv2/v3, PSCI and the arch timer.
- What it needs from a bootloader, based on the PinePhone port (`os/board/arm64/board.env`):
  - U-Boot's `boot.cmd` copies the raw "slot B" sectors from the card to `0x40200000` and **jumps there at EL2**.
  - A "golden" slot A is the fallback.
  - It uses **no device tree and no Linux boot.img**. It brings its own kernel and its own board-specific drivers (SD, panel, PMIC), with addresses hard-coded in board headers.
- So on Qualcomm it needs either a UEFI environment (its arm64 loader) or a bootloader that can `load` + `go`. Phorepoc would also have to write its own drivers for Qualcomm clocks, regulators, SDHCI and the rest. Display could start on the framebuffer ABL leaves running (see §2).

## 2. Pro1-X boot chain

- **Unlocking is official.** Run `fastboot flashing unlock` from bootloader mode (Vol Down + Power). It wipes the phone. Recovery is Vol Up + Power, and the device has its own `recovery` partition — https://wiki.lineageos.org/devices/pro1x/install/ (mirror: https://baddaemon.github.io/lineage_wiki/devices/pro1x/install)
- **ABL cannot boot from SD.** No source shows any SD boot path in Qualcomm ABL.
- **Mainline U-Boot (Caleb Connolly / Linaro, `qcom_defconfig` + `qcom-phone.config`):**
  - ABL loads it as an Android boot image: gzipped `u-boot-nodtb.bin` with the DTB appended, packed with `mkbootimg --pagesize 4096 --base 0x80000000` — https://docs.u-boot.org/en/latest/board/qualcomm/board.html
  - The phone guide tests with `fastboot boot u-boot.img` — https://docs.u-boot.org/en/latest/board/qualcomm/phones.html
  - The phone config adds a boot menu (hold power during boot, or after a failed boot), a USB serial console gadget, and fastboot.
  - U-Boot master contains `clock-sm6115.c` (with SDCC1/SDCC2 clocks), `pinctrl-sm6115.c`, `msm_sdhci.c` (`qcom,sdhci-msm-v5`), and the upstream `sm6115-fxtec-pro1x.dts` — https://github.com/u-boot/u-boot/tree/master/drivers/clk/qcom
  - That DTS enables `sdhc_2` (card-detect on GPIO 88), UFS, USB, and a `simple-framebuffer` at `0x5c000000`.
  - SM6115 support began with the QRB4210-RB2 board, chainloaded from ABL — https://lists.denx.de/pipermail/u-boot/2023-March/513139.html
- **Risk: SD in U-Boot on SM6115 may be flaky.** A U-Boot maintainer wrote in 2026 that "the sdcard issue also happens on SM6115", and did not know whether it was fixed. He suggested trying several card brands — https://lists.denx.de/pipermail/u-boot/2026-February/609738.html. **Unverified on the Pro1-X.**
- **lk2nd does not apply.** It replaces the older LK bootloader on MSM8916/8953-class SoCs; SM6115 uses UEFI ABL — https://github.com/msm8916-mainline/lk2nd
- **The other EFI route:** U-Boot provides UEFI itself (`bootefi`, and bootstd scanning `mmc` for `EFI/BOOT/BOOTAA64.EFI`). Replacing ABL with an EFI shell (abl2esp-style) has been attempted on SM6115, but it is not mature and it means **flashing `abl`, which can brick the phone**.
- **Keeping Android bootable.** Two ways, and neither touches Android's `boot`:
  - Keep U-Boot off the internal storage and use `fastboot boot` each time.
  - Later, flash U-Boot to the **`recovery` partition**, so Vol Up + Power starts U-Boot and a normal boot starts Etesian. The cost is losing Lineage Recovery on the phone; it can still be started with `fastboot boot`. This is **unverified**: ABL may expect a ramdisk/header-version layout in `recovery`.

## 3. Mainline Linux / postmarketOS

- **Pro1-X:** the `sm6115-fxtec-pro1x.dts` is in mainline.
  - First version by Dang Huynh, 2023 — https://lore.kernel.org/all/20230505-fxtec-pro1x-support-v2-1-0ea2378ba9ae@riseup.net/
  - A 2024 series added the SD slot, touchscreen, DSI panel, ath10k WLAN, GPU and remoteprocs — https://lists.openwall.net/linux-kernel/2024/07/25/49
  - postmarketOS has `device-fxtec-qx1050` and a firmware package, with no named maintainer — https://pkgs.postmarketos.org/package/master/postmarketos/aarch64/device-fxtec-qx1050
- **Original Pro1 (MSM8998):** `msm8998-fxtec-pro1.dts` is in mainline (it ships in U-Boot's `dts/upstream`), and pmOS had a port — https://gitlab.com/postmarketOS/pmaports/-/merge_requests/811
- I could not open the device wiki pages. wiki.postmarketos.org now redirects to wiki.nura.eco, which sits behind a bot wall.

## 4. Sony Xperia 1 (griffin, SM8150), in brief

- **Unlocking** is official through Sony Open Devices, unless the carrier blocks it. Sony says it wipes the DRM keys in the TA partition for good — https://opendevices.sony.net/aosp-on-xperia-open-devices/get-started/unlock-bootloader/
  - From the 2019 phones on Android Pie (the Xperia 1 included), losing the keys no longer harms the camera — https://www.xda-developers.com/sony-xperia-android-pie-unlock-bootloader-drm-fix-camera/amp/
  - Several Xperia 1 owners report that the keys come back after relocking and reflashing stock firmware with Xperia Companion. The owner pointed to this thread (2026-12-01; XDA blocks automated reads, so not checked here): https://xdaforums.com/t/xperia-1-drm-keys-back-after-locking-the-bootloader.4079715/page-3
  - The unofficial Open Devices guide says the same: "From Kumano (Xperia 1, Xperia 5) onwards, L1 widevine is restored upon re-locking the bootloader. The stories you might've heard about DRM keys being lost stem from older devices." — https://opendevices.ix5.org/developer-intro/
  - So unlocking the Xperia 1 is treated as reversible: relock and reflash stock with Xperia Companion to return it to factory.
- **U-Boot:** `clock-sm8150.c` (SDCC2 + USB) and `pinctrl-sm8150.c` are in U-Boot master, along with the upstream `sm8150-sony-xperia-kumano-griffin.dts`. That DTS enables `sdhc_2` (microSD, CD GPIO 96) and **disables UFS**. I found no published report of U-Boot running on griffin.
- **Mainline Linux:** device trees since 2021; pmOS status "testing" — https://lkml.iu.edu/hypermail/linux/kernel/2106.1/06123.html
- **Warning:** the pmOS wiki says enabling UFS on non-vendor kernels on Xperia devices can wipe the chip, bootloader included. Any second-stage OS must leave UFS alone.
- The Xperia 1 is A/B with no recovery partition, so `fastboot boot` is the safe way in.

## 5. Risks

- **Secure boot / fuses.**
  - Production phones have QFPROM secure boot fused. PBL, XBL, TZ and ABL stay Qualcomm/OEM-signed.
  - Once unlocked, ABL boots unsigned `boot` images and shows the orange-state warning. Nothing here needs fuses or signing.
  - **Never flash `xbl`, `abl`, `tz`, `rpm`, `devcfg` or the TA partition.**
- **Flashing partitions.**
  - Only `boot`, `recovery`, or a slot of `boot_a`/`boot_b` should ever be written.
  - Do not use U-Boot's fastboot or UFS write support against internal storage. It is new code, and the docs say fastboot has no UFS backend.
- **Recovery path.**
  - If `fastboot boot` fails, hold Vol Down + Power. The phone reboots into ABL fastboot, which is untouched.
  - A bad `recovery` flash can be fixed by reflashing it from fastboot.
  - EDL (Qualcomm 9008) is the last resort. It needs an OEM firehose programmer and a full firmware package. **Unverified whether F(x)tec's is available for the qx1050.**
- **`fastboot boot` support.** U-Boot's phone docs use it, and Qualcomm ABL normally allows it when unlocked. **Unverified on the Pro1-X's ABL**: check that `fastboot boot` of a known Lineage boot image works.
- **Exception level.** On Qualcomm phones before SM8550, the hypervisor owns EL2, so chainloaded U-Boot and the next stage run at **EL1**. Phorepoc's PinePhone path expects entry at EL2; its bootstrap must accept EL1. It also cannot set up its own EL2 or virtualization.

## Recommended first experiment (does not flash anything)

1. On the Pro1-X (already unlocked for Etesian), confirm `fastboot boot` works with the current Etesian/Lineage boot image. Record `fastboot getvar all`: slot count, header version, unlock state.
2. Build U-Boot master: `qcom_defconfig` + `board/qualcomm/qcom-phone.config`, with the device tree from `dts/upstream`. Package it as in board.rst: gzip, append `qcom/sm6115-fxtec-pro1x.dtb`, then `mkbootimg --pagesize 4096 --base 0x80000000`, matching the header version ABL expects.
3. Run `fastboot boot u-boot.img`. You should see the U-Boot console on the ABL framebuffer, or the USB serial gadget. If it hangs, hold Vol Down + Power to get back.
4. In U-Boot: `mmc list`, `mmc dev <sd>`, `mmc info`, `ls mmc <n>:1`. Try 2–3 card brands because of the SM6115 SD issue.
5. Put a FAT ESP on the card with a test `BOOTAA64.EFI` (U-Boot's `helloworld.efi`), then run `bootefi`. Also try `load mmc … 0x… image; go 0x…` with a tiny raw blob that writes to the framebuffer at `0x5c000000`.
6. Only after this works: hand Phorepoc the hand-off contract (EL1, RAM base and memory map from ABL, framebuffer address, PSCI via SMC, GICv3).
7. Later, optionally, flash U-Boot to `recovery` for the key-combo dual boot. Do the same experiment on the Xperia 1 only with `fastboot boot`, and keep UFS disabled.

## Open questions for the owner

1. Is the Pro1-X's ABL fine with `fastboot boot`, and which boot header version does it use (v2/v3/v4)?
2. Is it acceptable to give up the on-device Lineage Recovery and use the `recovery` partition as the dual-boot entry? The alternative is `fastboot boot` each time.
3. Does Phorepoc want the UEFI loader path (`BOOTAA64.EFI`, with a device tree available through EFI) or the PinePhone-style raw `load` + `go`? Can its arm64 bootstrap start at EL1?
4. Do we have an EDL firehose and full stock firmware for the qx1050 before any flashing?
5. For the Xperia 1: is the specific unit unlockable, and is losing its DRM keys acceptable?
