# 权威指南：如何在 Galaxy A73 5G（`a73xq` — Aurora Kernel）上适配、理解并构建 Linux 6.12

本文档包含 **Aurora Kernel v2.1（Linux 6.12.97）** 在 **Samsung Galaxy A73 5G（`SM-A736B` / `a73xq` / Snapdragon 778G）** 上完成适配（bring-up）、严格 GKI KMI 兼容性加固以及完整构建的**全部技术细节**——同时支持 **One UI（One UI 8 与 9）** 与 **AOSP / LineageOS**（已在 **Axion Android 16** 与 **LineageOS 24 / Android 17** 上实测验证）。

本文档旨在让**任何人**都能**循序渐进、独立自主地**学习、复现、修改并调试整个流程中的每一个环节。

---

## 1. 一台 2022 年的手机（Linux 5.4）如何运行 Linux 6.12？

Galaxy A73 5G 搭载 **Qualcomm Snapdragon 778G（`SM7325` / 代号 `yupik`）**，出厂内核为 **Linux 5.4**。通常情况下，从零开始将一台手机直接从 5.4 升级到 6.12 几乎不可能——而在 SM7325 上得以实现的关键，在于它的同源物联网（IoT）芯片：

- Qualcomm 推出了面向工业/物联网领域的 **QCM6490（`yupik-iot` / `katmai`）**，其底层芯片与 Snapdragon 778G（`SM7325`）基本**完全相同**。
- 由于 QCM6490 拥有长期 IoT 支持周期，Qualcomm（**CodeLinaro / CLO**）官方将其 SoC 驱动一路维护到了 **Linux 6.12**。
- Aurora Kernel 结合了**三大支柱**：
  1. **GKI 核心：** Google Android Common Kernel（**ACK `android16-6.12-2026-12_r7`**，Linux `6.12.81`），严格对齐 `android16-6.12` KMI（`gki/aarch64/abi.stg`）。
  2. **SoC 驱动（`SM7325` / `QCM6490`）：** `techpack/qcom-soc/` + Qualcomm `techpack/` 代码树（Adreno 642L GPU、MSM DRM 显示、Spectra 相机、Bolero/Q6 音频、Venus 视频、WCN6750 Wi-Fi/蓝牙、DataIPA/RMNET 调制解调器、SecureMSM）。
  3. **Galaxy A73 5G 板级驱动（`techpack/samsung/` + DTS）：** S2MU106 + SM5451（充电/电量计/MUIC/USB-PD/LED）、Synaptics S3908 触控屏（支持 VBUS 充电抗干扰模式）、全部 4 款 A73 AMOLED 面板、Goodix GW9558X 光学屏下指纹、Cirrus Logic CS35L41 立体声功放、NXP PN547 NFC、线性/直流振动马达、ADSP 传感器以及 `exfat_aurora.ko`。

> [!NOTE]
> **为什么本仓库没有携带 130 万条 Linux 提交历史？**
> 完整的 Linux + ACK 6.12 git 历史超过 **4 GB**，会触发 GitHub 推送/打包限制，也会大幅拖慢 Termux 与 CI 上的克隆速度。Aurora 采用 **4 个清晰分层的基准提交**起步（`ACK 6.12.81` → `qcom-soc` → Qualcomm `techpack/*` → A73 驱动/DTS + `build.sh` + CI），此后的每一项改动均保留正常的逐提交历史。

---

## 2. 完整路线图：如何从零开始适配 Linux 6.12（7 个阶段）

如果你想了解如何从第一天起**在一台 Linux 5.4 的 Qualcomm/Samsung 设备上适配 Linux 6.12**，可以按以下 7 个真实工程阶段推进：

### 阶段 1 — 寻找 Linux 6.12 SoC 基础代码
- 检查你的 SoC（或其同源 IoT 芯片）是否在 Qualcomm CLO 上有官方 6.12 支持（对于 SM7325：即 **QCM6490 / `yupik-iot`**）。
- 收集 **Google ACK `android16-6.12`**、**CLO `qcom-soc` 6.12 代码树** 及其厂商配置片段（`lahaina_perf.fragment`）。

### 阶段 2 — 仅施加极简的核心 ACK 补丁（保持 GKI 纯净！）
在 Aurora Kernel 中，ACK 核心几乎保持完全不动，以维持严格的 `android16-6.12` GKI 兼容性（这也是为什么 **KernelSU LKM** 与第三方 `AnyKernel3` GKI 镜像能够零源码补丁开箱即用！）。Aurora 自己的 `Image` 中仅包含 2 处核心修改：
1. [`arch/arm64/include/uapi/asm/setup.h`](../arch/arm64/include/uapi/asm/setup.h)：将 `COMMAND_LINE_SIZE` 设为 **`4096`** —— Samsung ABL 引导程序会追加约 3.2 KiB 的 bootargs，而 Linux 默认的 `2048` 会将其截断。*（对于使用 2048 字节限制的第三方 GKI 镜像，`a52sxq_dsp_boot.ko` 还会将未截断的 `/chosen/bootargs` 镜像到 `/firmware/android`——详见第 13 节。）*
2. [`fs/exfat/dir.c`](../fs/exfat/dir.c)：exFAT 目录预读（readahead）+ `blk_start_plug` 优化，提升 Android/Samsung 存储下 SD 卡文件夹遍历速度。*（对于未打补丁的第三方 GKI 镜像，Aurora 还附带了树外 KMI 纯净模块 **`exfat_aurora.ko`**——详见第 13 节。）*

### 阶段 3 — 构建纯净 GKI（`out/gki`）并暂存组装 `qcom-soc`（`out/lahaina`）
- 配置精确匹配的 `android16-6.12` 工具链（**`AOSP Clang r536225`**、`Rust 1.82.0` + `aarch64-unknown-linux-musl` + `rust-src`、`bindgen 0.69.5`、`pahole >= 1.28`）。
- 在 `out/gki` 中构建 `Image` + `Module.symvers`（`gki_defconfig` + `vendor/a73xq_gki.fragment`），开启 **`KBUILD_GENDWARFKSYMS_STABLE=1`** 与 **`-D__ANDROID_COMMON_KERNEL__`**，并禁用 `CONFIG_RUST_INLINE_HELPERS`（避免 LLVM 19.1.1 rustc 位码与 LLVM 19.0.1 clang 混合导致 `__ashmem_init` 误编译崩溃）。
- 执行 **`qcom-soc` 暂存准备**（`build.sh` 中的 `ensure_soc_staging()`）：将 `drivers/`、`net/` 及 `techpack/qcom-soc/common_sources.bzl` 列出的文件暂存至 `out/soc-repo-staging`，覆盖叠加 `techpack/qcom-soc/`，并应用 **3 个兼容性补丁**：
  - `drivers/regulator/fixed.c` + `fixed.diff` → `qti_fixed_regulator.c`
  - `drivers/dma/qcom/gpi.c` + `gpi_fix.diff` → `gpi_fixed.c`
  - `drivers/net/virtio_net.c` + `virtio_net_fix.diff` → `virtio_net.c`
- 使用 `KCONFIG_EXT_PREFIX=techpack/qcom-soc/` 配置 `out/lahaina`，构建 SM7325 SoC 模块，并带符号表构建 `yupik.dtb`（`DTC_FLAGS=-@`）。

