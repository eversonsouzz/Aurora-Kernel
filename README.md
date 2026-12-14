# Aurora Kernel — Linux 6.12 for Samsung Galaxy A73 5G (`a73xq` / SM-A736B)

Clean, self-contained **Linux 6.12.81 (ACK `android16-6.12`)** kernel source tree for the Samsung Galaxy A73 5G (Qualcomm Snapdragon 778G / SM7325 / `yupik`), organized in the standard Android/Qualcomm `techpack/` layout so ROM and kernel developers can navigate, patch, and build directly without external donor scripts.

## Branches

| Branch | Target ROM | Packaging |
| --- | --- | --- |
| **`oneui`** *(default)* | Samsung One UI (UN1CA / stock-based) | Direct TWRP zip (`boot.img`, `vendor_boot.img`, `dtbo.img`) + full One UI compat modules |
| **`aosp`** | AOSP / LineageOS (Simon1511 `sm7325`) | Live-repack TWRP zip (`a52boot`, preserves LineageOS ramdisk & `fstab.qcom`) + raw prebuilts (`Image`, `vendor_boot.dtb`, `dtbo.img`, `modules/`) + LineageOS UDFPS/FOD (`fod_pressed` sysfs, `finger_mask`/HBM guards) |

## Repository Layout

```
.
├── arch/arm64/
│   ├── boot/dts/
│   │   ├── vendor/              # Qualcomm SM7325 / yupik base devicetree
│   │   └── samsung/a73xq/       # All Galaxy A73 5G DTS/DTSI overlays
│   └── configs/vendor/          # lahaina_perf.fragment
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
├── scripts/aurora/              # Packaging, DTB fixups, a52boot, ABL libufdt checker
├── build.sh                     # Unified single-command build script
└── .github/workflows/build.yml  # Self-contained GitHub Actions CI
```

## Building

Requires AOSP Clang (`clang-r547379`), Rust `1.82.0` (`aarch64-unknown-linux-musl` + `rust-src`), `bindgen`, `pahole >= 1.28`, and standard kernel host tools (`dtc`, `fdtoverlay`, `lz4`, `cpio`, `python3`).

```bash
# Full build + flashable TWRP zip (One UI):
FLAVOR=oneui ./build.sh all

# Full build + live-repack TWRP zip + raw prebuilts (AOSP / LineageOS):
FLAVOR=aosp ./build.sh all

# Incremental module rebuild + zip:
./build.sh power zip
```

## Credits

- **@kusti420** — SM7325 Linux 6.12 bring-up foundation
- **@Simon1511** — LineageOS `sm7325` / `a73xq` AOSP kernel & UDFPS/HBM adaptations
- **@OmarAlsmehan** — Nova-Kernel SM7325 reference
- **@utkustnr** — MCK reference
- **@salvogiangri** — UN1CA
- **@eversonsouzz** — Aurora Kernel Galaxy A73 5G port & maintenance
