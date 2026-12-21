# Aurora Kernel — Linux 6.12 for Samsung Galaxy A73 5G (`a73xq` / SM-A736B)

[![Build](https://github.com/eversonsouzz/Aurora-Kernel/actions/workflows/build.yml/badge.svg)](https://github.com/eversonsouzz/Aurora-Kernel/actions/workflows/build.yml)
[![Linux](https://img.shields.io/badge/Linux-6.12.97%20GKI-informational.svg)](Makefile)
[![SoC](https://img.shields.io/badge/SoC-SM7325%20%2F%20QCM6490-orange.svg)](arch/arm64/boot/dts/vendor)
[![Device](https://img.shields.io/badge/Device-Galaxy%20A73%205G%20(a73xq)-blueviolet.svg)](arch/arm64/boot/dts/samsung/a73xq)
[![License: GPL-2.0-only](https://img.shields.io/badge/License-GPL--2.0--only-blue.svg)](COPYING)

[Branches](#branches) · [Guides](#guides--documentation) · [Hardware Support](#hardware-support) · [Kernel Configuration](#kernel-configuration) · [Repository Layout](#repository-layout) · [Building](#building) · [CI & Artifacts](#ci--artifacts) · [Credits](#credits)

Clean, self-contained **Linux 6.12.97 (ACK `android16-6.12-2026-12_r7` GKI KMI 7 + Qualcomm CLO QCM6490/SM7325 `yupik`)** kernel source tree for the Samsung Galaxy A73 5G (`SM-A736B` / `a73xq`), organized in the standard Android/Qualcomm `techpack/` layout so ROM and kernel developers can navigate, patch, and build directly with a single script.

> [!NOTE]
> **Unified Strict GKI Compatibility (`android16-6.12` / AnyKernel3 / KernelSU-Next / WildKernels)**
>
> Both [**`oneui`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) and [**`aosp`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp) keep Aurora Kernel's vendor modules (`vendor_boot.img`) **100% compatible with `android16-6.12` GKI images built with strict KMI enforcement** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`), while behaving identically in daily use (including KernelSU LKM `boot.img` patching) when using Aurora's own `boot.img`. You can also flash official or third-party `Image` / `AnyKernel3.zip` builds (Google GKI, WildKernels, KernelSU-Next, SUSFS, etc.) on top of `boot.img` without `Unknown symbol` errors.
>
> **3rd-Party AnyKernel3 GKI Status:**
> - **`aosp` — Stable:** tested and verified working on AOSP / LineageOS (`sm7325`) with third-party `android16-6.12` GKI images (matching `android16-6.12` KMI 7 `2026-12+` AnyKernel3 images).
> - **`oneui` — One UI 8 & 9:** Aurora's own `oneui` build works on **One UI 8 and One UI 9**, and third-party AnyKernel3 `android16-6.12` GKI images (matching `android16-6.12` KMI 7 `2026-12+` images) are verified working on **One UI 9** (flashing a third-party AnyKernel3 GKI image on One UI 8 gets stuck at the boot animation — on One UI 8, keep Aurora's own `boot.img`).
>
> Key strict-KMI highlights built into both branches:
> - Zero `symbol_get()` / `symbol_put()` / `__symbol_get()` calls across `techpack/` modules — replaced with direct/push hooks and arm64-safe weak pointers (`R_AARCH64_ABS64`) while preserving 100% of functionality (dynamic MIPI via `dev_ril_bridge`, touch charger mode via `vbus_notifier`, vibration masking in the accelerometer via `sec_vibrator`, WALT `sched_set_boost`).
> - Mirrors `/chosen/bootargs` `androidboot.*` parameters into `/firmware/android` early in `a52sxq_dsp_boot.ko`, recovering properties truncated by third-party GKI images with `COMMAND_LINE_SIZE=2048` (`ro.boot.rp`, `ro.boot.em.model`, `ro.boot.bootloader`, Wi-Fi `wpss.*` firmware selection).
> - Ships **`exfat_aurora.ko`** (out-of-tree KMI-clean exFAT driver with directory readahead + `blk_start_plug`) which replaces the built-in unpatched GKI `exfat` at `first_stage_init`, keeping fast exFAT SD card folder listing on both One UI and AOSP even when using third-party AnyKernel3 GKI `Image` builds.
> - Stages the matched in-tree GKI 6.12 **`zsmalloc.ko` + `zram.ko`** (`CONFIG_ZRAM_MULTI_COMP=y`, `CONFIG_ZRAM_WRITEBACK=y`, `CONFIG_ZRAM_ANDROID_IOCTL=y`), enabling Linux 6.12 Multi-zRAM (`recomp_algorithm` / `recompress` with `lz4` + `zstd`) and real `backing_dev` / `writeback` (RAM Plus / `mmd`) across all branches.
> - Automatically runs the strict [`scripts/aurora/check-kmi-modules.py`](scripts/aurora/check-kmi-modules.py) audit in CI and `package-zip.sh` across **every packaged `.ko`** against [`gki/aarch64/abi.stg`](gki/aarch64/abi.stg) (symbols + CRCs in exact `modules.load` order).
>
> **Limitation when using third-party GKI `Image` builds:**
> - **Frozen `android16-6.12` KMI 7 (`2026-12+`) only:** older KMI 6 images (e.g. `6.12.81`/`6.12.92`), **non-frozen LTS builds** (e.g., `6.12.117 LTS`) or **different major kernel versions** (e.g., `6.18-android17`) will fail during `first_stage_init` due to `module_layout` / symbol mismatches with the vendor modules.

## Branches

| Branch | Target ROM | Packaging | GKI / AnyKernel3 (`abi.stg`) | Status |
| --- | --- | --- | --- | --- |
| [**`oneui`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) *(default)* | Samsung One UI (UN1CA / stock-based) | Direct TWRP zip (`boot.img`, `vendor_boot.img`, `dtbo.img`) + One UI compat + Multi-zRAM | **100% strict `android16-6.12` KMI audited** | **Stable** on One UI 8 & 9 (3rd-party AnyKernel3 verified on One UI 9) |
| [**`aosp`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp) | AOSP / LineageOS (`sm7325`) | Unified direct TWRP zip + AOSP `fstab.qcom` + LineageOS UDFPS/FOD + Multi-zRAM | **100% strict `android16-6.12` KMI audited** | **Stable** — verified on AOSP (Android 16/17) & 3rd-party AnyKernel3 |
| [**`oneui-ksu`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui-ksu) | Samsung One UI (UN1CA / stock-based) | Official KernelSU LKM (`android16-6.12`) + GPU OC/UV (`560/500/380/315/220 MHz`, max DDR, SSRM compat) + Multi-zRAM | **100% strict `android16-6.12` KMI audited** | **Stable** — One UI + pre-patched KSU LKM + GPU OC/UV |
| [**`aosp-ksu`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp-ksu) | AOSP / LineageOS (`sm7325`) | Official KernelSU LKM (`android16-6.12`) + GPU OC/UV (`560/500/380/315/220 MHz`, max DDR) + Multi-zRAM | **100% strict `android16-6.12` KMI audited** | **Stable** — AOSP + pre-patched KSU LKM + GPU OC/UV |

## Guides & Documentation

Complete step-by-step guides covering the Linux 6.12.97 bring-up roadmap, GKI 2.0 architecture, how Samsung One UI 8/9 & optical fingerprint biometrics work stably on Linux 6.12, `build.sh` stages, A73 DTS inventory, One UI vs AOSP differences, manual builds, and on-device debugging:

- **English:** [`docs/GUIDE_EN.md`](docs/GUIDE_EN.md)
- **Português-BR:** [`docs/GUIA_PT_BR.md`](docs/GUIA_PT_BR.md)
- **Español:** [`docs/GUIA_ES.md`](docs/GUIA_ES.md)
- **Deutsch (German):** [`docs/GUIDE_DE.md`](docs/GUIDE_DE.md)
- **Հայերեն (Armenian):** [`docs/GUIDE_HY.md`](docs/GUIDE_HY.md)
- **العربية (Arabic):** [`docs/GUIDE_AR.md`](docs/GUIDE_AR.md)
- **中文 (Chinese):** [`docs/GUIDE_ZH.md`](docs/GUIDE_ZH.md)
- **日本語 (Japanese):** [`docs/GUIDE_JA.md`](docs/GUIDE_JA.md)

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
| **Connectivity & Storage** | WCN6750 (`qcacld-3.0`, `icnss2`, BT), DataIPA/RMNET, `dev_ril_bridge`, NXP PN547 NFC, `sdhci-msm` | Full Wi-Fi/BT/Modem/NFC/SD card support; unlocked 5 GHz Wi-Fi + Mobile Hotspot concurrency (`skip_6g_and_indoor_freq` override + non-DBS passive dwell fix) and unsupported country-code fallback (`SY` → `AE`) |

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
├── drivers/, kernel/, mm/, net/, fs/, include/, ...   # Linux 6.12.97 ACK (android16-6.12-2026-12_r7, pre-patched)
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
├── docs/                        # Complete bring-up & build guides (EN, PT-BR, ES, DE, HY, AR, ZH, JA)
├── scripts/aurora/              # Packaging, aosp-fstab.qcom, DTB/thermal fixups, a52boot, ABL libufdt checker
├── build.sh                     # Unified single-command build script
└── .github/workflows/build.yml  # Self-contained GitHub Actions CI with per-stage caching
```

## Building

Requires AOSP Clang (`clang-r536225`), Rust `1.82.0` (`aarch64-unknown-linux-musl` + `rust-src`), `bindgen` (`0.69.5`), `pahole >= 1.28`, and standard kernel host tools (`dtc`, `fdtoverlay`, `lz4`, `cpio`, `python3`).

```bash
# Full build + flashable TWRP zip (One UI):
FLAVOR=oneui ./build.sh all

# Full build + unified TWRP zip + raw prebuilts (AOSP / LineageOS):
FLAVOR=aosp ./build.sh all

# Incremental module rebuild + zip:
./build.sh power zip
```

## CI & Artifacts

Every push to [`oneui`](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui), [`aosp`](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp), [`oneui-ksu`](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui-ksu), or [`aosp-ksu`](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp-ksu) (or manual `workflow_dispatch`) runs [`.github/workflows/build.yml`](.github/workflows/build.yml) with per-stage git-tree caching and automatically publishes the flashable TWRP zip to [**GitHub Releases**](https://github.com/eversonsouzz/Aurora-Kernel/releases/latest), **GitHub Actions Artifacts**, and **Gofile** (direct link in the run summary).

## Credits

- [**@kusti420**](https://github.com/kusti420) — SM7325 / Galaxy A52s 5G (`a52sxq`) Linux 6.12 bring-up foundation & `a52*` / `a52sxq*` components
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS `sm7325` / `a73xq` AOSP kernel & UDFPS/HBM adaptations
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel SM7325 reference
- [**@utkustnr**](https://github.com/utkustnr) — MCK reference
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora Kernel Galaxy A73 5G port & maintenance