### 阶段 4 — 组装设备树（DTB + DTBO）与 5.4 → 6.12 固件桥接
- 从手机提取官方原厂 DTB/DTBO，并按子系统整理板级节点到 `arch/arm64/boot/dts/samsung/a73xq/`。
- 始终使用 `fdtoverlay` 与 `ufdt-host/check.sh` 校验覆盖层（在刷入**之前**模拟 Samsung ABL 的叠加校验）。
- 应用面向 5.4 固件的桥接修正（详见第 5 节与第 9 节）。

### 阶段 5 — 首次点亮启动（第一阶段挂载 + 控制台）
- **适配黄金法则：** 千万不要在第一天就试图同时拉起相机、音频和 Wi-Fi！
- 仅将挂载 UFS（`/system`、`/vendor`、`/data`）和进入 ADB 所需的最小模块集放入 `vendor_boot` 第一阶段 ramdisk：时钟（`clk_qcom`、`gcc_sc7280`）、稳压器（regulators）、RPMh、pinctrl、IOMMU、UFS（`ufs_qcom`）、`qcom-qmp-phy`、`dwc3-msm` 以及 PON/看门狗。
- 若在进入 ADB 之前发生 kernel panic，请进入 TWRP 提取 `/sys/fs/pstore` 或 `sec_log`。

### 阶段 6 — 逐个子系统移植板级驱动（`techpack/`）
一旦手机能够正常开机并拿到 `dmesg` + `logcat`，即可按以下顺序依次拉起各个子系统：
1. **显示 + 触控**（视觉输出 + 交互 + VBUS 充电抗干扰）。
2. **电源 / 电池 / USB**（S2MU106 + SM5451 + `sec-battery` + `a52sxq_usb_glue` extcon → `dwc3-msm`）。
3. **GPU（`msm_kgsl`）+ 视频（带 `.mdt` 的 `msm-vidc`）+ 音频（Bolero + Cirrus CS35L41）**。
4. **Wi-Fi / 蓝牙（`qcacld-3.0`、`icnss2`）+ 调制解调器（`dataipa`、`datarmnet`、`dev_ril_bridge`、QRTR SSR ioctl）**。
5. **相机（Spectra 6.12）+ 光学屏下指纹（Goodix GW9558X）+ NFC（PN547）+ 传感器（ADSP）**。

> [!TIP]
> **移植过程中最常遇到的 Linux 5.4 → 6.12 驱动 API 变更：**
> - `platform_driver.remove` 与 `i2c_driver.remove` 现在返回 `void`（不再返回 `int`）。
> - `i2c_driver.probe` 仅接收 `(struct i2c_client *)`（移除了 `const struct i2c_device_id *` 参数）。
> - `class_create("name")` 不再接收 `THIS_MODULE`。
> - `strlcpy()` 已被移除 → 替换为 `strscpy()`。
> - 旧版 `of_get_named_gpio` → 迁移至 `gpiod` 或新版辅助函数。
> - 无温控点（tripless）热区 → 使用 `thermal_tripless_zone_device_register()` + `thermal_zone_device_enable()`。
> - 严格 GKI KMI 模块必须避免使用 `__symbol_get()`/`__symbol_put()`，并在必要时导入 `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)`（详见第 13 节）。

### 阶段 7 — ROM 适配、严格 KMI 审计、统一构建脚本与 CI
- 将 One UI 与 AOSP 之间的差异压缩到最小且高度聚焦（两个分支间仅相差 11 个文件！）。
- 通过 `scripts/aurora/check-kmi-modules.py` 自动针对 `gki/aarch64/abi.stg` 审计每一个打包的 `.ko`。
- 将所有阶段封装进单个可复现的 `build.sh`，并接入 GitHub Actions（`.github/workflows/build.yml`），实现分阶段缓存以及自动发布到 **GitHub Releases**、**GitHub Actions Artifacts** 和 **Gofile**。

---

## 3. GKI 2.0 架构与完整的 14 阶段 `build.sh` 流程图

```mermaid
flowchart TD
    A["gki_defconfig + vendor/a73xq_gki.fragment"] --> B["1. gki: out/gki (GKI Image + Module.symvers + check-kmi.py)"]
    B --> C["2. config: out/lahaina (gki + a73xq_gki + lahaina_perf + qcom-soc Kconfig)"]
    C --> D["3. soc + 4. dtbs + 5. collect (SM7325 SoC .ko + yupik.dtb + out/sdk)"]
    D --> E["6-19. 14 个树外 techpack/ 模块阶段 (.ko + exfat_aurora.ko)"]
    E --> F["20. zip: package-zip.sh (DTB 修正 + DTBO ufdt + check-kmi-modules.py + ramdisk + TWRP ZIP)"]
```

### 配置文件说明（为何没有单个庞大的 `a73xq_defconfig`）
| 文件 | 作用 |
| --- | --- |
| [`arch/arm64/configs/gki_defconfig`](../arch/arm64/configs/gki_defconfig) | 上游 Google GKI 基础配置（保持原样不修改）。 |
| [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment) | Aurora GKI 覆盖项（`CONFIG_LOCALVERSION="-Aurora"`、`# CONFIG_LOCALVERSION_AUTO is not set`、默认 LZ4 ZRAM、`CONFIG_THERMAL_STATISTICS=y`、`# CONFIG_RUST_INLINE_HELPERS is not set` 以避免 LLVM 19.1.1/19.0.1 引发 `__ashmem_init` panic）。 |
| [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment) | 仅在 `out/lahaina` 中启用 SM7325 SoC 模块（`ARCH_YUPIK`、`SCHED_WALT=m`、`MMC_SDHCI_MSM=m` 等）。 |

