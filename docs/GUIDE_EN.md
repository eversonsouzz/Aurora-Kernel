# Definitive Guide: How to Bring Up, Understand & Build Linux 6.12 on Galaxy A73 5G (`a73xq` — Aurora Kernel)

This document contains **every technical detail** of how **Aurora Kernel (Linux 6.12.81)** was brought up and built for the **Samsung Galaxy A73 5G (`SM-A736B` / `a73xq` / Snapdragon 778G)** — for both **One UI** and **AOSP / LineageOS** (confirmed booting on **Axion Android 16**).

It is written so **anyone** can learn, reproduce, modify, and debug everything **independently without AI**.

---

## 1. How Does a 2022 Phone (Linux 5.4) Run Linux 6.12?

The Galaxy A73 5G uses the **Qualcomm Snapdragon 778G (`SM7325` / codename `yupik`)**, which shipped with **Linux 5.4**. Bringing a phone straight from 5.4 to 6.12 from scratch is normally nearly impossible — what makes it possible on SM7325 is its sibling IoT chip:

- Qualcomm produces the industrial/IoT **QCM6490 (`yupik-iot` / `katmai`)**, which shares essentially the **same silicon** as Snapdragon 778G (`SM7325`).
- Because QCM6490 has long-term IoT support, Qualcomm (**CodeLinaro / CLO**) officially maintained its SoC drivers all the way to **Linux 6.12**.
- Aurora Kernel combines **3 pillars**:
  1. **GKI Core:** Google Android Common Kernel (**ACK `android16-6.12-2026-06_r3`**, Linux `6.12.81`).
  2. **SoC Drivers (`SM7325` / `QCM6490`):** `techpack/qcom-soc/` + Qualcomm `techpack/` trees (Adreno 642L GPU, MSM DRM Display, Spectra Camera, Bolero/Q6 Audio, Venus Video, WCN6750 Wi-Fi/BT, DataIPA/RMNET Modem, SecureMSM).
  3. **Galaxy A73 5G Board Drivers (`techpack/samsung/` + DTS):** S2MU106 + SM5451 (charger/fuelgauge/MUIC/USB-PD/LEDs), Synaptics S3908 touchscreen, all 4 A73 AMOLED panels, Goodix GW9558X optical fingerprint, Cirrus Logic CS35L41 stereo amps, NXP PN547 NFC, vibrator, and ADSP sensors.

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
In Aurora Kernel, the ACK core stays almost completely untouched so GKI compatibility is preserved (this is also why **KernelSU LKM** works out of the box with zero in-tree patches!). Only 2 core edits are needed:
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h): set `COMMAND_LINE_SIZE` to **`4096`** — Samsung's ABL bootloader appends ~3.2 KiB of bootargs; Linux's default `2048` truncates them and prevents boot.
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c): exFAT compatibility fix for Android/Samsung storage.

### Phase 3 — Build Clean GKI (`out/gki`) + Stage `qcom-soc` (`out/lahaina`)
- Set up the exact ACK 6.12 toolchain (`AOSP Clang r547379`, `Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`, `bindgen 0.69.5`, `pahole >= 1.28`).
- Build `Image` + `Module.symvers` in `out/gki` (`gki_defconfig` + `vendor/a73xq_gki.fragment`).
- Run **`qcom-soc` staging** (`ensure_soc_staging()` in `build.sh`): stages `drivers/`, `net/`, and files from `techpack/qcom-soc/common_sources.bzl` into `out/soc-repo-staging`, overlays `techpack/qcom-soc/`, and applies **3 compatibility diffs**:
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- Configure `out/lahaina` with `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, build the SM7325 SoC modules, and build `yupik.dtb` with symbols (`DTC_FLAGS=-@`).

### Phase 4 — Assemble Device Tree (DTB + DTBO) & 5.4 → 6.12 Firmware Bridges
- Extract the stock DTB/DTBO from the phone and organize board nodes by subsystem under `arch/arm64/boot/dts/samsung/a73xq/`.
- Always validate overlays with `fdtoverlay` and `ufdt-host/check.sh` (simulates Samsung ABL validation **before** flashing).
- Apply the 5.4-firmware bridge fixups (detailed in Section 5).

### Phase 5 — First Boot (First-Stage Mount + Console)
- **Golden rule of bring-up:** never try to bring up camera, audio, and Wi-Fi on day one!
- Put only the minimum modules in the `vendor_boot` first-stage ramdisk required to mount UFS (`/system`, `/vendor`, `/data`) and reach ADB: clocks (`clk_qcom`, `gcc_sc7280`), regulators, RPMh, pinctrl, IOMMU, UFS (`ufs_qcom`), `qcom-qmp-phy`, `dwc3-msm`, and PON/watchdog.
- If it panics before ADB, pull `/sys/fs/pstore` or `sec_log` from TWRP.

### Phase 6 — Port Board Drivers (`techpack/`) One Subsystem at a Time
Once the phone boots and you have `dmesg` + `logcat`, bring up subsystems in this order:
1. **Display + Touch** (visual output + interaction).
2. **Power / Battery / USB** (S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`).
3. **GPU (`msm_kgsl`) + Video (`msm-vidc` with `.mdt`) + Audio (Bolero + Cirrus CS35L41)**.
4. **Wi-Fi / BT (`qcacld-3.0`, `icnss2`) + Modem (`dataipa`, `datarmnet`, `dev_ril_bridge`)**.
5. **Camera (Spectra 6.12) + Optical Fingerprint (Goodix GW9558X) + NFC (PN547) + Sensors (ADSP)**.

