# Aurora Kernel — Linux 6.12 for Samsung Galaxy A73 5G (`a73xq` / SM-A736B)

[![Build](https://github.com/eversonsouzz/Aurora-Kernel/actions/workflows/build.yml/badge.svg)](https://github.com/eversonsouzz/Aurora-Kernel/actions/workflows/build.yml)
[![Linux](https://img.shields.io/badge/Linux-6.12.81%20GKI-informational.svg)](Makefile)
[![SoC](https://img.shields.io/badge/SoC-SM7325%20%2F%20QCM6490-orange.svg)](arch/arm64/boot/dts/vendor)
[![Device](https://img.shields.io/badge/Device-Galaxy%20A73%205G%20(a73xq)-blueviolet.svg)](arch/arm64/boot/dts/samsung/a73xq)
[![License: GPL-2.0-only](https://img.shields.io/badge/License-GPL--2.0--only-blue.svg)](COPYING)

[Branches](#branches) · [Guides](#guides--documentation) · [Hardware Support](#hardware-support) · [Kernel Configuration](#kernel-configuration) · [Repository Layout](#repository-layout) · [Building](#building) · [CI & Artifacts](#ci--artifacts) · [Credits](#credits)

Clean, self-contained **Linux 6.12.81 (ACK `android16-6.12` GKI + Qualcomm CLO QCM6490/SM7325 `yupik`)** kernel source tree for the Samsung Galaxy A73 5G (`SM-A736B` / `a73xq`), organized in the standard Android/Qualcomm `techpack/` layout so ROM and kernel developers can navigate, patch, and build directly with a single script.

> [!NOTE]
> **Dedicated Branch for Strict GKI Compatibility (`android16-6.12` / AnyKernel3 / KernelSU-Next / WildKernels)**
>
> The **`aosp-gki`** and **`oneui-gki`** branches keep Aurora Kernel's vendor modules (`vendor_boot.img`) **100% compatible with `android16-6.12` GKI images built with strict KMI enforcement** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`), allowing you to flash official or third-party `Image` / `AnyKernel3.zip` builds (Google GKI, WildKernels, KernelSU-Next, SUSFS, etc.) on top of `boot.img` without `Unknown symbol` errors.
>
> **Status:**
> - **`aosp-gki` — Stable:** tested and verified working on AOSP / LineageOS (`sm7325`) with third-party `android16-6.12` GKI images (e.g., `6.12.92-android16-Wild` via AnyKernel3).
> - **`oneui-gki` — Experimental:** Aurora's own `oneui-gki` build works on One UI 8 and One UI 9, and third-party AnyKernel3 `android16-6.12` GKI images (e.g., `6.12.92-android16-Wild`) boot on **One UI 9** — however, flashing a **third-party AnyKernel3 GKI image on One UI 8** gets stuck/dies at the boot animation. For One UI 8 daily use, keep Aurora's own `boot.img` or use [**`oneui`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui).
>
> What this branch does differently compared to the main branches (`oneui` / `aosp`):
> - Removes all `symbol_get()` / `symbol_put()` / `__symbol_get()` calls (non-KMI symbols outside the official Android 16 6.12 symbol list) across `techpack/` modules, replacing them with direct/push hooks and arm64-safe weak pointers (`R_AARCH64_ABS64`) while preserving 100% of functionality (dynamic MIPI via `dev_ril_bridge`, touch charger mode via `vbus_notifier`, vibration masking in the accelerometer via `sec_vibrator`, WALT `sched_set_boost`).
> - Mirrors `/chosen/bootargs` `androidboot.*` parameters into `/firmware/android` early in `a52sxq_dsp_boot.ko`, recovering properties truncated by third-party GKI images with `COMMAND_LINE_SIZE=2048` (`ro.boot.rp`, `ro.boot.em.model`, `ro.boot.bootloader`, Wi-Fi `wpss.*` firmware selection).
> - Automatically runs the strict [`scripts/aurora/check-kmi-modules.py`](scripts/aurora/check-kmi-modules.py) audit in CI and `package-zip.sh` across **every packaged `.ko`** against [`gki/aarch64/abi.stg`](gki/aarch64/abi.stg) (symbols + CRCs in exact `modules.load` order).
>
> **Limitations when using third-party GKI `Image` builds:**
> - **Frozen `android16-6.12` KMI only:** **non-frozen LTS builds** (e.g., `6.12.117 LTS`) or **different major kernel versions** (e.g., `6.18-android17`) will fail during `first_stage_init` due to `module_layout` / symbol mismatches with the vendor modules.
> - **Slower exFAT SD card folder listing:** because `CONFIG_EXFAT_FS=y` is built into the GKI `Image`, replacing Aurora's `Image` with a generic GKI drops the in-tree directory readahead + `blk_start_plug` fix in [`fs/exfat/dir.c`](fs/exfat/dir.c), making directory browsing on exFAT external SD cards slightly slower (much less noticeable on AOSP with `fuse-bpf` than on One UI). To keep all Aurora in-tree `Image` fixes intact, keep Aurora's own `boot.img` or use the main branches ([`oneui`](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) / [`aosp`](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp)).

## Branches

| Branch | Target ROM | Purpose | Packaging | Status |
| --- | --- | --- | --- | --- |
| [**`oneui`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) *(default)* | Samsung One UI (UN1CA / stock-based) | Main branch | Direct TWRP zip (`boot.img`, `vendor_boot.img`, `dtbo.img`) + full One UI compat modules | Stable — boots on A73 |
| [**`aosp`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp) | AOSP / LineageOS (`sm7325`) | Main branch | Unified direct TWRP zip + AOSP `fstab.qcom` + LineageOS UDFPS/FOD | Stable — boots on AOSP (Android 16/17) |
| [**`aosp-gki`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp-gki) | AOSP / LineageOS (`sm7325`) | **Dedicated 100% GKI/AnyKernel3 compatibility** (`abi.stg` strict KMI) | Direct TWRP zip (`*-aosp-gki-a73xq-twrp.zip`) + strict KMI audit | **Stable** — verified on AOSP (e.g. `6.12.92-Wild`) |
| [**`oneui-gki`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui-gki) *(experimental)* | Samsung One UI | **Dedicated 100% GKI/AnyKernel3 compatibility** (`abi.stg` strict KMI) | Direct TWRP zip (`*-oneui-gki-a73xq-twrp.zip`) + strict KMI audit | **Experimental** — Aurora zip boots on One UI 8/9; 3rd-party AnyKernel3 (`6.12.92-Wild`) boots on One UI 9, fails at boot animation on One UI 8 |

> [!TIP]
> **Known One UI note:** on the very first boot after **Format Data** on One UI, the device may come up without IMEI — a single reboot resolves it (under investigation).

## Guides & Documentation

Complete step-by-step guides covering the Linux 6.12 bring-up roadmap, GKI 2.0 architecture, `build.sh` stages, A73 DTS inventory, One UI vs AOSP differences, manual builds, and on-device debugging:

- **English:** [`docs/GUIDE_EN.md`](docs/GUIDE_EN.md)
- **Português:** [`docs/GUIA_PT.md`](docs/GUIA_PT.md)
- **Español:** [`docs/GUIA_ES.md`](docs/GUIA_ES.md)
- **العربية (Arabic):** [`docs/GUIDE_AR.md`](docs/GUIDE_AR.md)

## Hardware Support

| Subsystem | Components | Notes |
| --- | --- | --- |
| **SoC & Scheduler** | SM7325 (`yupik` / QCM6490 CLO 6.12), WALT, LPM, Bus-DCVS | `android_arch_task_struct_size=512`, Aurora scheduler/thermal tuning, `CONFIG_THERMAL_STATISTICS=y` |
| **Display** | MSM DRM + 4 A73 AMOLED panels + `lcd` + `sec_panel_notifier_v2` | Panel variant auto-select, `FOD_PRESSED_LAYER_ZORDER` + `fod_dim_layer` + optical `finger_mask` HBM |
| **Touch & Haptics** | `sec_core`, Synaptics S3908 (`fod_pressed` on `aosp`), `sec_vibrator`, `dc_vibrator` | Multi-panel firmware selection via ABL cmdline |
| **Fingerprint** | Goodix GW9558X optical UDFPS | Under-display optical fingerprint with HBM mask coordination |
| **Power & Thermal** | S2MU106 (MFD, charger, fuelgauge, MUIC, USB-PD, LEDs), SM5451, `sec-battery`, `sec_thermistor` | Exposes Samsung sysfs/hwmon plus standard `ap-therm`, `pa-therm`, and `wf-therm` thermal zones |
| **Audio** | Bolero + Q6/ADSP + Cirrus Logic CS35L41 stereo amps + `sec_audio_sysfs` | VoIP PCM queue bounds `2..10` (`VOIP_MIN_Q_LEN`..`VOIP_MAX_Q_LEN`) |
| **Camera** | Spectra 6.12 + A73 108MP / OIS / 6-sensor config + `s2mpb03` + `i2c-gpio` | Full A73 `a73xq_camera_conf.h` camera stack |
| **Video & Graphics** | Adreno 642L KGSL + Venus/iris2 V4L2 (`msm-vidc`) | Split `.mdt` Venus firmware loader |
| **Connectivity & Storage** | WCN6750 (`qcacld-3.0`, `icnss2`, BT), DataIPA/RMNET, `dev_ril_bridge`, NXP PN547 NFC, `sdhci-msm` | Full Wi-Fi/BT/Modem/NFC/SD card support |

## Kernel Configuration

Aurora Kernel follows the Android 16 GKI 6.12 layout (base `gki_defconfig` + vendor fragments) instead of a monolithic board defconfig:

| Stage | Configs | Purpose |
| --- | --- | --- |
| **GKI `Image`** (`out/gki`) | [`gki_defconfig`](arch/arm64/configs/gki_defconfig) + [`vendor/a73xq_gki.fragment`](arch/arm64/configs/vendor/a73xq_gki.fragment) | Clean GKI kernel image (`-Aurora` localversion, LZ4 default ZRAM, `CONFIG_THERMAL_STATISTICS`) |
| **SoC & Vendor Modules** (`out/lahaina`) | [`gki_defconfig`](arch/arm64/configs/gki_defconfig) + [`vendor/a73xq_gki.fragment`](arch/arm64/configs/vendor/a73xq_gki.fragment) + [`vendor/lahaina_perf.fragment`](arch/arm64/configs/vendor/lahaina_perf.fragment) + `KCONFIG_EXT_PREFIX=techpack/qcom-soc/` | SM7325 (`yupik`/`lahaina`) SoC modules and out-of-tree `techpack/` drivers |

For LineageOS / AOSP device trees, run `FLAVOR=aosp ./build.sh all` to produce both a flashable TWRP zip and ready-to-import prebuilts (`Image`, `vendor_boot.dtb`, `dtbo.img`, and `modules/`).

## Repository Layout

```
.
├── arch/arm64/
│   ├── boot/dts/
│   │   ├── vendor/              # Qualcomm SM7325 / yupik (QCM6490) base devicetree
│   │   └── samsung/a73xq/       # All Galaxy A73 5G DTS/DTSI overlays
│   └── configs/vendor/          # a73xq_gki.fragment + lahaina_perf.fragment
├── drivers/, kernel/, mm/, net/, fs/, include/, ...   # Linux 6.12.81 ACK (pre-patched)
├── techpack/
│   ├── qcom-soc/                # SM7325 SoC drivers (pre-patched)
│   ├── display/                 # MSM DRM + Samsung 4 A73 AMOLED panels + lcd + notifier
│   ├── mm-drivers/              # hw_fence, sync_fence, msm_ext_display
│   ├── graphics/                # Adreno 642L KGSL
│   ├── video/                   # Venus/iris2 V4L2 (msm-vidc)
│   ├── camera/                  # Spectra 6.12 + A73 108MP/OIS/6-sensor config
│   ├── audio/                   # Bolero + Q6/ADSP + Cirrus Logic CS35L41 stereo amps
│   ├── wlan/                    # WCN6750 qcacld-3.0 + icnss2 + BT + subsys_compat
│   ├── data/                    # dataipa + datarmnet + datarmnet-ext + modem-guard + drb
│   ├── secure/                  # securemsm + ioncompat + frpc-adsprpc
│   └── samsung/                 # A73 Samsung drivers (S2MU106, SM5451, Synaptics S3908,
│                                #   Goodix GW9558X, NXP PN547, vibrator, sensors, compat, oneui)
├── docs/                        # Complete bring-up & build guides (EN, PT, ES, AR)
├── scripts/aurora/              # Packaging, aosp-fstab.qcom, DTB/thermal fixups, a52boot, ABL libufdt checker
├── build.sh                     # Unified single-command build script
└── .github/workflows/build.yml  # Self-contained GitHub Actions CI with per-stage caching
```

## Building

Requires AOSP Clang (`clang-r547379`), Rust `1.82.0` (`aarch64-unknown-linux-musl` + `rust-src`), `bindgen` (`0.69.5`), `pahole >= 1.28`, and standard kernel host tools (`dtc`, `fdtoverlay`, `lz4`, `cpio`, `python3`).

```bash
# Full build + flashable TWRP zip (One UI):
FLAVOR=oneui ./build.sh all

# Full build + unified TWRP zip + raw prebuilts (AOSP / LineageOS):
FLAVOR=aosp ./build.sh all

# Incremental module rebuild + zip:
./build.sh power zip
```

## CI & Artifacts

Every push to [`oneui`](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui), [`aosp`](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp), [`oneui-gki`](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui-gki), or [`aosp-gki`](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp-gki) (or manual `workflow_dispatch`) runs [`.github/workflows/build.yml`](.github/workflows/build.yml) with per-stage git-tree caching and automatically publishes the flashable TWRP zip to [**GitHub Releases**](https://github.com/eversonsouzz/Aurora-Kernel/releases/latest), **GitHub Actions Artifacts**, and **Gofile** (direct link in the run summary).

## Credits

- [**@kusti420**](https://github.com/kusti420) — SM7325 Linux 6.12 bring-up foundation
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS `sm7325` / `a73xq` AOSP kernel & UDFPS/HBM adaptations
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel SM7325 reference
- [**@utkustnr**](https://github.com/utkustnr) — MCK reference
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora Kernel Galaxy A73 5G port & maintenance