### 按依赖顺序排列的 [`build.sh`](../build.sh) 全部阶段
1. **`gki`** — 使用 `clang-r536225`、`KBUILD_GENDWARFKSYMS_STABLE=1` 和 `-D__ANDROID_COMMON_KERNEL__` 构建 Linux 6.12 GKI `Image` + GKI 模块（`out/gki`），与官方 `android16-6.12` KMI CRC 保持一致（`scripts/aurora/check-kmi.py`）。
2. **`config`** — 使用 `KCONFIG_EXT_PREFIX=techpack/qcom-soc/` 合并 `gki_defconfig` + `a73xq_gki.fragment` + `lahaina_perf.fragment`，执行 `modules_prepare`，并将 `out/gki` 中的 `Module.symvers`/`vmlinux` 链接到 `out/lahaina`。
3. **`soc`** — 暂存 `out/soc-repo-staging`（应用 3 个兼容补丁）并构建 SM7325 `qcom-soc` 模块（包括带有 Samsung `IPC_SUB_IOCTL_SUBSYS_GET_RESTART` 调制解调器 SSR ioctl 的 `af_qrtr.c`）。
4. **`dtbs`** — 构建基础 `yupik.dtb`（`DTC_FLAGS=-@`）。
5. **`collect`** *（以及用于 CI 缓存恢复的 `hydrate`）* — 收集 `Image`、`yupik.dtb`、strip 后的模块与 `out/sdk`。
6. **`secure`** — `ioncompat` + `securemsm`。
7. **`display`** — `mm-drivers` + `lcd` + `sec_panel_notifier_v2` + `msm_drm`（4 款 A73 AMOLED 面板，导出 `ss_a52_drb_set_registrar()`）+ `qfprom-sys` + `msm_kgsl`（Adreno 642L，采用 KMI 纯净的 `kernfs_find_and_get` 访问 devfreq）。
8. **`touch`** — `sec_core`（启用 `SEC_INPUT_VBUS=1` 与 `sec_input_vbus_bind_ops()`）+ Synaptics S3908（充电抗干扰模式）+ `sec_vibrator` + `dc_vibrator`。
9. **`wifibt`** — `subsys_compat` + `btpower` + `bt_fm_slim` + WCN6750 `wlan-platform` + `wlan.ko`（为不受支持的国家码如 `SY` → `AE` 提供 5 GHz 监管回退，并解锁 5 GHz Wi-Fi 与移动热点并发使用）。
10. **`compat`** — `frpc-adsprpc` + `a52sxq_bwcompat` + `a52sxq_dsp_boot`（在内核空间原生应用 [`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) 与 [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf)，零 SELinux 拒绝，并在 `first_stage_init` 期间将 `/chosen/bootargs` 中的 `androidboot.*` 镜像到 `/firmware/android`）。
11. **`power`** — 完整 A73 电源栈（`A73=1`）：`sb-core`、`sec-battery`、`sec-direct-charger`、`s2mu106`（MFD、充电器、功率计、电量计、MUIC、USB-PD、LED）、`sm5451-charger`、`a52sxq_usb_glue`（桥接至 `dwc3-msm` 的 extcon 驱动）、`usb_notify_layer`（向 `sec_common_fn` 推送 VBUS 通知器回调）、`sec_thermistor`（Samsung sysfs + `ap-therm`/`pa-therm`/`wf-therm` 热区）、`s2mpb03`。
12. **`audio`** — Bolero + Q6/ADSP + Cirrus Logic CS35L41（`snd-soc-wm-adsp`、`snd-soc-cirrus-amp`、`snd-soc-cs35l41-i2c`）+ `sec_audio_sysfs`。
13. **`video`** — Venus/iris2 `msm-vidc.ko`（分段 `.mdt` 固件加载器）。
14. **`fingerprint`** — Goodix GW9558X 光学屏下指纹（UDFPS）。
15. **`modem`** — `dataipa` + `datarmnet` + `datarmnet-ext` + `a52_modem_guard` + `dev_ril_bridge`（向 `msm_drm` 推送 DRB 通知器）。
16. **`nfc`** — NXP PN547 `nfc_sec.ko`。
17. **`sensors`** — `adsp_factory_dlkm.ko`（KMI 纯净 VFS 封装 + 直接绑定 `sec_vibrator`）。
18. **`oneui`** — One UI 兼容模块 + **`exfat_aurora.ko`**（带目录预读 + `blk_start_plug` 的树外 KMI 纯净 exFAT 驱动）+ 原生 Linux 6.12 `ntfs3.ko`。
19. **`camera`** — Spectra 6.12 `camera.ko`（`CAM_CONF=a73xq_camera_conf.h`）+ `i2c-gpio.ko`。
20. **`zip`** — 运行 `scripts/aurora/package-zip.sh`（含通过 `scripts/aurora/check-kmi-modules.py` 执行的严格 KMI 审计）。

---

## 4. 完整 A73 设备树清单（`arch/arm64/boot/dts/samsung/a73xq/`）

| 文件 | 配置内容 |
| --- | --- |
| `a73xq-bringup-overlay.dts` | 合并进 `yupik.dtb`（`vendor_boot`）的主板级覆盖层。 |
| `a73xq-realboot-dtbo.dts` | 打包进 `dtbo.img` 的最终板级 DTBO（由 ABL 通过 `qcom,board-id` 匹配）。 |
| `a73xq-power.dtsi` | S2MU106 + SM5451 PMIC、电池参数表、MUIC/USB-PD、`sec_pa/ap/wf_thermistor` 及 ADC 引脚（PM7325 GPIO1/3/4）。 |
| `a73xq-touch.dtsi` | Synaptics S3908（`i2c-23`、IRQ TLMM 81）、按 `lcd_id` 区分的 4 套固件、`support_fod`、`support_vrr`、`support_vbus_notifier`（`support_dex_mode` 仅限 `oneui`）。 |
| `a73xq-display-panels.dtsi` / `sde.dtsi` / `panel-clks.dtsi` | 全部 4 款 A73 AMOLED 面板、DSI 时钟及 SDE/HBM 设置。 |
| `a73xq-audio.dtsi` | Cirrus Logic CS35L41 立体声功放（`18-0040`、`18-0041`）+ Bolero/WCD938x 音频路由。 |
| `a73xq-camera.dtsi` | 全部 6 颗相机传感器（108MP + OIS + S2MPB03 PMIC）。 |
| `a73xq-fingerprint.dtsi` | Goodix GW9558X 屏下光学指纹传感器。 |
| `a73xq-wifibt.dtsi` / `a52sxq-conn-wifibt.dtsi` | WCN6750（`icnss2`）与蓝牙（`bt/bt-node.dtsi`）。 |
| `a73xq-video.dtsi` / `gpu.dtsi` / `ipa.dtsi` / `fastrpc.dtsi` | Venus V4L2、Adreno 642L、DataIPA、FastRPC/ADSP。 |
| `a73xq-nfc.dtsi` / `vibrator.dtsi` / `argos.dtsi` | NXP PN547 NFC、直流振动马达、Argos 网络调优。 |

---

## 5. 六步打包流水线（[`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh)）

1. **内核 `Image`：** 在 `System.map` 中校验 `COMMAND_LINE_SIZE=4096`。
2. **合并后的 A73 DTB（`vendor_boot.dtb`）：**
   - 将 `a73xq-bringup-overlay.dtbo` 合并到 `yupik.dtb`。
   - 运行 [`dt-fix.sh`](../scripts/aurora/dt-fix.sh)（移除 SCMI `protocol@80`/`81` 使 `qcom-pmu-lib`/`memlat` 运行于 AP 模式；修正 L3 EPSS 偏移量 `0x0920` → `0x90`）。
   - 运行 [`cool-max-fix.py`](../scripts/aurora/cool-max-fix.py)（将 `THERMAL_NO_LIMIT` 设为 `0xffffffff`）。
   - 运行 `ipa-iova-fix.sh`（IPA IOVA 修正）。
   - 向 `/chosen/bootargs` 注入 **`android_arch_task_struct_size=512`**（确保 WALT 不会破坏 `task_struct` 导致无限重启）、`rcu_nocbs=0-7`、`kpti=0`、`default_qdisc=fq`、`deferred_probe_timeout=30`。
3. **填充后的 DTBO（`dtbo.img`）+ ABL 校验（`ufdt-host/check.sh`）：**
   - 对 DTBO 进行对齐填充，并运行与 Samsung/Qualcomm ABL 相同的 `libufdt` 覆盖校验器，在刷机前提前拦截损坏的 overlay。
4. **Vendor 命令行（`vendor-cmdline.txt`）与精简基础 Ramdisk：**
   - 基础 `vendor_boot-base.img` 已**剔除 94 个废弃的 5.4.302 旧模块**（体积从 8.00 MB 缩减至 1004 KB，同时完整保留 `header_version=3`、`first_stage_ramdisk/fstab.qcom` 以及全部 4 套 Synaptics S3908 触控固件）。
   - 设置 `androidboot.usbcontroller=a600000.dwc3`、`firmware_class.path=/vendor/firmware_mnt/image,/vendor/firmware,/vendor/firmware/cirrus,/vendor/firmware-modem/image`、`androidboot.aurora.flavor=oneui|aosp`、`androidboot.a52sxq.k612vb=1`（One UI `netbpfload.rc` 必需项，用于启用 Tethering APEX 的 `netbpfload` 而非 5.4 时代的 `netbpfload_a52b`，防止 `netd1shot-fail`）、`clk_ignore_unused pd_ignore_unused regulator_ignore_unused`。
   - 在 **`aosp`** 分支上还会额外传递 **`androidboot.verifiedbootstate=orange`**，让 `init` 正确识别已解锁设备（覆盖 Samsung ABL 传出的空 `androidboot.verifiedbootstate=`），从而加载 `/debug_ramdisk/adb_debug.prop`（`ro.bpf.kver_override=6.12.97`），修复 LineageOS 24 / Android 17 上的 `netd1shot-fail`。
