# Definitive Guide: How to Bring Up, Understand & Build Linux 6.12 on Galaxy A73 5G (`a73xq` — Aurora Kernel)

This document contains **every technical detail** of how **Aurora Kernel v2.1 (Linux 6.12.97)** was brought up, hardened for strict GKI KMI compatibility, and built for the **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — for both **One UI (One UI 8 & 9)** and **AOSP / LineageOS** (verified on **Axion Android 16** and **LineageOS 24 / Android 17**).

It is written so **anyone** can learn, reproduce, modify, and debug everything **step by step and independently**.

---

## 1. How Does a 2022 Phone (Linux 5.4) Run Linux 6.12?

The Galaxy A73 5G uses the **Qualcomm Snapdragon 778G (`SM7325` / codename `yupik`)**, which shipped with **Linux 5.4**. Bringing a phone straight from 5.4 to 6.12 from scratch is normally nearly impossible — what makes it possible on SM7325 is its sibling IoT chip:

- Qualcomm produces the industrial/IoT **QCM6490 (`yupik-iot` / `katmai`)**, which shares essentially the **same silicon** as Snapdragon 778G (`SM7325`).
- Because QCM6490 has long-term IoT support, Qualcomm (**CodeLinaro / CLO**) officially maintained its SoC drivers all the way to **Linux 6.12**.
- Aurora Kernel combines **3 pillars**:
  1. **GKI Core:** Google Android Common Kernel (**ACK `android16-6.12-2026-12_r7`**, Linux `6.12.97`, KMI 7), aligned with strict `android16-6.12` KMI (`gki/aarch64/abi.stg`).
  2. **SoC Drivers (`SM7325` / `QCM6490`):** `techpack/qcom-soc/` + Qualcomm `techpack/` trees (Adreno 642L GPU, MSM DRM Display, Spectra Camera, Bolero/Q6 Audio, Venus Video, WCN6750 Wi-Fi/BT, DataIPA/RMNET Modem, SecureMSM).
  3. **Galaxy A73 5G Board Drivers (`techpack/samsung/` + DTS):** S2MU106 + SM5451 (charger/fuelgauge/MUIC/USB-PD/LEDs), Synaptics S3908 touchscreen (with VBUS charger noise-rejection mode), all 4 A73 AMOLED panels, Goodix GW9558X optical fingerprint, Cirrus Logic CS35L41 stereo amps, NXP PN547 NFC, vibrator, ADSP sensors, and `exfat_aurora.ko`.

> [!NOTE]
> **Why doesn't the repo carry 1.3 million Linux commits?**
> Full Linux + ACK 6.12 git history exceeds **4 GB**, hits GitHub push/pack limits, and slows down cloning on Termux and CI. Aurora starts from **4 clean layered base commits** (`ACK 6.12.81` → `qcom-soc` → Qualcomm `techpack/*` → A73 drivers/DTS + `build.sh` + CI), and every change on top has normal per-commit history.

---

## 2. Complete Roadmap: How to Bring Up Linux 6.12 From Scratch (7 Phases)

If you want to learn how to **bring up Linux 6.12 on a 5.4 Qualcomm/Samsung device from day one**, follow these 7 real engineering phases:

### Phase 1 — Find a Linux 6.12 SoC Base
- Check whether your SoC (or a sibling IoT chip) has official 6.12 support on Qualcomm CLO (for SM7325: **QCM6490 / `yupik-iot`**).
- Gather **Google ACK `android16-6.12`**, the **CLO `qcom-soc` 6.12 tree**, and its vendor config fragment (`lahaina_perf.fragment`).

### Phase 2 — Apply Minimal Core ACK Patches (Keep GKI Clean!)
In Aurora Kernel, the ACK core stays almost completely untouched so strict `android16-6.12` GKI compatibility is preserved (this is also why **KernelSU LKM** and third-party `AnyKernel3` GKI images work out of the box with zero in-tree patches!). Only 2 core edits live in Aurora's own `Image`:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): set `COMMAND_LINE_SIZE` to **`4096`** — Samsung's ABL bootloader appends ~3.2 KiB of bootargs; Linux's default `2048` truncates them. *(For third-party 2048-byte GKI images, `a52sxq_dsp_boot.ko` also mirrors untruncated `/chosen/bootargs` into `/firmware/android` — see Section 13.)*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): exFAT directory readahead + `blk_start_plug` optimization for fast SD card folder listing on Android/Samsung storage. *(For third-party unpatched GKI images, Aurora also ships the out-of-tree KMI-clean **`exfat_aurora.ko`** — see Section 13.)*