> [!TIP]
> **Most common Linux 5.4 → 6.12 driver API changes you will hit while porting:**
> - `platform_driver.remove` and `i2c_driver.remove` now return `void` (not `int`).
> - `i2c_driver.probe` takes only `(struct i2c_client *)` (no `const struct i2c_device_id *`).
> - `class_create("name")` no longer takes `THIS_MODULE`.
> - `strlcpy()` was removed → replace with `strscpy()`.
> - Legacy `of_get_named_gpio` → migrate to `gpiod` or updated helpers.
> - Tripless thermal zones → `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`.

### Phase 7 — ROM Adaptations + Single Build Script + CI
- Keep One UI vs AOSP differences minimal (just 6 files!).
- Wrap every stage in one reproducible `build.sh` and wire up GitHub Actions (`.github/workflows/build.yml`) with per-stage caching.

---

## 3. GKI 2.0 Architecture & Full 14-Stage `build.sh` Map

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 out-of-tree techpack/ module stages (.ko)"]
    E --> F["20. zip: package-zip.sh (DTB fixups + DTBO ufdt + ramdisk + TWRP ZIP)"]
```

### Configuration files (why there is no single monolithic `a73xq_defconfig`)
| File | Purpose |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | Upstream Google GKI base (kept untouched). |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Aurora GKI overrides (`CONFIG_LOCALVERSION="-Aurora"`, `# CONFIG_LOCALVERSION_AUTO is not set`, LZ4 default ZRAM, `CONFIG_THERMAL_STATISTICS=y`). |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | Enables SM7325 SoC modules (`ARCH_YUPIK`, `SCHED_WALT=m`, `MMC_SDHCI_MSM=m`, etc.) only in `out/lahaina`. |