5. **第一阶段模块 Ramdisk（`first-stage.py` + `a52boot`）+ 严格 KMI 审计（`check-kmi-modules.py`）：**
   - 解析第一阶段与第二阶段模块精确的 `depmod`/`modules.load` 加载顺序（确保 `exfat_aurora.ko` 先于 `sdfat.ko` 加载，且 `sec_vibrator.ko` + `dc_vibrator.ko` 先于 `adsp_factory_dlkm.ko` 加载）。
   - 调用 [`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py) 按精确的 `modules.load` 顺序，对照 [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) 审计**每一个打包的 `.ko`**（符号名 + CRC）——只要混入任何一个非 KMI 符号即刻中止构建。
   - 在 **`aosp`** 分支上，将 [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) 打入 `vendor_boot` ramdisk（支持 `ext4`/`f2fs`/`erofs`，无 AVB）。
6. **直接可刷的 TWRP ZIP（`boot.img` + `vendor_boot.img` + `dtbo.img`）：**
   - 使用 Rust 编写的 `a52boot` 工具 + `detzip.py`，在 `out-aurora/` 下输出确定性的 TWRP 卡刷包及 `SHA256SUMS`。

---

## 6. `oneui` 与 `aosp` 之间的全部精确差异（仅 11 个文件！）

| 文件 | `aosp` 分支上的变更（已在 **Axion Android 16** 与 **LineageOS 24** 上验证） |
| --- | --- |
| [`build.sh`](../build.sh) | 将默认 `FLAVOR` 从 `oneui` 改为 `aosp`。 |
| [`synaptics_dev.h`](../techpack/samsung/touch/src/synaptics/synaptics_dev.h)、[`synaptics_core.c`](../techpack/samsung/touch/src/synaptics/synaptics_core.c)、[`synaptics_interrupt.c`](../techpack/samsung/touch/src/synaptics/synaptics_interrupt.c) | 暴露 LineageOS/AOSP UDFPS 传感器所需的 `fod_pressed` sysfs 节点及 `sysfs_notify()`。 |
| [`sec_common_fn.c`](../techpack/samsung/touch/src/sec_common_fn.c) | **仅**在 `SPONGE_EVENT_TYPE_SINGLE_TAP` 时发送 `KEY_BLACK_UI_GESTURE`（`0x1c7`），消除在 AOSP/Axion 解锁状态下轻触指纹区域时的误触发震动。 |
| [`ss_dsi_panel_common.c`](../techpack/display/display-drivers/msm/samsung/ss_dsi_panel_common.c) | 在 `ss_panel_off_post()` 中重置 `vdd->finger_mask` 与 `finger_mask_bl_level`，防止熄屏时 HBM 卡死。 |
| [`a73xq-touch.dtsi`](../arch/arm64/boot/dts/samsung/a73xq/a73xq-touch.dtsi) | 移除 `support_dex_mode;`，避免在 AOSP 上注册 `sec_touchpad`（`INPUT_PROP_POINTER`），消除开机后锁屏出现鼠标指针的问题（`oneui` 上为 DeX 保留）。 |
| [`a52sxq-walt.conf`](../techpack/samsung/compat/configs/a52sxq-walt.conf)、[`aurora-tune.conf`](../techpack/samsung/compat/configs/aurora-tune.conf) | 在 AOSP 上启用 80 ms WALT `input_boost`（小核 `1152000` / 大核 `1228800`）并将 `policy4`/`policy7` 的 `walt/boost` 设为中性的 `0`（One UI 使用 Samsung 自带的 Touch Booster）。 |
| [`package-zip.sh`](../scripts/aurora/package-zip.sh)、`vendor_boot-base.img` | 打包 [`aosp-fstab.qcom`](../scripts/aurora/aosp-fstab.qcom) 并设置 `androidboot.verifiedbootstate=orange`，使 `/debug_ramdisk/adb_debug.prop` 生效（`ro.bpf.kver_override=6.12.97`），修复 LineageOS 24 上的 `netd1shot-fail`。 |

### 双分支（`oneui` 与 `aosp`）共享的内置改进
- **统一的严格 `android16-6.12` GKI KMI：** 所有厂商模块均通过针对 `gki/aarch64/abi.stg` 的 `check-kmi-modules.py` 审计，可直接替换刷入第三方 `AnyKernel3` GKI 镜像（Google GKI、WildKernels、KernelSU-Next、SUSFS）——详见第 13 节。
- **`exfat_aurora.ko`：** 带目录预读 + `blk_start_plug` 的树外 KMI 纯净 exFAT 驱动，在 `first_stage_init` 时替换掉内置未打补丁的 GKI `exfat`，确保在 One UI 与 AOSP 上即使搭配第三方 GKI 镜像也能保持高速 SD 卡目录浏览。
- **`/chosen/bootargs` → `/firmware/android` 镜像（`a52sxq_dsp_boot.ko`）：** 当第三方 GKI 镜像在 `COMMAND_LINE_SIZE=2048` 处截断 `/proc/cmdline` 时，恢复 `ro.boot.em.model`、`ro.boot.rp`、`ro.boot.bootloader` 以及 WPSS Wi-Fi 固件选择。
- **调制解调器 SSR QRTR ioctl（[`af_qrtr.c`](../techpack/qcom-soc/net/qrtr/af_qrtr.c)）：** 通过 KMI 导出的 `rproc_report_crash(rproc, RPROC_FATAL_ERROR)` 在 `qcom,yupik-modem-pas` 上实现 Samsung 的 `IPC_SUB_IOCTL_SUBSYS_GET_RESTART`（`0x8024c800`），修复 One UI 格式化数据 / CSC 预配置首次开机时出现 `RADIO_UNAVAILABLE`（IMEI/基带丢失）的问题。
- **5 GHz Wi-Fi 国家码回退（`qcacld-3.0`）：** [`reg_utils.c`](../techpack/wlan/qca-wifi-host-cmn/umac/regulatory/core/src/reg_utils.c) 与 [`wlan_hdd_regulatory.c`](../techpack/wlan/qcacld-3.0/core/hdd/src/wlan_hdd_regulatory.c) 将不受支持的国家码（例如 `SY`）自动回退至 `AE`，保证 5 GHz Wi-Fi 正常可用。
- **5 GHz Wi-Fi + 移动热点并发解锁（`qcacld-3.0`）：** [`wlan_scan_ucfg_api.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/dispatcher/src/wlan_scan_ucfg_api.c) 覆盖三星 vendor `WCNSS_qcom_cfg.ini` 中的 `skip_6g_and_indoor_freq_scan=1`（强制 `skip_6g_and_indoor_freq = false`），[`wlan_scan_manager.c`](../techpack/wlan/qca-wifi-host-cmn/umac/scan/core/src/wlan_scan_manager.c) 在非 DBS 的 WCN6750 上保留并发被动扫描驻留时间（110 ms），确保开启移动热点（SoftAP）时 5 GHz 室内/DFS Wi-Fi 网络依然可见、可连并全速运行。
- **Synaptics S3908 VBUS 充电抗干扰：** `support_vbus_notifier` + `SEC_INPUT_VBUS=1` 通过 `sec_input_vbus_bind_ops()` 联动 `DC_ENABLE_CHARGER_CONNECTED`，解决充电时断触/鬼触问题（`nlvl=255`）。
- **`vendor/a73xq_gki.fragment` 中的 `CONFIG_THERMAL_STATISTICS=y`**（为 Thermal HAL / `dumpsys thermalservice` 提供统计数据）。
- **标准热区（`ap-therm`、`pa-therm`、`wf-therm`）** 直接注册于 [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) 内部（零 DTS pinctrl 冲突，且不改动 One UI 原有 sysfs）。
- **[`msm-pcm-voip-v2.c`](../techpack/audio/asoc/msm-pcm-voip-v2.c) 中的 VoIP `VOIP_MAX_Q_LEN`**（`.buffer_bytes_max = sizeof(struct voip_buf_node) * VOIP_MAX_Q_LEN`、`.periods_min = 2`，按通话动态分配）。
- **USB/MTP/ADB（`a52sxq_usb_glue`）：** `dwc3-msm` 在插入数据线时（`EXTCON_USB=true`）动态创建 `/sys/class/udc/a600000.dwc3`；未插线时 `/sys/class/udc` 为空属于预期行为。
- **KernelSU（LKM）：** 由于 `Image` 是未修改的 GKI 6.12.97，可干净开箱即用。

