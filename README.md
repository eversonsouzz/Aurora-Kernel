# Aurora Kernel — Linux 6.12 for Samsung Galaxy A73 5G (`a73xq` / SM-A736B)

[![Build](https://github.com/eversonsouzz/Aurora-Kernel/actions/workflows/build.yml/badge.svg)](https://github.com/eversonsouzz/Aurora-Kernel/actions/workflows/build.yml)
[![Linux](https://img.shields.io/badge/Linux-6.12.81%20GKI-informational.svg)](Makefile)
[![SoC](https://img.shields.io/badge/SoC-SM7325%20%2F%20QCM6490-orange.svg)](arch/arm64/boot/dts/vendor)
[![Device](https://img.shields.io/badge/Device-Galaxy%20A73%205G%20(a73xq)-blueviolet.svg)](arch/arm64/boot/dts/samsung/a73xq)
[![License: GPL-2.0-only](https://img.shields.io/badge/License-GPL--2.0--only-blue.svg)](COPYING)

[Branches](#branches) · [Guides](#guides--documentation) · [Hardware Support](#hardware-support) · [Kernel Configuration](#kernel-configuration) · [Repository Layout](#repository-layout) · [Building](#building) · [CI & Artifacts](#ci--artifacts) · [Credits](#credits)

Clean, self-contained **Linux 6.12.81 (ACK `android16-6.12` GKI + Qualcomm CLO QCM6490/SM7325 `yupik`)** kernel source tree for the Samsung Galaxy A73 5G (`SM-A736B` / `a73xq`), organized in the standard Android/Qualcomm `techpack/` layout so ROM and kernel developers can navigate, patch, and build directly with a single script.

> [!WARNING]
> **Experimental — Branch dedicada para Compatibilidade Estrita GKI (`android16-6.12` / AnyKernel3 / KernelSU-Next / WildKernels)**
>
> As branches **`oneui-gki`** e **`aosp-gki`** continuam **experimentais**. O propósito delas é **exclusivamente** manter os módulos vendor (`vendor_boot.img`) do Aurora Kernel **100% compatíveis com imagens GKI `android16-6.12` compiladas com KMI estrito** (`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`), permitindo flashar imagens `Image` / `AnyKernel3.zip` oficiais ou de terceiros (Google GKI, WildKernels, KernelSU-Next, SUSFS, etc.) por cima do `boot.img` sem erro de `Unknown symbol`.
>
> **Status dos testes:** `oneui-gki` já foi **testada e validada bootando no A73** com imagem GKI `android16-6.12` de terceiros (ex.: `6.12.92-android16-Wild` via AnyKernel3). Ainda assim, as branches principais para uso diário estável continuam sendo [**`oneui`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) e [**`aosp`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp).
>
> O que esta branch faz de diferente em relação às branches principais (`oneui` / `aosp`):
> - Remove todos os usos de `symbol_get()` / `symbol_put()` / `__symbol_get()` (símbolos fora da KMI oficial do Android 16 6.12) nos módulos `techpack/` substituindo por hooks diretos/push e ponteiros weak seguros em arm64 (`R_AARCH64_ABS64`), preservando 100% das funções (MIPI dinâmico via `dev_ril_bridge`, modo carregador do touch via `vbus_notifier`, mascaramento de motor no acelerômetro via `sec_vibrator`, `sched_set_boost` do WALT).
> - Executa automaticamente na CI e no `package-zip.sh` a auditoria estrita [`scripts/aurora/check-kmi-modules.py`](scripts/aurora/check-kmi-modules.py) sobre **todos os `.ko`** empacotados contra [`gki/aarch64/abi.stg`](gki/aarch64/abi.stg) (símbolos + CRCs em ordem exata de `modules.load`).
>
> **Limitações ao usar `Image` GKI de terceiros:**
> - **Apenas KMI congelada do `android16-6.12`:** builds **LTS sem KMI congelada** (ex.: `6.12.117 LTS`) ou **outras versões major** (ex.: `6.18-android17`) falham no `first_stage_init` por incompatibilidade de `module_layout` / símbolos dos módulos vendor.
> - **Cartão SD exFAT mais lento:** como `CONFIG_EXFAT_FS=y` é built-in no `Image` GKI, trocar o `Image` do Aurora por um GKI genérico remove o patch in-tree de readahead + `blk_start_plug` em [`fs/exfat/dir.c`](fs/exfat/dir.c), deixando a leitura de pastas em cartões SD exFAT mais lenta. Para uso diário com todos os fixes do Aurora, mantenha o `boot.img` do Aurora ou use as branches principais ([`oneui`](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) / [`aosp`](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp)).

## Branches

| Branch | Target ROM | Purpose | Packaging | Status |
| --- | --- | --- | --- | --- |
| [**`oneui`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) *(default)* | Samsung One UI (UN1CA / stock-based) | Main branch | Direct TWRP zip (`boot.img`, `vendor_boot.img`, `dtbo.img`) + full One UI compat modules | Boots on A73 |
| [**`aosp`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp) | AOSP / LineageOS (`sm7325`) | Main branch | Unified direct TWRP zip + AOSP `fstab.qcom` + LineageOS UDFPS/FOD | Boots on AOSP (Axion Android 16) |
| [**`oneui-gki`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui-gki) *(experimental)* | Samsung One UI | **Exclusiva para compatibilidade 100% GKI/AnyKernel3** (`abi.stg` strict KMI) | Direct TWRP zip (`*-oneui-gki-a73xq-twrp.zip`) + auditoria KMI estrita | **Experimental** — verified booting (e.g. `6.12.92-Wild`) |
| [**`aosp-gki`**](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp-gki) *(experimental)* | AOSP / LineageOS (`sm7325`) | **Exclusiva para compatibilidade 100% GKI/AnyKernel3** (`abi.stg` strict KMI) | Direct TWRP zip (`*-aosp-gki-a73xq-twrp.zip`) + auditoria KMI estrita | **Experimental** (Strict GKI KMI) |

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

Every push to [`oneui`](https://github.com/eversonsouzz/Aurora-Kernel/tree/oneui) or [`aosp`](https://github.com/eversonsouzz/Aurora-Kernel/tree/aosp) (or manual `workflow_dispatch`) runs [`.github/workflows/build.yml`](.github/workflows/build.yml) with per-stage git-tree caching and publishes the flashable TWRP zip (`SHA256SUMS` included) to both **GitHub Actions Artifacts** and **Gofile** (direct link in the run summary).

## Credits

- [**@kusti420**](https://github.com/kusti420) — SM7325 Linux 6.12 bring-up foundation
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS `sm7325` / `a73xq` AOSP kernel & UDFPS/HBM adaptations
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel SM7325 reference
- [**@utkustnr**](https://github.com/utkustnr) — MCK reference
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora Kernel Galaxy A73 5G port & maintenance