### Every [`build.sh`](../build.sh) stage in dependency order
1. **`gki`** — Builds Linux 6.12 GKI `Image` + GKI modules (`out/gki`).
2. **`config`** — Merges `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment` with `KCONFIG_EXT_PREFIX=techpack/qcom-soc/`, runs `modules_prepare`, and links `Module.symvers`/`vmlinux` from `out/gki` into `out/lahaina`.
3. **`soc`** — Stages `out/soc-repo-staging` (with the 3 patches) and builds SM7325 `qcom-soc` modules.
4. **`dtbs`** — Builds base `yupik.dtb` (`DTC_FLAGS=-@`).
5. **`collect`** *(and `hydrate` for cached CI)* — Collects `Image`, `yupik.dtb`, stripped modules, and `out/sdk`.
6. **`secure`** — `ioncompat` + `securemsm`.
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm` (4 A73 AMOLED panels) + `qfprom-sys` + `msm_kgsl` (Adreno 642L).
8. **`touch`** — `sec_core` + Synaptics S3908 + `sec_vibrator` + `dc_vibrator`.
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko`.
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot` (applies [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) and [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf) natively in kernel space with zero SELinux denials).
11. **`power`** — Full A73 power stack (`A73=1`): `sb-core`, `sec-battery`, `sec-direct-charger`, `s2mu106` (MFD, charger, pmeter, fuelgauge, MUIC, USB-PD, LEDs), `sm5451-charger`, `a52sxq_usb_glue` (extcon bridge to `dwc3-msm`), `usb_notify_layer`, `sec_thermistor` (Samsung sysfs + `ap-therm`/`pa-therm`/`wf-therm` thermal zones), `s2mpb03`.
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41 (`snd-soc-wm-adsp`, `snd-soc-cirrus-amp`, `snd-soc-cs35l41-i2c`) + `sec_audio_sysfs`.
13. **`video`** — Venus/iris2 `msm-vidc.ko` (split `.mdt` firmware loader).
14. **`fingerprint`** — Goodix GW9558X optical UDFPS.
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge`.
16. **`nfc`** — NXP PN547 `nfc_sec.ko`.
17. **`sensors`** — `adsp_factory_dlkm.ko`.
18. **`oneui`** — One UI compat modules + native Linux 6.12 `ntfs3.ko`.
19. **`camera`** — Spectra 6.12 `camera.ko` (`CAM_CONF=a73xq_camera_conf.h`) + `i2c-gpio.ko`.
20. **`zip`** — Runs `scripts/aurora/package-zip.sh`.

---

## 4. Complete A73 Device Tree Inventory (`arch/arm64/boot/dts/samsung/a73xq/`)

| File | What it configures |
| --- | --- |
| `a73xq-bringup-overlay.dts` | Main board overlay merged into `yupik.dtb` (`vendor_boot`). |
| `a73xq-realboot-dtbo.dts` | Final board DTBO packaged into `dtbo.img` (matched by ABL `qcom,board-id`). |
| `a73xq-power.dtsi` | S2MU106 + SM5451 PMICs, battery tables, MUIC/USB-PD, `sec_pa/ap/wf_thermistor`, and ADC pins (PM7325 GPIO1/3/4). |
| `a73xq-touch.dtsi` | Synaptics S3908 (`i2c-23`, IRQ TLMM 81), 4 firmware variants by `lcd_id`, `support_fod`, `support_vrr` (`support_dex_mode` on `oneui` only). |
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
4. **Vendor cmdline (`vendor-cmdline.txt`):**
   - Sets `androidboot.usbcontroller=a600000.dwc3`, `firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`, `androidboot.aurora.flavor=oneui|aosp`, `clk_ignore_unused pd_ignore_unused regulator_ignore_unused`.
5. **First-stage modules ramdisk (`first-stage.py` + `a52boot`):**
   - Resolves exact `depmod`/`modules.load` ordering for first-stage and second-stage modules.
   - On the **`aosp`** branch, packs [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) into the `vendor_boot` ramdisk (`ext4`/`f2fs`/`erofs`, no AVB).
6. **Direct TWRP ZIP (`boot.img` + `vendor_boot.img` + `dtbo.img`):**
   - Uses the Rust `a52boot` tool + `detzip.py` to output a deterministic flashable TWRP zip in `out-aurora/` + `SHA256SUMS`.

---

## 6. Exact Differences Between `oneui` and `aosp` (Only 6 Files!)