---

## 7. 如何从零构建（本地或 GitHub Actions）

### 宿主机依赖（Ubuntu 24.04 x86_64）
```bash
sudo apt-get update && sudo apt-get install -y \
  bc bison cpio curl device-tree-compiler flex git kmod \
  libdw-dev libelf-dev libfdt-dev libssl-dev lz4 \
  pkg-config python3 rsync unzip zip zlib1g-dev zstd pahole
```
所需工具链：
- **AOSP Clang `clang-r536225`** *（与 `build.config.constants` 匹配的官方 `android16-6.12` 工具链）* + **`bindgen 0.69.5`**
- **Rust `1.82.0`**，附带 `aarch64-unknown-linux-musl` 目标与 `rust-src` 组件
- **`pahole >= 1.28`**

*（最省事的捷径：Fork 本仓库并在 GitHub Actions 中运行 [`.github/workflows/build.yml`](../.github/workflows/build.yml) —— 它会自动下载全部工具链、缓存每个构建阶段、执行严格 KMI 审计，并将可刷入的 TWRP ZIP 自动发布到 **GitHub Releases**、**GitHub Actions Artifacts** 和 **Gofile**。）*

### 本地构建命令
```bash
git clone -b aosp https://github.com/eversonsouzz/Aurora-Kernel.git
cd Aurora-Kernel

export CLANG=/path/to/clang-r536225/bin
export BINDGEN=/path/to/bindgen
export RUSTBIN=$HOME/.rustup/toolchains/1.82.0-x86_64-unknown-linux-gnu/bin

# 完整构建 + TWRP 卡刷包（AOSP 或 One UI）：
FLAVOR=aosp ./build.sh all
# FLAVOR=oneui ./build.sh all

# 快速增量重编单个阶段并重新打包 zip（例如 power、touch、audio）：
./build.sh power zip
```

---

## 8. 真机调试速查清单（Termux + Root）

| 现象 | Termux 命令（`su`） | 排查要点 |
| --- | --- | --- |
| **驱动加载失败 / 开机异常** | `su -c 'dmesg \| grep -iE "fail\|err\|BUG\|WARNING"'` | 查找 `probe failed`、`-ENOENT`（固件缺失）、`Unknown symbol` 或 `Call trace`。 |
| **鼠标指针 / 触控异常** | `su -c 'getevent -lp'` | 检查是否注册了带 `INPUT_PROP_POINTER`（如 `sec_touchpad`）或 `REL_X`/`BTN_MOUSE` 的设备。 |
| **电池 / 温控** | `su -c 'dumpsys battery; dumpsys thermalservice'` | 确认温度读数（`AP`、`PA`、`BAT`）、电量 `capacity` 与充电状态 `status`。 |
| **USB / MTP / ADB** | `su -c 'ls -la /sys/class/udc; cat /config/usb_gadget/g1/UDC; getprop sys.usb.state'` | 插上 USB 线后应显示 `a600000.dwc3` 与 `mtp,adb`。 |
| **第三方 GKI bootargs / exFAT** | `su -c 'ls /proc/device-tree/firmware/android; getprop ro.boot.em.model; lsmod \| grep exfat'` | 确认 `exfat_aurora` 已加载，且 `/firmware/android` 正确镜像了 `em.model`、`rp` 与 `bootloader`。 |
| **WALT 触控升频调优** | `su -c 'echo "1152000 0 0 0 1228800 0 0 0" > /proc/sys/walt/input_boost/input_boost_freq; echo 80 > /proc/sys/walt/input_boost/input_boost_ms; echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/boost; echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/boost'` | 无需重新编译即可实时测试触控 boost 参数。 |
| **相机 / 传感器 / 音频** | `su -c 'dumpsys media.camera \| head -n 30; dumpsys sensorservice \| head -n 20; cat /proc/asound/cards'` | 确认 6 颗相机（`0..4, 54`）、33 个传感器 + UDFPS，以及 `lahaina-yupikidp-snd-card`。 |

掌握了这份全景地图（**QCM6490/ACK 基础 → 极简核心补丁 → 14 阶段 `build.sh` → DTS 与 5.4→6.12 桥接 → One UI vs AOSP → 真机调试**）之后，接下来我们深入**底层工程机制**，让你真正吃透 Linux 6.12 适配的每一层。

---

## 9. Galaxy A73 5G 启动解剖（ABL → Linux 6.12 → Android）

理解**按下电源键后的最初几秒内究竟发生了什么**，正是盲目试错与真正内核工程之间的分水岭：

```mermaid
flowchart TD
    A["1. Samsung ABL (引导程序)"] --> B["读取 boot.img (Image + 偏移 0x28 处的 PROCA 魔数)"]
    A --> C["读取 vendor_boot.img (yupik.dtb + vendor_ramdisk + vendor_cmdline)"]
    A --> D["读取 dtbo.img (按 board-id 匹配 a73xq-realboot-dtbo.dtbo)"]
    B --> E["2. ABL 将 DTBO 叠加到 DTB (libufdt) 并拼接 cmdline"]
    C --> E
    D --> E
    E --> F["3. 跳转进入 Linux 6.12 Image (纯净 GKI 或第三方 AnyKernel3)"]
    F --> G["4. 第一阶段 Init (加载 ramdisk 模块、exfat_aurora.ko、fstab.qcom)"]
    G --> H["5. a52sxq_dsp_boot 将 /chosen/bootargs 镜像至 /firmware/android; 挂载 /data (ICE 原始密钥)"]
    H --> I["6. 第二阶段 Init (加载 techpack/*.ko + 从 DT 读取 ro.boot.*)"]
    I --> J["7. Android HAL、SurfaceFlinger、Zygote -> 桌面主屏"]
```

### 缺少这 5 个“秘密”，Linux 5.4 的 Samsung 设备就无法启动 Linux 6.12
以下配置位于 [`scripts/aurora/package-zip.sh`](../scripts/aurora/package-zip.sh) 以及 ramdisk 内的 `modules.options` 中：