### Phase 3 — Build Clean GKI (`out/gki`) + Stage `qcom-soc` (`out/lahaina`)
- Set up the exact `android16-6.12` toolchain (**`AOSP Clang r536225`**, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`).
- Build `Image` + `Module.symvers` in `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`) with **`KBUILD_GENDWARFKSYMS_STABLE=1`** and **`-D__ANDROID_COMMON_KERNEL__`**, and disable `CONFIG_RUST_INLINE_HELPERS` (prevents LLVM 19.1.1 rustc bitcode vs LLVM 19.0.1 clang miscompilation in `__ashmem_init`).
- Run **`qcom-soc` staging** (`ensure_soc_staging()` in `build.sh`): stages `drivers/`, `net/`, and files from `techpack/qcom-soc/common_sources.bzl` into `out/soc-repo-staging`, overlays `techpack/qcom-soc/`, and applies **3 compatibility diffs**:
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Configure `out/lahaina` with `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, build the SM7325 SoC modules, and build `yupik.dtb` with symbols (`DTC_FLAGS=-@`).

### Phase 4 — Assemble Device Tree (DTB + DTBO) & 5.4 → 6.12 Firmware Bridges
- Extract the stock DTB/DTBO from the phone and organize board nodes by subsystem under `arch/arm64/boot/dts/samsung/a73xq/`.
- Always validate overlays with `fdtoverlay` and `ufdt-host/check.sh` (simulates Samsung ABL validation **before** flashing).
- Apply the 5.4-firmware bridge fixups (detailed in Section 5 & Section 9).

### Phase 5 — First Boot (First-Stage Mount + Console)
- **Golden rule of bring-up:** never try to bring up camera, audio, and Wi-Fi on day one!
- Put only the minimum modules in the `vendor_boot` first-stage ramdisk required to mount UFS (`/system`, `/vendor`, `/data`) and reach ADB: clocks (`clk_qcom`, `gcc_sc7280`), regulators, RPMh, pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm`, and PON/watchdog.
- If it panics before ADB, pull `/sys/fs/pstore` or `sec_log` from TWRP.

### Phase 6 — Port Board Drivers (`techpack/`) One Subsystem at a Time
Once the phone boots and you have `dmesg` + `logcat`, bring up subsystems in this order:
1. **Display + Touch** (visual output + interaction + VBUS charger noise rejection).
2. **Power / Battery / USB** (S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`).
3. **GPU (`msm_kgsl`) + Video (`msm-vidc` with `.mdt`) + Audio (Bolero + Cirrus CS35L41)**.
4. **Wi-Fi / BT (`qcacld-3.0`, `icnss2`) + Modem (`dataipa`, `datarmnet`, `dev_ril_bridge`, QRTR SSR ioctl)**.
5. **Camera (Spectra 6.12) + Optical Fingerprint (Goodix GW9558X) + NFC (PN547) + Sensors (ADSP)**.

> [!TIP]
> **Most common Linux 5.4 → 6.12 driver API changes you will hit while porting:**
> - `platform_driver.remove` and `i2c_driver.remove` now return `void` (not `int`).
> - `i2c_driver.probe` takes only `(struct i2c_client *)` (no `const struct i2c_device_id *`).
> - `class_create("name")` no longer takes `THIS_MODULE`.
> - `strlcpy()` was removed → replace with `strscpy()`.
> - Legacy `of_get_named_gpio` → migrate to `gpiod` or updated helpers.
> - Tripless thermal zones → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.
> - Strict GKI KMI modules must avoid `__symbol_get()`/`__symbol_put()` and import `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)` where required (see Section 13).

### Phase 7 — ROM Adaptations, Strict KMI Audit, Single Build Script & CI
- Keep One UI vs AOSP differences minimal and focused (only 11 files across both branches!).
- Audit every packaged `.ko` against `gki/aarch64/abi.stg` automatically via `scripts/aurora/check-kmi-modules.py`.
- Wrap every stage in one reproducible `build.sh` and wire up GitHub Actions (`.github/workflows/build.yml`) with per-stage caching and automatic publishing to **GitHub Releases**, **GitHub Actions Artifacts**, and **Gofile**.

---