| File | What changes on the `aosp` branch (tested on **Axion Android 16**) |
| --- | --- |
| [`build.sh`](../build.sh) | Changes default `FLAVOR` from `oneui` to `aosp`. |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h), [`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c), [`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | Expose `fod_pressed` sysfs + `sysfs_notify()` expected by LineageOS/AOSP UDFPS sensor. |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | Resets `vdd->finger_mask` and `finger_mask_bl_level` in `ss_panel_off_post()` so HBM never gets stuck on screen off. |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | Drops `support_dex_mode;` so `sec_touchpad` (`INPUT_PROP_POINTER`) is not registered on AOSP, eliminating the lockscreen mouse pointer after boot (kept on `oneui` for DeX). |

### Additional improvements shared across both branches
- **`CONFIG_THERMAL_STATISTICS=y`** in `vendor/a73xq_gki.fragment` (stats for Thermal HAL / `dumpsys thermalservice`).
- **Standard thermal zones (`ap-therm`, `pa-therm`, `wf-therm`)** registered directly inside [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) (zero DTS pinctrl conflict, One UI sysfs untouched).
- **VoIP `VOIP_MAX_Q_LEN`** in [`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) (`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`, `.periods_min = 2`, per-call dynamic allocation).
- **WALT `input_boost` on AOSP:** [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) sets `input_boost` to `0` (One UI has Samsung's Touch Booster). On AOSP, testing/enabling `input_boost_freq = "1152000 0 0 0 1228800 0 0 0"`, `input_boost_ms = 80`, and `policy4/7/walt/boost = 0` removes occasional idle-to-touch latency.
- **USB/MTP/ADB (`a52sxq_usb_glue`):** `dwc3-msm` creates `/sys/class/udc/a600000.dwc3` dynamically on cable attach (`EXTCON_USB=true`); an empty `/sys/class/udc` while unplugged is expected behavior.
- **KernelSU (LKM):** works cleanly out of the box because `Image` is unmodified GKI 6.12.81.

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
- **AOSP Clang `clang-r547379`** + **`bindgen 0.69.5`**
- **Rust `1.82.0`** with target `aarch64-unknown-linux-musl` + `rust-src`
- **`pahole >= 1.28`**

*(Easiest shortcut: fork the repo and run [`.github/workflows/build.yml`](../.github/workflows/build.yml) in GitHub Actions — it fetches every toolchain automatically, caches every stage, and uploads the flashable ZIP to GitHub Artifacts + Gofile.)*

### Local Build Commands
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r547379/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# Full build + TWRP zip (AOSP or One UI):
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# Fast incremental rebuild of a single stage + repack zip (e.g., power, touch, audio):
./build.sh power zip
```

---

## 8. On-Device Debugging Checklist (Termux + Root, No AI Needed)

| Symptom | Termux Command (`su`) | What to check |
| --- | --- | --- |
| **Driver failed / boot issue** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | Look for `probe failed`, `-ENOENT` (missing firmware), or `Call trace`. |
| **Mouse pointer / weird touch** | `su -c 'getevent -lp'` | Look for devices with `INPUT_PROP_POINTER` (e.g., `sec_touchpad`) or `REL_X`/`BTN_MOUSE`. |
| **Battery / thermal** | `su -c 'dumpsys battery; dumpsys thermalservice'` | Verify temperatures (`AP`, `PA`, `BAT`), `capacity`, and `status`. |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | With USB plugged in, must show `a600000.dwc3` and `mtp,adb`. |
| **Intermittent touch lag on AOSP** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | Live-tests touch boost without recompiling. |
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
    E --> F["3. Jumps into Linux 6.12 Image (Clean GKI)"]
    F --> G["4. First-Stage Init (loads critical ramdisk modules + fstab.qcom)"]
    G --> H["5. Mounts /system, /vendor, /data (UFS + ICE raw keys)"]
    H --> I["6. Second-Stage Init (loads techpack/*.ko + a52sxq_dsp_boot)"]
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
3. Adds USB (`dwc3-msm.ko`, `phy-msm-snps-hs.ko`, `phy-msm-ssusb-qmp.ko`) and PMIC buttons/GPIOs (`pinctrl-spmi-gpio.ko`, `qcom-pon.ko`, `pm8941-pwrkey.ko`).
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
> **Tip:** If a module fails to load with `Unknown symbol foo (err -2)` in `dmesg`, check two things: (1) the provider module is listed **earlier** in `modules.load`, and (2) `foo` is exported via `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` from the same `Module.symvers` build.

---

## 11. How to Read a Kernel Panic & Find the Exact C Line (Without AI)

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
- **`-ENOENT (-2)`:** missing firmware file (check `firmware_class.path` in cmdline and `/vendor/firmware*`).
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
- Port them to **`aosp`** via `git cherry-pick <hash>` (only the 6 files in Section 6 should differ between branches).
- For docs-only commits (`README.md`, `docs/`), include `[skip ci]` in the commit title so CI doesn't burn build minutes unnecessarily.

With this end-to-end engineering handbook, anyone can understand, debug, and evolve Linux 6.12 on Galaxy A73 5G completely independently!