| 配置项 | 所在位置 | 为何不可或缺 |
| --- | --- | --- |
| **PROCA 魔数（偏移 `0x28` 处的 `0xecefecef`）** | 原始 `Image` 头部（`PROCA_MAGIC=1`） | Samsung ABL 会校验 ARM64 内核头部这 4 个字节；缺少它可能导致拒启或启动失败。 |
| **`options qcom_scm a52_no_shm_bridge=1`** | `modules.options`（`SHM_BRIDGE_OFF=1`） | 5.4 时代的 TrustZone（TZ）固件未实现 6.12 的 SHM Bridge；保持开启会导致 TZ SCM 调用失败甚至崩溃。 |
| **`options qcom_ice a52_no_hwkm=1` + `options ufshcd_crypto_qti a52_raw_keys=1`** | `modules.options`（`ICE_RAW=1`） | **对 `/data` 至关重要！** 5.4 固件期望的是原始 ICE（Inline Crypto Engine）密钥而非 6.12 的 HWKM；缺少此项会导致 `/data` 解密/挂载失败。 |
| **`options a52sxq_dsp_boot rescan_after_adsp=1 hold_until_adsp=...`** | `modules.options` | 将音频/ADSP 驱动探测（`qcom,msm-audio-apr`、`q6core-audio`、`adsp-loader`）暂缓至 ADSP 启动完成后执行，避免开机竞态条件。 |
| **`options governor_msm_adreno_tz a52_busy_up_pct=75`** | `modules.options`（`GPU_BUSY_UP=75`） | 调节 Adreno 642L GPU 的升频负载阈值。 |

### `first-stage.py` 如何生成 Ramdisk 模块加载顺序
[`scripts/aurora/first-stage.py`](../scripts/aurora/first-stage.py) 会自动解析哪些 `.ko` 模块必须放入 `vendor_boot` ramdisk：
1. 以 Qualcomm 官方 Lahaina 列表（`techpack/qcom-soc/modules-lists/modules.list.msm.lahaina`）为起点。
2. 剔除仅适用于 Snapdragon 888 的模块（`SM8350_ONLY`：`gcc-sm8350.ko`、`dispcc-sm8350.ko`、`pinctrl-lahaina.ko`、`qnoc-lahaina.ko` 等）。
3. 追加 USB（`dwc3-msm.ko`、`phy-msm-snps-hs.ko`、`phy-msm-ssusb-qmp.ko`）、PMIC 按键/GPIO（`pinctrl-spmi-gpio.ko`、`qcom-pon.ko`、`pm8941-pwrkey.ko`）以及 `exfat_aurora.ko`（排在 `sdfat.ko` 之前）。
4. 递归遍历 `modules.dep`，确保 `modules.load` **永远先加载被依赖的模块，再加载依赖方**。

---

## 10. C 语言实战示例：手工将 Linux 5.4 驱动移植到 Linux 6.12

移植 Samsung/Qualcomm 驱动时最常遇到的真实 **改前（Linux 5.4）** 与 **改后（Linux 6.12）** 代码对照：

### 1) `remove()` 返回 `void`
```c
/* 改前（Linux 5.4） */
static int my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
    return 0;
}

/* 改后（Linux 6.12） */
static void my_driver_remove(struct platform_device *pdev)
{
    cleanup(pdev);
}
```

### 2) `i2c_driver.probe` 移除第二个参数
```c
/* 改前（Linux 5.4） */
static int my_i2c_probe(struct i2c_client *client, const struct i2c_device_id *id)

/* 改后（Linux 6.12） */
static int my_i2c_probe(struct i2c_client *client)
```

### 3) `class_create()` 与 `strscpy()`
```c
/* 改前（Linux 5.4） */
my_class = class_create(THIS_MODULE, "sec_algo");
strlcpy(dst, src, sizeof(dst));

/* 改后（Linux 6.12） */
my_class = class_create("sec_algo");
strscpy(dst, src, sizeof(dst));
```

### 4) 注册无温控点（tripless）热区（来自 [`sec_thermistor.c`](../techpack/samsung/power/src/sec_thermistor/sec_thermistor.c) 的真实示例）
```c
static int sec_therm_tz_get_temp(struct thermal_zone_device *tzd, int *temp)
{
    struct sec_therm_info *info = thermal_zone_device_priv(tzd);
    int adc = sec_therm_get_adc_data(info);
    if (adc < 0)
        return adc;
    *temp = convert_adc_to_temper(info, adc) * 100; /* 0.1°C 转换为毫摄氏度（m°C） */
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

### 5) 修复树外模块中的 `Unknown symbol`（`KBUILD_EXTRA_SYMBOLS`）
每当 `techpack/samsung/power/` 中的模块调用由 `sec_core.ko` 或 `qcom-soc` 导出的符号时，`modpost` 都需要获取这些符号的 CRC。这就是 [`build.sh`](../build.sh) 传递如下参数的原因：
```bash
make -C "$TOP" O="$LAH" ARCH=arm64 M="techpack/samsung/power" \
    KBUILD_EXTRA_SYMBOLS="out/modules/touch/sec_core.symvers out/soc-repo-staging/build/Module.symvers" \
    A73=1 modules
```
> **提示：** 如果某个模块在 `dmesg` 中报错 `Unknown symbol foo (err -2)` 而无法加载，请检查三件事：(1) 提供该符号的模块在 `modules.load` 中是否排在**前面**；(2) `foo` 是否由同一次 `Module.symvers` 构建通过 `EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL` 导出；(3) 若目标是兼容第三方 GKI 镜像，`foo` 是否存在于 [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) 且 CRC 完全匹配。

---

## 11. 如何读懂 Kernel Panic 并定位到精确的 C 代码行

当内核崩溃，且 `dmesg` 或 `/sys/fs/pstore/console-ramoops-0` 输出如下信息时：
```text
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018
pc : sec_therm_probe+0x12c/0x340 [sec_thermistor]
lr : platform_probe+0x68/0xc0
```
使用**未 strip**（保留调试符号）的二进制文件即可精确定位到 **C 源文件与行号**：
```bash
# 崩溃发生在核心内核（vmlinux）内部时：
llvm-addr2line -e out/gki/vmlinux -f -i ffffffc080123456