## 3. GKI 2.0 Architecture & Full 14-Stage `build.sh` Map

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 out-of-tree techpack/ module stages (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (DTB fixups + DTBO ufdt + check-kmi-modules.py + ramdisk + TWRP ZIP)"]
```

### Configuration files (why there is no single monolithic `a73xq_defconfig`)
| File | Purpose |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Upstream Google GKI base (kept untouched). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Aurora GKI overrides (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, LZ4 default ZRAM, `CONFIG_THERMAL_STATISTICS=y`, `# CONFIG_RUST_INLINE_HELPERS is not set` to prevent LLVM 19.1.1/19.0.1 `__ashmem_init` panic). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Enables SM7325 SoC modules (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m`, etc.) only in `out/lahaina`. |

### Every [`build.sh`](../build.sh) stage in dependency order
1. **`gki`** — Builds Linux 6.12 GKI `Image` + GKI modules (`out/gki`) with `clang-r536225`, `KBUILD_GENDWARFKSYMS_STABLE=1`, and `-D__ANDROID_COMMON_KERNEL__`, matching official `android16-6.12` KMI CRCs (`scripts/aurora/check-kmi.py`).
2. **`config`** — Merges `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` with `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, runs `modules_prepare`, and links `Module.symvers`/`vmlinux` from `out/gki` into `out/lahaina`.
3. **`soc`** — Stages `out/soc-repo-staging` (with the 3 patches) and builds SM7325 `qcom-soc` modules (including `af_qrtr.c` with Samsung's `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` modem SSR ioctl).
4. **`dtbs`** — Builds base `yupik.dtb` (`DTC_FLAGS=-@`).
5. **`collect`** *(and `hydrate` for cached CI)* — Collects `Image`, `yupik.dtb`, stripped modules, and `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (4 A73 AMOLED panels, exports `ss_a52_drb_set_registrar()`) + `qfprom-sys` + `msm_kgsl` (Adreno 642L, KMI-clean `kernfs_find_and_get` devfreq access).
8. **`touch`** — `sec_core` (with `SEC_INPUT_VBUS=1` and `sec_input_vbus_bind_ops()`) + Synaptics S3908 (charger noise-rejection mode) + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko` (with 5 GHz regulatory fallback for unsupported country codes such as `SY` → `AE`, and unlocked 5 GHz Wi-Fi + Mobile Hotspot concurrency).
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (applies [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) and [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) natively in kernel space with zero SELinux denials, and mirrors `/chosen/bootargs` `androidboot.*` into `/firmware/android` during `first_stage_init`).
11. **`power`** — Full A73 power stack (`A73=1`): `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106` (MFD, charger, pmeter, fuelgauge, MUIC, USB-PD, LEDs), `sm5451-charger`, `a52sxq_usb_glue` (extcon bridge to `dwc3-msm`), `usb_notify_layer` (pushes VBUS notifier ops to `sec_common_fn`), `sec_thermistor` (Samsung sysfs + `ap-therm`/`pa-therm`/`wf-therm` thermal zones), `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 (`snd-soc-wm-adsp`, `snd-soc-cirrus-amp`, `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (split `.mdt` firmware loader).
14. **`fingerprint`** — Goodix GW9558X optical UDFPS.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge` (pushes DRB notifier to `msm_drm`).
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko` (KMI-clean VFS wrapper + direct `sec_vibrator` binding).
18. **`oneui`** — One UI compat modules + **`exfat_aurora.ko`** (out-of-tree KMI-clean exFAT driver with directory readahead + `blk_start_plug`) + native Linux 6.12 `ntfs3.ko`.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — Runs `scripts/aurora/package-zip.sh` (including strict KMI audit via `scripts/aurora/check-kmi-modules.py`).

---

## 4. Complete A73 Device Tree Inventory (`arch/arm64/boot/dts/samsung/a73xq/`)

| File | What it configures |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Main board overlay merged into `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | Final board DTBO packaged into `dtbo.img` (matched by ABL `qcom,board-id`). |
| `a73xq-power.dtsi` | S2MU106 + SM5451 PMICs, battery tables, MUIC/USB-PD, `sec_pa/ap/wf_thermistor`, and ADC pins (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 firmware variants by `lcd_id`, `support_fod`, `support_vrr`, `support_vbus_notifier` (`support_dex_mode` on `oneui` only). |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | All 4 A73 AMOLED panels, DSI clocks, and SDE/HBM settings. |
| `a73xq-audio.dtsi` | Cirrus Logic CS35L41 stereo amps (`18-0040`, `18-0041`) + Bolero/WCD938x routing. |
| `a73xq-camera.dtsi` | All 6 camera sensors (108MP + OIS + S2MPB03 PMIC). |
| `a73xq-fingerprint.dtsi` | Goodix GW9558X under-display optical sensor. |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750 (`icnss2`) and Bluetooth (`bt/bt-node.dtsi`). |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2, Adreno 642L, DataIPA, FastRPC/ADSP. |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NXP PN547 NFC, DC haptic motor, Argos network tuning. |

---

## 5. 6-Step Packaging Pipeline ([`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh))

1. **Kernel `Image`:** verifies `COMMAND_LINE_SIZE=4096` in `System.map`.
2. **Merged A73 DTB (`vendor_boot.dtb`):**
   - Merges `a73xq-bringup-overlay.dtbo` into `yupik.dtb`.
   - Runs [`dt-fix.sh`](../scripts/aurora/dt-fix.sh) (removes SCMI `protocol@80`/`81` so `qcom-pmu-lib`/`memlat` run in AP mode; fixes L3 EPSS offset `0x0920` → `0x90`).
   - Runs [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py) (sets `THERMAL_NO_LIMIT = 0xffffffff`).
   - Runs `ipa-iova-fix.sh` (IPA IOVA fixup).
   - Injects `/chosen/bootargs` with **`android_arch_task_struct_size=512`** (required so WALT doesn't corrupt `task_struct` and bootloop), `rcu_nocbs=0-7`, `kpti=0`, `default_qdisc=fq`, `deferred_probe_timeout=30`.
3. **Padded DTBO (`dtbo.img`) + ABL Validation (`ufdt-host/check.sh`):**
   - Pads the DTBO and runs the same `libufdt` overlay checker used by Samsung/Qualcomm ABL to catch broken overlays before flashing.
4. **Vendor cmdline (`vendor-cmdline.txt`) & Stripped Base Ramdisk:**
   - Base `vendor_boot-base.img` has **94 dead legacy 5.4.302 modules stripped** (shrinking from 8.00 MB to 1004 KB while preserving `header_version=3`, `first_stage_ramdisk/fstab.qcom`, and all 4 Synaptics S3908 touch firmwares).
   - Sets `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`, `androidboot.aurora.flavor=oneui|aosp`, `androidboot.a52sxq.k612vb=1` (required by One UI `netbpfload.rc` so Tethering APEX `netbpfload` runs instead of 5.4 `netbpfload_a52b`, preventing `netd1shot-fail`), `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
   - On **`aosp`**, also passes **`androidboot.verifiedbootstate=orange`** so `init` recognizes the unlocked device (overriding Samsung ABL's empty `androidboot.verifiedbootstate=`) and loads `/debug_ramdisk/adb_debug.prop` (`ro.bpf.kver_override=6.12.97`), fixing `netd1shot-fail` on LineageOS 24 / Android 17.
5. **First-stage modules ramdisk (`first-stage.py` + `a52boot`) + Strict KMI Audit (`check-kmi-modules.py`):**
   - Resolves exact `depmod`/`modules.load` ordering for first-stage and second-stage modules (loading `exfat_aurora.ko` before `sdfat.ko`, and `sec_vibrator.ko` + `dc_vibrator.ko` before `adsp_factory_dlkm.ko`).
   - Runs [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py) across **every packaged `.ko`** against [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) (symbols + CRCs in exact `modules.load` order) — failing the build immediately if any non-KMI symbol sneaks in.
   - On the **`aosp`** branch, packs [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) into the `vendor_boot` ramdisk (`ext4`/`f2fs`/`erofs`, no AVB).
6. **Direct TWRP ZIP (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - Uses the Rust `a52boot` tool + `detzip.py` to output a deterministic flashable TWRP zip in `out-aurora/` + `SHA256SUMS`.

---

## 6. Exact Differences Between `oneui` and `aosp` (Only 11 Files!)

| File | What changes on the `aosp` branch (verified on **Axion Android 16** & **LineageOS 24**) |
| --- | --- |
| [`build.sh`](../build.sh) | Changes default `FLAVOR` from `oneui` to `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Expose `fod_pressed` sysfs + `sysfs_notify()` expected by LineageOS/AOSP UDFPS sensor. |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | Emits `KEY_BLACK_UI_GESTURE` (`0x1c7`) **only** for `SPONGE_EVENT_TYPE_SINGLE_TAP`, eliminating spurious haptic vibrations when tapping the fingerprint area while unlocked on AOSP/Axion. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Resets `vdd->finger_mask` and `finger_mask_bl_level` in `ss_panel_off_post()` so HBM never gets stuck on screen off. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Drops `support_dex_mode;` so `sec_touchpad` (`INPUT_PROP_POINTER`) is not registered on AOSP, eliminating the lockscreen mouse pointer after boot (kept on `oneui` for DeX). |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf), [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | Enables an 80 ms WALT `input_boost` (`1152000` silver / `1228800` gold) and neutral `policy4`/`policy7` `walt/boost = 0` on AOSP (One UI uses Samsung's Touch Booster instead). |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh), `vendor_boot-base.img` | Packs [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) and sets `androidboot.verifiedbootstate=orange` so `/debug_ramdisk/adb_debug.prop` loads (`ro.bpf.kver_override=6.12.97`), fixing `netd1shot-fail` on LineageOS 24. |

### Shared improvements built into both branches (`oneui` & `aosp`)
- **Unified Strict `android16-6.12` GKI KMI:** all vendor modules pass `check-kmi-modules.py` against `gki/aarch64/abi.stg`, allowing drop-in use of third-party `AnyKernel3` GKI images (Google GKI, WildKernels, KernelSU-Next, SUSFS) — see Section 13 for full details.
- **`exfat_aurora.ko`:** out-of-tree KMI-clean exFAT driver with directory readahead + `blk_start_plug`, replacing the built-in unpatched GKI `exfat` at `first_stage_init` so SD card folder listing stays fast on both One UI and AOSP even with third-party GKI images.
- **`/chosen/bootargs` → `/firmware/android` mirroring (`a52sxq_dsp_boot.ko`):** recovers `ro.boot.em.model`, `ro.boot.rp`, `ro.boot.bootloader`, and WPSS Wi-Fi firmware selection when third-party GKI images truncate `/proc/cmdline` at `COMMAND_LINE_SIZE=2048`.
- **Modem SSR QRTR ioctl ([`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)):** implements Samsung's `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` (`0x8024c800`) using KMI-exported `rproc_report_crash(rproc, RPROC_FATAL_ERROR)` on `qcom,yupik-modem-pas`, fixing `RADIO_UNAVAILABLE` (missing IMEI/baseband) during One UI first boot after Format Data / CSC preconfig.
- **5 GHz Wi-Fi Country Code Fallback (`qcacld-3.0`):** [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c) and [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c) fall back unsupported country codes (such as `SY`) to `AE` so 5 GHz Wi-Fi stays enabled.
- **5 GHz Wi-Fi + Mobile Hotspot Concurrency (`qcacld-3.0`):** [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c) overrides Samsung's vendor `skip_6g_and_indoor_freq_scan=1` INI flag (`skip_6g_and_indoor_freq = false`) and [`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c) preserves the concurrent passive dwell time (110 ms) on non-DBS WCN6750, keeping 5 GHz indoor/DFS Wi-Fi networks visible, connectable, and usable at full speed alongside Mobile Hotspot (SoftAP).
- **Synaptics S3908 VBUS Charger Noise-Rejection:** `support_vbus_notifier` + `SEC_INPUT_VBUS=1` wires `DC_ENABLE_CHARGER_CONNECTED` via `sec_input_vbus_bind_ops()`, fixing ghost touches while charging (`nlvl=255`).
- **`CONFIG_THERMAL_STATISTICS=y`** in `vendor/a73xq_gki.fragment` (stats for Thermal HAL / `dumpsys thermalservice`).
- **Standard thermal zones (`ap-therm`, `pa-therm`, `wf-therm`)** registered directly inside [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) (zero DTS pinctrl conflict, One UI sysfs untouched).
- **VoIP `VOIP_MAX_Q_LEN`** in [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, per-call dynamic allocation).
- **USB/MTP/ADB (`a52sxq_usb_glue`):** `dwc3-msm` creates `/sys/class/udc/a600000.dwc3` dynamically on cable attach (`EXTCON_USB=true`); an empty `/sys/class/udc` while unplugged is expected behavior.
- **KernelSU (LKM):** works cleanly out of the box because `Image` is unmodified GKI 6.12.97.

---

## 7. How to Build From Scratch (Local or GitHub Actions)

### Host Prerequisites (Ubuntu 24.04 x86_64)
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
Required toolchains:
- **AOSP Clang `clang-r536225`** *(official `android16-6.12` toolchain matching `build.config.constants`)* + **`bindgen 0.69.5`**
- **Rust `1.82.0`** with target `aarch64-unknown-linux-musl` + `rust-src`
- **`pahole >= 1.28`**

*(Easiest shortcut: fork the repo and run [`.github/workflows/build.yml`](../.github/workflows/build.yml) in GitHub Actions — it fetches every toolchain automatically, caches every stage, runs the strict KMI audit, and publishes the flashable TWRP ZIP to **GitHub Releases**, **GitHub Actions Artifacts**, and **Gofile**.)*

### Local Build Commands
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r536225/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Full build + TWRP zip (AOSP or One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Fast incremental rebuild of a single stage + repack zip (e.g., power, touch, audio):
./build.sh power zip
```

---

## 8. On-Device Debugging Checklist (Termux + Root)

| Symptom | Termux Command (`su`) | What to check |
| --- | --- | --- |
| **Driver failed / boot issue** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Look for `probe failed`, `-ENOENT` (missing firmware), `Unknown symbol`, or `Call trace`. |
| **Mouse pointer / weird touch** | `su -c 'getevent -lp'` | Look for devices with `INPUT_PROP_POINTER` (e.g., `sec_touchpad`) or `REL_X`/`BTN_MOUSE`. |
| **Battery / thermal** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Verify temperatures (`AP`, `PA`, `BAT`), `capacity`, and `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | With USB plugged in, must show `a600000.dwc3` and `mtp,adb`. |
| **3rd-party GKI bootargs / exFAT** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | Verify `exfat_aurora` is loaded and `/firmware/android` mirrors `em.model`, `rp`, and `bootloader`. |
| **WALT touch boost tuning** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Live-tests touch boost without recompiling. |
| **Camera / Sensors / Audio** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | Confirm 6 cameras (`0..4, 54`), 33 sensors + UDFPS, and `lahaina-yupikidp-snd-card`. |

With this complete map (**QCM6490/ACK base → minimal core patches → 14-stage `build.sh` → DTS + 5.4→6.12 bridges → One UI vs AOSP → on-device debugging**), let's now go deeper into the **low-level engineering mechanics** so you truly master every layer of Linux 6.12 bring-up.

---

## 9. Galaxy A73 5G Boot Anatomy (ABL → Linux 6.12 → Android)

Understanding **what happens in the first few seconds after pressing Power** is what separates guessing from real kernel engineering:

```mermaid
flowchart TD
    A["1. Samsung ABL (Bootloader)"] --> B["Reads boot.img (Image + PROCA magic at 0x28)"]
    A --> C["Reads vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["Reads dtbo.img (a73xq-realboot-dtbo.dtbo matched by board-id)"]
    B --> E["2. ABL applies DTBO onto DTB (libufdt) and concatenates cmdlines"]
    C --> E
    D --> E
    E --> F["3. Jumps into Linux 6.12 Image (Clean GKI or 3rd-party AnyKernel3)"]
    F --> G["4. First-Stage Init (loads ramdisk modules, exfat_aurora.ko, fstab.qcom)"]
    G --> H["5. a52sxq_dsp_boot mirrors /chosen/bootargs -> /firmware/android; mounts /data (ICE raw keys)"]
    H --> I["6. Second-Stage Init (loads techpack/*.ko + reads ro.boot.* from DT)"]
    I --> J["7. Android HALs, SurfaceFlinger, Zygote -> Home Screen"]
```

### The 5 "Secrets" Without Which a 5.4 Samsung Device Won't Boot Linux 6.12
These are configured in [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) and `modules.options` inside the ramdisk:

| Setting | Location | Why it is mandatory |
| --- | --- | --- |
| **PROCA Magic (`0xecefecef` at offset `0x28`)** | Raw `Image` header (`PROCA_MAGIC=1`) | Samsung's ABL checks these 4 bytes in the ARM64 kernel header; without them it may reject or fail boot. |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options` (`SHM_BRIDGE_OFF=1`) | The 5.4-era TrustZone (TZ) firmware does not implement the 6.12 SHM Bridge; leaving it enabled causes TZ SCM failures/panics. |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options` (`ICE_RAW=1`) | **Critical for `/data`!** 5.4 firmware expects raw ICE (Inline Crypto Engine) keys rather than 6.12 HWKM. Without this, `/data` fails to decrypt/mount. |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | Holds audio/ADSP driver probing (`qcom,msm-audio-apr`, `q6core-audio`, `adsp-loader`) until ADSP finishes booting, preventing boot race conditions. |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options` (`GPU_BUSY_UP=75`) | Tunes Adreno 642L GPU frequency ramp-up threshold. |

### How `first-stage.py` Builds the Ramdisk Module Order
[`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) automatically resolves which `.ko` modules must live inside the `vendor_boot` ramdisk:
1. Starts from Qualcomm's official Lahaina list (`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`).
2. Strips Snapdragon 888-only modules (`SM8350_ONLY`: `gcc-sm8350.ko`, `dispcc-sm8350.ko`, `pinctrl-lahaina.ko`, `qnoc-lahaina.ko`, etc.).
3. Adds USB (`dwc3-msm.ko`, `phy-msm-snps-hs.ko`, `phy-msm-ssusb-qmp.ko`), PMIC buttons/GPIOs (`pinctrl-spmi-gpio.ko`, `qcom-pon.ko`, `pm8941-pwrkey.ko`), and `exfat_aurora.ko` (ordered before `sdfat.ko`).
4. Walks `modules.dep` recursively so `modules.load` **always loads dependencies before their consumers**.

---

## 10. Hands-On C Examples: Porting a 5.4 Driver to Linux 6.12 by Hand

Real **before (Linux 5.4)** vs **after (Linux 6.12)** patterns you will encounter constantly when porting Samsung/Qualcomm drivers:

### 1) `remove()` returning `void`
```c
/* BEFORE (Linux 5.4) */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* AFTER (Linux 6.12) */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) `i2c_driver.probe` without the second parameter
```c
/* BEFORE (Linux 5.4) */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* AFTER (Linux 6.12) */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) `class_create()` and `strscpy()`
```c
/* BEFORE (Linux 5.4) */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* AFTER (Linux 6.12) */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) Registering a tripless thermal zone (real example from [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c))
```c
static int sec_therm_tz_get_temp(struct thermal_zone_device *tzd, int *temp)
{
    struct sec_therm_info *info = thermal_zone_device_priv(tzd);
    int adc = sec_therm_get_adc_data(info);
    if (adc < 0)
        return adc;
    *temp = convert_adc_to_temper(info, adc) * 100; /* 0.1°C -> m°C */
    return 0;
}

static const struct thermal_zone_device_ops sec_therm_tz_ops = {
    .get_temp = sec_therm_tz_get_temp,
};

struct thermal_zone_params tzp = {
    .governor_name = "user_space",
    .no_hwmon = true,
};
info->tz = thermal_tripless_zone_device_register("ap-therm", info, &sec_therm_tz_ops, &tzp);
if (!IS_ERR(info->tz))
    thermal_zone_device_enable(info->tz);
```

### 5) Fixing `Unknown symbol` in out-of-tree modules (`KBUILD_EXTRA_SYMBOLS`)
Whenever a module in `techpack/samsung/power/` calls a symbol exported by `sec_core.ko` or `qcom-soc`, `modpost` needs those symbol CRCs. That is why [`build.sh`](../build.sh) passes:
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **Tip:** If a module fails to load with `Unknown symbol foo (err -2)` in `dmesg`, check three things: (1) the provider module is listed **earlier** in `modules.load`, (2) `foo` is exported via `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` from the same `Module.symvers` build, and (3) if targeting third-party GKI images, `foo` exists in [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) with a matching CRC.

---

## 11. How to Read a Kernel Panic & Find the Exact C Line

When the kernel crashes and `dmesg` or `/sys/fs/pstore/console-ramoops-0` shows:
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
Pinpoint the **exact C file and line number** using the **unstripped** binary (with debug symbols):
```bash
# For a crash inside the core kernel (vmlinux):
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# For a crash inside a .ko module (use the unstripped .ko, NOT the stripped one in out/modules):
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### Decoding the most common `dmesg` error codes:
- **`-ENOENT (-2)`:** missing firmware file (check `firmware_class.path` in cmdline and `/vendor/firmware*`) or missing kernel symbol (`Unknown symbol`).
- **`-ENOTTY (-25)`:** unsupported ioctl (for example, why Samsung RILD needed `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` in `af_qrtr.c`).
- **`-ENODEV (-19)` / `-EINVAL (-22)`:** missing DTS property or out-of-range value.
- **`-EBUSY (-16)`:** resource conflict (e.g., two drivers claiming the same GPIO/pinctrl, or UDC busy).
- **`-EPROBE_DEFER (-517)`:** driver is waiting on another provider (clock, regulator, IIO, bus) — if it stays deferred forever, inspect `cat /sys/kernel/debug/devices_deferred`!

---

## 12. Long-Term Maintenance: Keeping Aurora Kernel Alive

### Safely adding a new Kconfig option
1. For core GKI options (e.g., `CONFIG_THERMAL_STATISTICS=y`), add them to [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment).
2. For SM7325 SoC module options, add them to [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment).
3. Dry-run the config merge before building:
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. In GitHub Actions, any edit under `arch/arm64/configs/` automatically rotates the `aurora-base` cache key and triggers a clean GKI rebuild.

### Keeping `oneui` and `aosp` in sync effortlessly
- Make shared kernel/driver fixes on **`oneui`** as clean, focused commits.
- Port them to **`aosp`** via `git cherry-pick <hash>` (only the 11 files in Section 6 should differ between branches).
- For docs-only commits (`README.md`, `docs/`), include `[skip ci]` in the commit title so CI doesn't burn build minutes unnecessarily.

---

## 13. Strict `android16-6.12` GKI KMI Engineering (3rd-Party AnyKernel3 Support)

Starting in **Aurora Kernel v1.9**, both **`oneui`** and **`aosp`** have unified **100% strict `android16-6.12` KMI compatibility** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`). This means every single vendor `.ko` inside `vendor_boot.img` only imports symbols exported by Google's frozen `android16-6.12` ABI, allowing users to flash official Google GKI, **WildKernels**, **KernelSU-Next**, or **SUSFS** `AnyKernel3.zip` / `Image` builds directly onto `boot.img` without `Unknown symbol` errors.

### How Aurora Achieved 100% KMI Cleanliness (Zero Feature Regressions)

1. **Toolchain & CRC Alignment:**
   - Uses official `android16-6.12` **`clang-r536225`**, passes **`KBUILD_GENDWARFKSYMS_STABLE=1`** and **`-D__ANDROID_COMMON_KERNEL__`**, and verifies `Module.symvers` CRCs via [`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py).
   - Disables `CONFIG_RUST_INLINE_HELPERS` in `a73xq_gki.fragment` so `rustup` Rust 1.82.0 (LLVM 19.1.1) emits `.o` directly instead of feeding LLVM 19.1.1 bitcode to LLVM 19.0.1 `clang-r536225` (which previously miscompiled `__ashmem_init` into a boot panic at 0.43 s).

2. **Eliminated All `__symbol_get()` / `__symbol_put()` Calls Across `techpack/`:**
   - `__symbol_get` / `__symbol_put` are stripped in strict GKI kernels. Aurora replaced every cross-module hook with direct push registration or arm64-safe weak data-initializer pointers (`R_AARCH64_ABS64`):
     - `msm_drm` ↔ `dev_ril_bridge`: `msm_drm` exports `ss_a52_drb_set_registrar()`, and `dev_ril_bridge_init()` pushes `register_dev_ril_bridge_event_notifier`.
     - `sec_common_fn` ↔ `vbus_notifier`: `sec_common_fn` exports `sec_input_vbus_bind_ops()`, and `vbus_notifier_init()` pushes VBUS notifier ops (preserving charger noise-rejection mode).
     - `adsp_factory_dlkm` ↔ `sec_vibrator`: loads `sec_vibrator.ko` + `dc_vibrator.ko` immediately before `adsp_factory_dlkm.ko` for direct binding.
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` → `sched-walt`: binds `sched_set_boost()` via weak `R_AARCH64_ABS64` pointer (`sched-walt.ko` loads earlier in first-stage seeds).

3. **Replaced All 15 Remaining Non-KMI Symbols Across 7 Modules:**
   - `msm_kgsl.ko`: accesses devfreq `governor`/`available_governors` via KMI-exported `kernfs_find_and_get()` + `sysfs_ops` instead of `filp_open`/`kernel_read`/`kernel_write`.
   - `adsp_factory_dlkm.ko`: implements `filp_open`/`vfs_read`/`vfs_write` in `compat612.h` via KMI-exported `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec` (with `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)`).
   - `a52sxq_bwcompat.ko`, `a52sxq_dsp_boot.ko`, `a52sxq_vrr_state.ko`: inlines `kernfs_get()` and `kobject_get_unless_zero()`; replaces `device_reprobe()` with KMI-exported `device_release_driver()` + `device_attach()`.
   - `sdfat.ko`: inlines `vfs_parse_fs_param_source()` and constructs target `fs_context` via `put_fs_context()` / `module_put()` + `init_fs_context`.
   - `platform_dlkm.ko`: inlines `snd_power_wait()` using `snd_power_ref`/`unref`/`get_state`.

4. **Bootargs Mirroring for 2048-byte 3rd-Party GKI Images ([`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)):**
   - Samsung ABL appends ~2.6 KiB of `androidboot.*` parameters after DTB/vendor cmdlines (~3.6 KiB total). Standard 3rd-party GKI images use `COMMAND_LINE_SIZE=2048` and truncate `/proc/cmdline`, losing `ro.boot.em.model`, `ro.boot.rp` (needed by `wifi_firmware.rc` for WPSS Wi-Fi firmware), and `ro.boot.bootloader` (causing `sm7325-common` libinit to fall back to A52s).
   - `a52sxq_dsp_boot.ko` reads the untruncated live Device Tree `/chosen/bootargs` during `first_stage_init` and mirrors every `androidboot.<key>=<val>` into `/firmware/android/<key>` using KMI-exported OF APIs (`of_chosen`, `of_find_node_opts_by_path`, `of_get_property`, `of_get_child_by_name`, `of_add_property`), so second-stage `init` populates every `ro.boot.*` property cleanly.

5. **Out-of-Tree KMI-Clean exFAT (`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)):**
   - Packages Aurora's patched `fs/exfat` (`exfat_dir_readahead` + `blk_start_plug`) as a KMI-clean vendor module loaded before `sdfat.ko` in `first_stage_init`.
   - At `module_init()`, it unregisters the built-in unpatched GKI `exfat` filesystem and registers itself as `exfat` (using dedicated SLUB cache names to avoid collisions), guaranteeing fast SD card directory browsing even on 3rd-party AnyKernel3 GKI images.

6. **Automated CI & Packaging Audit ([`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)):**
   - Runs automatically in `package-zip.sh` and GitHub Actions, auditing every packaged `.ko` in exact `modules.load` order against [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg).

### 3rd-Party AnyKernel3 GKI Compatibility Matrix
| Target | Status | Notes |
| --- | --- | --- |
| **`aosp` (Android 16 / 17)** | **Stable** | Verified with 3rd-party `android16-6.12` GKI images (e.g., `android16-6.12 KMI 7` via AnyKernel3). |
| **`oneui` (One UI 9)** | **Verified** | Works with both Aurora's `boot.img` and 3rd-party `android16-6.12` AnyKernel3 GKI images. |
| **`oneui` (One UI 8)** | **Keep Aurora `boot.img`** | Aurora's own `oneui` build works cleanly on One UI 8, while 3rd-party AnyKernel3 GKI images hang at the boot animation on One UI 8. |
| **Non-frozen LTS / Other Major Versions** | **Unsupported** | Non-frozen LTS builds (e.g., `6.12.117 LTS`) or different major versions (e.g., `6.18-android17`) break `module_layout` / KMI symbol CRCs during `first_stage_init`. |

With this end-to-end engineering handbook, anyone can understand, debug, and evolve Linux 6.12 on Galaxy A73 5G completely independently!

---

## 14. How Samsung One UI (8 & 9) & Biometrics Work Stably on Linux 6.12 GKI

A frequent question from kernel developers is: *"How do Samsung One UI, Knox/system services, and optical fingerprint biometrics run stably on Linux 6.12 when the phone shipped with Linux 5.4 and closed-source vendor blobs?"*

### 1. Open-Source GPL Samsung Kernel Drivers vs. Closed-Source Userspace Blobs
- **Samsung's kernel drivers are not closed-source:** under GPLv2, Samsung publishes the full C source code for all kernel-side subsystems (`opensource.samsung.com`). In Aurora, zero prebuilt `.ko` binaries are used — every Samsung driver (`freecess`, `sec_argos`, `input_booster`, `sdp_dek`, `sec-battery`, `s2mu106`, `sm5451`, `synaptics_ts`, `fingerprint`, `sec_panel_notifier_v2`, `sec_audio_sysfs`, `ufs_sec_sysfs`, `blk_sec_stats`) was ported in C from Linux 5.4 to Linux 6.12 APIs (`proc_ops`, `class_create`, modern timers/folios, KMI-clean hooks without `symbol_get()`) and compiled out-of-tree into `vendor_boot.img`.
- **Why closed-source HALs keep working:** proprietary vendor blobs (`/vendor/lib64/*` HALs for camera, audio, biometrics, sensors, RIL, power) run in **userspace**, firmwares (`a660_gmu.bin`, modem, ADSP, WCN6750, Venus) run on **coprocessors**, and Trusted Apps (Keymaster, Gatekeeper, biometrics) run inside **TrustZone**. None of them link against internal kernel structs — they talk to the kernel strictly through **`/sys`, `/dev`, and `ioctl` ABIs**. By exposing the exact same sysfs paths, device nodes, and ioctls as 5.4, One UI 8 & 9 run natively without crashes.

### 2. One UI Framework & System Stability Modules (`techpack/samsung/oneui/`)
One UI's `system_server`, `vold`, and SSRM/HyPer daemons expect Samsung-specific kernel interfaces. Aurora loads them in deterministic dependency order during `first_stage_init` (and automatically skips `ONEUI_ONLY` modules on `aosp` builds):
- **`freecess.ko`** — Samsung's process freezer used by One UI background management.
- **`sdp_dek.ko`** — Knox Sensitive Data Protection (SDP) key management interface expected by `vold` / Knox storage.
- **`sec_argos.ko`, `input_booster.ko`, `cpufreq_limit.ko`** — Samsung IRQ/network affinity, touch boost, and thermal/DVFS frequency ceiling nodes (paired with nearest-frequency matching on `gpu_max_clock` so legacy SSRM/HyPer writes never fail with `-ERANGE`).
- **`a52sxq_vrr_state.ko`, `sec-battery.ko` (`s2mu106` + `sm5451`), `ufs_sec_sysfs.ko`, `blk_sec_stats.ko`, `exfat_aurora.ko` / `sdfat.ko`, `hid-samsung.ko`** — full 120 Hz VRR reporting, Samsung battery/charging telemetry, storage health nodes, and high-speed exFAT.

### 3. Optical Fingerprint Biometrics & Legacy 5.4 TrustZone Bridge
Biometrics rarely fail because of the sensor driver alone — four layers must align simultaneously:
1. **Legacy TrustZone / TEE Bridge (`techpack/secure/`):** factory TZ firmware is untouched; Aurora bridges Linux 6.12 to SM7325's 5.4 TZ ABI via **`qseecom_dlkm.ko`**, **`smcinvoke_dlkm.ko`**, **`ioncompat.ko`** (translating legacy ION allocations expected by 5.4 TAs/HALs to Linux 6.12 DMA-BUF heaps), and **`qcom_scm a52_no_shm_bridge=1`** (disabling 6.12 SHM Bridge calls unsupported by 5.4 TZ), while blocklisting incompatible modules (`tz_log_dlkm`, `smmu_proxy_dlkm`).
2. **Sensor + Samsung Sysfs (`techpack/samsung/fingerprint/`):** **`fingerprint.ko`** (Goodix GW9558X SPI/GPIO/regulator control) + **`fingerprint_sysfs.ko`** exposing `/sys/class/fingerprint/*` expected by Samsung's Biometrics HAL.
3. **Display HBM & Finger Mask (`techpack/display/`):** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` provide optical UDFPS High-Brightness Mode (HBM) synchronization across all 4 A73 AMOLED panel variants.
4. **UFS Inline Crypto (`ICE_RAW=1`):** `qcom_ice a52_no_hwkm=1` and `ufshcd_crypto_qti a52_raw_keys=1` keep FBE `/data` encryption working with the 5.4 TZ without HWKM errors.

### 4. Samsung Bootloader, RIL & Memory Quirks
- **`COMMAND_LINE_SIZE=4096` + `/chosen/bootargs` mirroring:** prevents truncation of Samsung ABL's ~3.2 KiB kernel cmdline (and `a52sxq_dsp_boot.ko` mirrors `androidboot.*` into `/firmware/android` even on 2048-byte 3rd-party GKI images).
- **PROCA magic (`0xecefecef` at `Image+0x28`):** satisfies Samsung boot header checks.
- **First-boot One UI IMEI fix:** Samsung QRTR `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` ported into `af_qrtr.c` so `ril`/`cbd` completes modem handshake on clean flashes.
- **Linux 6.12 Multi-zRAM + Writeback:** stages the matched in-tree GKI 6.12 `zsmalloc.ko` + `zram.ko` (`CONFIG_ZRAM_MULTI_COMP=y`, `CONFIG_ZRAM_WRITEBACK=y`, `CONFIG_ZRAM_ANDROID_IOCTL=y`) instead of the legacy `qcom-soc` copy.

---

## 15. Credits & Acknowledgments (`a52s` / `a52sxq` & SM7325 Foundation)

- [**@kusti420**](https://github.com/kusti420) — SM7325 / Galaxy A52s 5G (`a52sxq`) Linux 6.12 bring-up foundation and all `a52*` / `a52sxq*` components.
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS `sm7325` / `a73xq` AOSP kernel & UDFPS/HBM adaptations.
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel SM7325 reference.
- [**@utkustnr**](https://github.com/utkustnr) — MCK reference.
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA.
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora Kernel Galaxy A73 5G (`a73xq`) port, strict GKI KMI work, and maintenance.