# 崩溃发生在 .ko 模块内部时（务必使用未 strip 的 .ko，而不是 out/modules 中已 strip 的版本）：
llvm-addr2line -e techpack/samsung/power/src/sec_thermistor/sec_thermistor.ko -f -i sec_therm_probe+0x12c
```

### 解读最常见的 `dmesg` 错误码：
- **`-ENOENT (-2)`：** 缺失固件文件（检查 cmdline 中的 `firmware_class.path` 与 `/vendor/firmware*`）或缺失内核符号（`Unknown symbol`）。
- **`-ENOTTY (-25)`：** 不支持的 ioctl（例如 Samsung RILD 需要在 `af_qrtr.c` 中实现 `IPC_SUB_IOCTL_SUBSYS_GET_RESTART`）。
- **`-ENODEV (-19)` / `-EINVAL (-22)`：** 缺少 DTS 属性或参数超出有效范围。
- **`-EBUSY (-16)`：** 资源冲突（例如两个驱动争抢同一个 GPIO/pinctrl，或 UDC 处于占用状态）。
- **`-EPROBE_DEFER (-517)`：** 驱动正在等待另一个资源提供者（时钟、稳压器、IIO、总线）就绪——若一直滞留延迟状态，请查看 `cat /sys/kernel/debug/devices_deferred`！

---

## 12. 长期维护：让 Aurora Kernel 持续演进

### 安全地新增 Kconfig 选项
1. 若为核心 GKI 选项（例如 `CONFIG_THERMAL_STATISTICS=y`），将其添加到 [`arch/arm64/configs/vendor/a73xq_gki.fragment`](../arch/arm64/configs/vendor/a73xq_gki.fragment)。
2. 若为 SM7325 SoC 模块选项，将其添加到 [`arch/arm64/configs/vendor/lahaina_perf.fragment`](../arch/arm64/configs/vendor/lahaina_perf.fragment)。
3. 在正式编译前先做一次配置合并演练：
   ```bash
   cp arch/arm64/configs/gki_defconfig /tmp/.config
   scripts/kconfig/merge_config.sh -m -O /tmp /tmp/.config arch/arm64/configs/vendor/a73xq_gki.fragment
   ```
4. 在 GitHub Actions 中，对 `arch/arm64/configs/` 下的任何改动都会自动轮换 `aurora-base` 缓存键并触发全新的 GKI 重建。

### 轻松保持 `oneui` 与 `aosp` 双分支同步
- 将共享的内核/驱动修复以干净、聚焦的提交方式直接合入 **`oneui`**。
- 通过 `git cherry-pick <hash>` 将其移植到 **`aosp`**（两分支之间应仅保持第 6 节列出的 11 个文件存在差异）。
- 对于纯文档提交（`README.md`、`docs/`），在提交标题中加入 `[skip ci]`，避免无谓消耗 CI 构建时长。

---

## 13. 严格 `android16-6.12` GKI KMI 工程实践（第三方 AnyKernel3 支持）

从 **Aurora Kernel v1.9** 起，**`oneui`** 与 **`aosp`** 双分支实现了统一的 **100% 严格 `android16-6.12` KMI 兼容性**（`CONFIG_TRIM_UNUSED_KSYMS=y` + `abi_symbollist.raw`）。这意味着 `vendor_boot.img` 中的每一个厂商 `.ko` 都仅导入 Google 冻结的 `android16-6.12` ABI 所导出的符号，用户可以直接把官方 Google GKI、**WildKernels**、**KernelSU-Next** 或 **SUSFS** 的 `AnyKernel3.zip` / `Image` 刷入 `boot.img`，而不会遇到 `Unknown symbol` 报错。

### Aurora 如何做到 100% KMI 纯净（且零功能回退）

1. **工具链与 CRC 对齐：**
   - 使用官方 `android16-6.12` 的 **`clang-r536225`**，传入 **`KBUILD_GENDWARFKSYMS_STABLE=1`** 与 **`-D__ANDROID_COMMON_KERNEL__`**，并通过 [`scripts/aurora/check-kmi.py`](../scripts/aurora/check-kmi.py) 校验 `Module.symvers` 的符号 CRC。
   - 在 `a73xq_gki.fragment` 中禁用 `CONFIG_RUST_INLINE_HELPERS`，使 `rustup` 的 Rust 1.82.0（LLVM 19.1.1）直接输出 `.o` 目标文件，避免把 LLVM 19.1.1 位码交给 LLVM 19.0.1 的 `clang-r536225` 处理（此前会导致 `__ashmem_init` 被误编译并在开机 0.43 秒处发生 panic）。

2. **彻底清除 `techpack/` 中的所有 `__symbol_get()` / `__symbol_put()` 调用：**
   - 严格 GKI 内核会裁剪 `__symbol_get` / `__symbol_put`。Aurora 将所有跨模块钩子替换为直接推送注册或 arm64 安全的弱数据初始化指针（`R_AARCH64_ABS64`）：
     - `msm_drm` ↔ `dev_ril_bridge`：`msm_drm` 导出 `ss_a52_drb_set_registrar()`，由 `dev_ril_bridge_init()` 主动推送 `register_dev_ril_bridge_event_notifier`。
     - `sec_common_fn` ↔ `vbus_notifier`：`sec_common_fn` 导出 `sec_input_vbus_bind_ops()`，由 `vbus_notifier_init()` 推送 VBUS 通知器回调（完整保留充电抗干扰模式）。
     - `adsp_factory_dlkm` ↔ `sec_vibrator`：紧邻 `adsp_factory_dlkm.ko` 之前加载 `sec_vibrator.ko` + `dc_vibrator.ko`，实现直接符号绑定。
     - `a52sxq_bwcompat` / `a52sxq_dsp_boot` / `input_booster` → `sched-walt`：通过弱 `R_AARCH64_ABS64` 指针绑定 `sched_set_boost()`（`sched-walt.ko` 已在第一阶段种子模块中更早加载）。

3. **替换横跨 7 个模块的剩余全部 15 个非 KMI 符号：**
   - `msm_kgsl.ko`：改用 KMI 导出的 `kernfs_find_and_get()` + `sysfs_ops` 访问 devfreq 的 `governor`/`available_governors`，不再使用 `filp_open`/`kernel_read`/`kernel_write`。
   - `adsp_factory_dlkm.ko`：在 `compat612.h` 中基于 KMI 导出的 `kern_path`/`kern_path_create`/`vfs_create`/`vfs_truncate`/`dentry_open`/`vfs_iter_read`/`vfs_iter_write`/`iov_iter_kvec` 实现 `filp_open`/`vfs_read`/`vfs_write`（并声明 `MODULE_IMPORT_NS(VFS_internal_I_am_really_a_filesystem_and_am_NOT_a_driver)`）。
   - `a52sxq_bwcompat.ko`、`a52sxq_dsp_boot.ko`、`a52sxq_vrr_state.ko`：内联实现 `kernfs_get()` 与 `kobject_get_unless_zero()`；用 KMI 导出的 `device_release_driver()` + `device_attach()` 替换 `device_reprobe()`。
   - `sdfat.ko`：内联实现 `vfs_parse_fs_param_source()`，并通过 `put_fs_context()` / `module_put()` + `init_fs_context` 构造目标 `fs_context`。
   - `platform_dlkm.ko`：使用 `snd_power_ref`/`unref`/`get_state` 内联实现 `snd_power_wait()`。

4. **面向 2048 字节第三方 GKI 镜像的 Bootargs 镜像机制（[`a52sxq_dsp_boot.c`](../techpack/samsung/compat/dspboot/a52sxq_dsp_boot.c)）：**
   - Samsung ABL 会在 DTB/vendor cmdline 之后追加约 2.6 KiB 的 `androidboot.*` 参数（总计约 3.6 KiB）。标准第三方 GKI 镜像采用 `COMMAND_LINE_SIZE=2048`，会截断 `/proc/cmdline`，导致丢失 `ro.boot.em.model`、`ro.boot.rp`（`wifi_firmware.rc` 选择 WPSS Wi-Fi 固件所需）以及 `ro.boot.bootloader`（会导致 `sm7325-common` libinit 回退识别成 A52s）。
   - `a52sxq_dsp_boot.ko` 在 `first_stage_init` 期间读取实时设备树中未被截断的 `/chosen/bootargs`，利用 KMI 导出的 OF API（`of_chosen`、`of_find_node_opts_by_path`、`of_get_property`、`of_get_child_by_name`、`of_add_property`）将每一条 `androidboot.<key>=<val>` 镜像至 `/firmware/android/<key>`，从而让第二阶段 `init` 完整填充所有 `ro.boot.*` 属性。

5. **树外 KMI 纯净 exFAT（`exfat_aurora.ko` — [`mk-exfat-aurora.py`](../techpack/samsung/oneui/exfat/mk-exfat-aurora.py)）：**
   - 将 Aurora 打过补丁的 `fs/exfat`（`exfat_dir_readahead` + `blk_start_plug`）打包为 KMI 纯净的厂商模块，在 `first_stage_init` 中先于 `sdfat.ko` 加载。
   - 在 `module_init()` 阶段，它会注销内置未打补丁的 GKI `exfat` 文件系统并以 `exfat` 名称注册自身（使用独立的 SLUB 缓存名称以避免冲突），确保即便刷入第三方 AnyKernel3 GKI 镜像，SD 卡目录浏览依然飞快。

6. **自动化 CI 与打包审计（[`scripts/aurora/check-kmi-modules.py`](../scripts/aurora/check-kmi-modules.py)）：**
   - 在 `package-zip.sh` 和 GitHub Actions 中自动运行，按精确的 `modules.load` 顺序对照 [`gki/aarch64/abi.stg`](../gki/aarch64/abi.stg) 审计每一个打包的 `.ko`。

### 第三方 AnyKernel3 GKI 兼容性矩阵
| 目标环境 | 状态 | 说明 |
| --- | --- | --- |
| **`aosp`（Android 16 / 17）** | **稳定** | 已验证兼容第三方 `android16-6.12` GKI 镜像（例如通过 AnyKernel3 刷入 `android16-6.12 KMI 7`）。 |
| **`oneui`（One UI 9）** | **已验证** | 同时支持 Aurora 自带 `boot.img` 与第三方 `android16-6.12` AnyKernel3 GKI 镜像。 |
| **`oneui`（One UI 8）** | **请保留 Aurora `boot.img`** | Aurora 自身的 `oneui` 构建在 One UI 8 上运行良好，而第三方 AnyKernel3 GKI 镜像在 One UI 8 上会卡在开机动画。 |
| **非冻结 LTS / 其他大版本** | **不支持** | 非冻结 LTS 构建（如 `6.12.117 LTS`）或不同主版本（如 `6.18-android17`）会在 `first_stage_init` 期间破坏 `module_layout` / KMI 符号 CRC。 |

有了这份端到端的工程手册，任何人都可以完全独立地理解、调试并持续演进 Galaxy A73 5G 上的 Linux 6.12！

---

## 14. Samsung One UI（8 与 9）及屏下指纹如何在 Linux 6.12 GKI 上稳定运行

许多内核开发者常问：*“手机出厂是 Linux 5.4 且带有闭源 vendor blobs，为什么 Samsung One UI、Knox/系统服务以及光学屏下指纹能在 Linux 6.12 上稳定工作？”*

### 1. 开源 GPL 三星内核驱动 vs. 闭源用户态 Blobs
- **三星内核驱动并非闭源：** 根据 GPLv2，三星在 `opensource.samsung.com` 公布了完整的内核 C 源码。Aurora 不使用任何预编译 `.ko` 二进制，所有三星驱动（`freecess`、`sec_argos`、`input_booster`、`sdp_dek`、`sec-battery`、`s2mu106`、`sm5451`、`synaptics_ts`、`fingerprint`、`sec_panel_notifier_v2`、`sec_audio_sysfs`、`ufs_sec_sysfs`、`blk_sec_stats`）均由 C 源码从 5.4 移植适配至 Linux 6.12 API（无 `symbol_get()`，符合严格 KMI）并以树外模块打包进 `vendor_boot.img`。
- **闭源 HAL 为何继续正常运作：** `/vendor/lib64/*` HAL 运行在**用户态**，固件运行在**协处理器**，Keymaster/Gatekeeper/生物识别 TA 运行在 **TrustZone** 中；它们只通过 **`/sys`、`/dev` 与 `ioctl` ABI** 与内核通信。只要内核保持与 5.4 完全一致的节点与 ioctl，One UI 8 与 9 即可原生稳定运行。

### 2. One UI 框架兼容模块（`techpack/samsung/oneui/`）
在 `first_stage_init` 按确定性依赖顺序加载（`aosp` 构建会自动跳过 `ONEUI_ONLY` 模块）：
- **`freecess.ko`**（One UI 后台冻结器）、**`sdp_dek.ko`**（`vold` 所需的 Knox SDP 接口）、**`sec_argos.ko`**、**`input_booster.ko`**、**`cpufreq_limit.ko`**（配合 `gpu_max_clock` 最近频率匹配，避免 SSRM/HyPer 报错 `-ERANGE`）、**`a52sxq_vrr_state.ko`**（120 Hz VRR）、**`sec-battery.ko`**（`s2mu106` + `sm5451`）、**`ufs_sec_sysfs.ko`**、**`blk_sec_stats.ko`**、**`exfat_aurora.ko` / `sdfat.ko`** 与 **`hid-samsung.ko`**。

### 3. 光学屏下指纹与 5.4 TrustZone 桥接
无需修改原厂 TZ 固件，四层协同工作：
1. **旧版 TZ / TEE 桥接（`techpack/secure/`）：** `qseecom_dlkm.ko` + `smcinvoke_dlkm.ko` + **`ioncompat.ko`**（将 5.4 TA/HAL 期望的旧版 ION 内存桥接至 Linux 6.12 DMA-BUF heaps）+ `qcom_scm a52_no_shm_bridge=1`。
2. **传感器与三星 Sysfs：** `fingerprint.ko`（汇顶 GW9558X）+ `fingerprint_sysfs.ko`（`/sys/class/fingerprint/*`）。
3. **屏幕 HBM 同步（`techpack/display/`）：** `msm_drm.ko` + `lcd.ko` + `sec_panel_notifier_v2.ko` 在全部 4 款 AMOLED 面板上同步光学指纹高亮度模式。
4. **UFS 内联加密（`ICE_RAW=1`）：** `qcom_ice a52_no_hwkm=1` 与 `ufshcd_crypto_qti a52_raw_keys=1` 保持 `/data` FBE 解密正常。

### 4. 三星引导、基带与内存适配细节
- **`COMMAND_LINE_SIZE=4096`** + `/chosen/bootargs` 镜像至 `/firmware/android`（`a52sxq_dsp_boot.ko`）、**PROCA 头部魔数（`0xecefecef`）**、QRTR **`IPC_SUB_IOCTL_SUBSYS_GET_RESTART`**（One UI 首次开机 IMEI 修复）以及原生 **Linux 6.12 Multi-zRAM + Writeback**（GKI 6.12 `zsmalloc.ko` + `zram.ko`）。

---

## 15. 致谢与鸣谢（`a52s` / `a52sxq` 与 SM7325 基础）

- [**@kusti420**](https://github.com/kusti420) — SM7325 / Galaxy A52s 5G（`a52sxq`）Linux 6.12 移植基础及所有 `a52*` / `a52sxq*` 组件。
- [**@Simon1511**](https://github.com/Simon1511) — LineageOS `sm7325` / `a73xq` AOSP 内核及 UDFPS/HBM 适配。
- [**@OmarAlsmehan**](https://github.com/OmarAlsmehan) — Nova-Kernel SM7325 参考实现。
- [**@utkustnr**](https://github.com/utkustnr) — MCK 参考实现。
- [**@salvogiangri**](https://github.com/salvogiangri) — UN1CA。
- [**@eversonsouzz**](https://github.com/eversonsouzz) — Aurora Kernel Galaxy A73 5G（`a73xq`）移植、严格 GKI KMI 工程适配与维护。
